-- Limit newly prepared PDF card submissions. Existing drafts retain their original IDs for safe retry.
CREATE OR REPLACE FUNCTION public.prepare_card_batch(p_submission_key uuid, p_entries jsonb)
 RETURNS uuid[]
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user uuid := auth.uid();
    v_batch_id uuid;
    v_payload jsonb;
    v_ids uuid[];
    v_entry jsonb;
    v_id uuid;
BEGIN
    IF v_user IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF p_submission_key IS NULL
       OR p_entries IS NULL
       OR jsonb_typeof(p_entries) <> 'array' THEN
        RAISE EXCEPTION 'Invalid batch submission';
    END IF;

    IF jsonb_array_length(p_entries) = 0 THEN
        RAISE EXCEPTION 'A PDF submission must include at least one card';
    END IF;

    IF jsonb_array_length(p_entries) > 100 THEN
        RAISE EXCEPTION 'A submission can include at most 12 PDF cards';
    END IF;

    INSERT INTO public.ordinance_batches (
        contributor_id,
        submission_key,
        submission_payload
    )
    VALUES (
        v_user,
        p_submission_key,
        p_entries
    )
    ON CONFLICT (contributor_id, submission_key)
    DO NOTHING;

    SELECT id, submission_payload, ordinance_ids
    INTO v_batch_id, v_payload, v_ids
    FROM public.ordinance_batches
    WHERE contributor_id = v_user
      AND submission_key = p_submission_key
    FOR UPDATE;

    IF v_payload IS DISTINCT FROM p_entries THEN
        RAISE EXCEPTION
            'Submission key already used with different entries';
    END IF;

    FOR v_entry IN
        SELECT value
        FROM jsonb_array_elements(p_entries)
    LOOP
        IF jsonb_typeof(v_entry) <> 'object'
           OR (v_entry->>'sharing_method')
              IS DISTINCT FROM 'card' THEN
            RAISE EXCEPTION
                'Only PDF card entries are allowed';
        END IF;
    END LOOP;

    IF cardinality(v_ids) > 0 THEN
        RETURN v_ids;
    END IF;

    IF jsonb_array_length(p_entries) > 12 THEN
        RAISE EXCEPTION 'A submission can include at most 12 PDF cards';
    END IF;

    FOR v_entry IN
        SELECT value
        FROM jsonb_array_elements(p_entries)
    LOOP
        v_id := public.create_card_draft(
            (v_entry->>'ward_id')::uuid,
            v_entry->>'deceased_name',
            v_entry->>'ordinance_type',
            v_entry->>'sharing_scope'
        );

        v_ids := array_append(v_ids, v_id);
    END LOOP;

    UPDATE public.ordinance_batches
    SET ordinance_ids = v_ids
    WHERE id = v_batch_id;

    RETURN v_ids;
END;
$function$;
