CREATE OR REPLACE FUNCTION public.get_claim_chat(p_ordinance_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    viewer uuid := auth.uid();
    o public.shared_ordinances;
    partner uuid;
    partner_name text;
    writable boolean;
    history jsonb;
BEGIN
    SELECT * INTO o FROM public.shared_ordinances
    WHERE id = p_ordinance_id AND claim_chat_id IS NOT NULL
        AND viewer IN (contributor_id, volunteer_id);
    IF NOT FOUND THEN RETURN NULL; END IF;

    writable := temple_private.claim_chat_can_write(o);
    IF NOT writable AND o.status <> 'reported_complete' THEN RETURN NULL; END IF;

    partner := CASE WHEN viewer = o.contributor_id THEN o.volunteer_id ELSE o.contributor_id END;
    SELECT NULLIF(btrim(full_name), '') INTO partner_name FROM public.profiles WHERE id = partner;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', m.id, 'mine', m.sender_id = viewer, 'message', m.message,
        'created_at', m.created_at, 'is_gratitude', m.is_gratitude
    ) ORDER BY m.created_at, m.id), '[]'::jsonb) INTO history
    FROM (
        SELECT c.id, c.sender_id, c.message, c.created_at,
            false AS is_gratitude
        FROM temple_private.claim_chat_messages c
        WHERE writable AND c.claim_chat_id = o.claim_chat_id
        UNION ALL
        SELECT g.id, g.sender_id, g.message, g.created_at, true
        FROM public.gratitude_messages g
        WHERE o.status = 'reported_complete' AND g.ordinance_id = o.id
            AND g.sender_id IN (o.contributor_id, o.volunteer_id)
    ) m;

    RETURN jsonb_build_object(
        'claim_id', o.claim_chat_id, 'can_write', writable,
        'can_thank', writable AND o.status = 'reported_complete',
        'partner_name', coalesce(partner_name, CASE WHEN viewer = o.contributor_id THEN 'Server' ELSE 'Sharer' END),
        'messages', history
    );
END;
$$;

CREATE FUNCTION public.send_claim_chat(
    p_ordinance_id uuid, p_claim_id uuid, p_message text, p_is_gratitude boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    sender uuid := auth.uid();
    o public.shared_ordinances;
    sent_id uuid;
BEGIN
    IF p_message IS NULL OR char_length(btrim(p_message)) NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Message must contain 1 to 1000 characters';
    END IF;

    SELECT * INTO o FROM public.shared_ordinances
    WHERE id = p_ordinance_id AND claim_chat_id = p_claim_id
        AND sender IN (contributor_id, volunteer_id)
    FOR UPDATE;
    IF NOT FOUND OR NOT temple_private.claim_chat_can_write(o) THEN
        RAISE EXCEPTION 'This conversation is unavailable';
    END IF;

    IF p_is_gratitude THEN
        RETURN public.send_gratitude(o.id, p_message);
    ELSE
        INSERT INTO temple_private.claim_chat_messages (claim_chat_id, ordinance_id, sender_id, message)
        VALUES (o.claim_chat_id, o.id, sender, btrim(p_message)) RETURNING id INTO sent_id;
    END IF;
    RETURN sent_id;
END;
$$;

-- Keep the text signature available to browsers that loaded the previous page.
CREATE OR REPLACE FUNCTION public.send_claim_chat(
    p_ordinance_id uuid, p_claim_id uuid, p_message text, p_thank_you_level text DEFAULT NULL
)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
    SELECT public.send_claim_chat(p_ordinance_id, p_claim_id, p_message,
        p_thank_you_level IS NOT NULL);
$$;

REVOKE ALL ON FUNCTION public.send_claim_chat(uuid, uuid, text, boolean)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.send_claim_chat(uuid, uuid, text, boolean)
    TO authenticated;
