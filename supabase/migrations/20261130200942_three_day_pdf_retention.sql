CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

ALTER TABLE public.shared_ordinances ADD COLUMN withdrawn_at timestamptz;
UPDATE public.shared_ordinances
SET withdrawn_at = updated_at
WHERE sharing_method = 'card' AND status = 'withdrawn';

CREATE FUNCTION temple_private.record_pdf_withdrawal()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
    IF NEW.sharing_method = 'card' AND NEW.status = 'withdrawn'
        AND OLD.status IS DISTINCT FROM NEW.status THEN
        NEW.withdrawn_at := now();
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER record_pdf_withdrawal
BEFORE UPDATE OF status ON public.shared_ordinances
FOR EACH ROW EXECUTE FUNCTION temple_private.record_pdf_withdrawal();

DO $vault$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'temple_pdf_retention_signing_key') THEN
        PERFORM vault.create_secret(
            encode(extensions.gen_random_bytes(32), 'hex'),
            'temple_pdf_retention_signing_key',
            'Signs internal requests for Temple Share PDF retention'
        );
    END IF;
END
$vault$;

CREATE FUNCTION temple_private.expired_temple_pdf_paths()
RETURNS TABLE (path text)
LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT object.name
    FROM storage.objects object
    JOIN public.shared_ordinances card ON object.name = card.id::text || '/card'
    CROSS JOIN LATERAL (SELECT CASE card.status
        WHEN 'reported_complete' THEN card.completed_at
        WHEN 'withdrawn' THEN card.withdrawn_at
    END AS closed_at) closed
    WHERE object.bucket_id = 'temple-cards'
      AND card.sharing_method = 'card'
      AND card.status IN ('reported_complete','withdrawn')
      AND closed.closed_at <= now() - interval '72 hours'
    ORDER BY closed.closed_at, object.name
    LIMIT 100;
$$;

CREATE FUNCTION temple_private.pdf_retention_signature(request_minute bigint)
RETURNS text LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT encode(extensions.hmac(
        'temple-pdf-retention:v1:' || request_minute::text, decrypted_secret, 'sha256'
    ), 'hex')
    FROM vault.decrypted_secrets
    WHERE name = 'temple_pdf_retention_signing_key';
$$;

CREATE FUNCTION public.get_expired_temple_pdfs(p_request_minute bigint, p_signature text)
RETURNS text[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    current_minute bigint := floor(extract(epoch FROM now()) / 60)::bigint;
    expected text;
BEGIN
    IF p_request_minute IS NULL OR p_request_minute NOT BETWEEN current_minute - 2 AND current_minute + 1
        OR p_signature IS NULL OR p_signature !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Unauthorized retention request' USING ERRCODE = '42501';
    END IF;
    expected := temple_private.pdf_retention_signature(p_request_minute);
    IF expected IS NULL OR sha256(convert_to(expected, 'UTF8'))
        IS DISTINCT FROM sha256(convert_to(p_signature, 'UTF8')) THEN
        RAISE EXCEPTION 'Unauthorized retention request' USING ERRCODE = '42501';
    END IF;

    RETURN ARRAY(SELECT path FROM temple_private.expired_temple_pdf_paths());
END;
$$;

CREATE FUNCTION temple_private.run_pdf_retention(project_ref text)
RETURNS bigint LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    request_minute bigint := floor(extract(epoch FROM now()) / 60)::bigint;
    signature text;
BEGIN
    IF project_ref IS NULL OR project_ref !~ '^[a-z0-9]{20}$' THEN
        RAISE EXCEPTION 'Invalid project reference';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM temple_private.expired_temple_pdf_paths()) THEN
        RETURN NULL;
    END IF;
    signature := temple_private.pdf_retention_signature(request_minute);
    IF signature IS NULL THEN RAISE EXCEPTION 'Retention signing key is missing'; END IF;

    RETURN net.http_post(
        url := 'https://' || project_ref || '.supabase.co/functions/v1/expire-temple-pdfs',
        headers := jsonb_build_object(
            'content-type','application/json',
            'x-temple-retention-minute',request_minute::text,
            'x-temple-retention-signature',signature
        ),
        body := '{}'::jsonb,
        timeout_milliseconds := 30000
    );
END;
$$;

CREATE FUNCTION temple_private.schedule_pdf_retention(project_ref text)
RETURNS bigint LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
    IF project_ref IS NULL OR project_ref !~ '^[a-z0-9]{20}$' THEN
        RAISE EXCEPTION 'Invalid project reference';
    END IF;
    RETURN cron.schedule(
        'temple-pdf-retention',
        '*/15 * * * *',
        format('select temple_private.run_pdf_retention(%L)', project_ref)
    );
END;
$$;

REVOKE ALL ON FUNCTION temple_private.record_pdf_withdrawal(),
    temple_private.expired_temple_pdf_paths(), temple_private.pdf_retention_signature(bigint),
    temple_private.run_pdf_retention(text), temple_private.schedule_pdf_retention(text)
    FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_expired_temple_pdfs(bigint, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_expired_temple_pdfs(bigint, text) TO service_role;
