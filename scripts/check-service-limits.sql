-- Run against a rehearsal database using a privileged psql connection.
-- Fictional rows only. No email, Storage writes, or persistent changes.
BEGIN;

DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    server uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    pdf_key uuid := gen_random_uuid();
    failed_pdf_key uuid := gen_random_uuid();
    failed_invite_key uuid := gen_random_uuid();
    failed_daily_key uuid := gen_random_uuid();
    pdf_entry jsonb;
    invite_entries jsonb;
    pdf_entries jsonb;
    invite_ids uuid[];
    pdf_ids uuid[];
    completed_card uuid;
BEGIN
    INSERT INTO auth.users (id, email) VALUES
        (sharer, 'service-limits-' || sharer::text || '@example.invalid'),
        (server, 'service-limits-' || server::text || '@example.invalid');
    INSERT INTO public.stakes (id, name) VALUES (stake, 'Fictional service limits stake ' || stake::text);
    INSERT INTO public.wards (id, stake_id, name) VALUES (ward, stake, 'Fictional service limits ward');
    INSERT INTO public.memberships (user_id, ward_id, status, verified_at)
    VALUES (sharer, ward, 'verified', now()), (server, ward, 'verified', now());

    pdf_entry := jsonb_build_object('ward_id', ward, 'deceased_name', 'Fictional card',
        'ordinance_type', 'Endowment', 'sharing_scope', 'ward', 'sharing_method', 'card');
    SELECT jsonb_agg(pdf_entry || jsonb_build_object('deceased_name', 'Fictional PDF ' || n) ORDER BY n)
      INTO pdf_entries FROM generate_series(1, 12) n;
    SELECT jsonb_agg(pdf_entry || jsonb_build_object('deceased_name', 'Fictional invitation ' || n,
        'sharing_method', 'familysearch') ORDER BY n)
      INTO invite_entries FROM generate_series(1, 100) n;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    SET LOCAL ROLE authenticated;
    invite_ids := public.publish_ordinance_batch(gen_random_uuid(), invite_entries);
    IF cardinality(invite_ids) IS DISTINCT FROM 100 THEN RAISE EXCEPTION 'The 100-invitation batch did not succeed'; END IF;
    BEGIN
        PERFORM public.publish_ordinance_batch(failed_invite_key, invite_entries || jsonb_build_array(invite_entries->0));
        RAISE EXCEPTION 'The 101-invitation batch was accepted';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Batch must contain 1 to 100 opportunities' THEN RAISE; END IF;
    END;
    pdf_ids := public.prepare_card_batch(pdf_key, pdf_entries);
    IF cardinality(pdf_ids) IS DISTINCT FROM 12 THEN RAISE EXCEPTION 'The 12-PDF batch did not succeed'; END IF;
    BEGIN
        PERFORM public.prepare_card_batch(failed_pdf_key, pdf_entries || jsonb_build_array(pdf_entry));
        RAISE EXCEPTION 'The 13-PDF batch was accepted';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'A submission can include at most 12 PDF cards' THEN RAISE; END IF;
    END;

    FOR n IN 113..299 LOOP
        PERFORM public.create_card_draft(ward, 'Fictional quota draft ' || n, 'Endowment', 'ward');
    END LOOP;
    BEGIN
        PERFORM public.prepare_card_batch(failed_daily_key, jsonb_build_array(pdf_entry, pdf_entry));
        RAISE EXCEPTION 'A batch crossed the daily ordinance limit';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Daily ordinance submission limit reached' THEN RAISE; END IF;
    END;
    PERFORM public.create_card_draft(ward, 'Fictional quota draft 300', 'Endowment', 'ward');
    BEGIN
        PERFORM public.create_card_draft(ward, 'Fictional quota draft 301', 'Endowment', 'ward');
        RAISE EXCEPTION 'The 301st ordinance was accepted';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Daily ordinance submission limit reached' THEN RAISE; END IF;
    END;
    IF public.prepare_card_batch(pdf_key, pdf_entries) IS DISTINCT FROM pdf_ids THEN
        RAISE EXCEPTION 'A retry at the daily limit changed the existing PDF draft IDs';
    END IF;
    RESET ROLE;
    IF (SELECT count(*) FROM public.shared_ordinances WHERE contributor_id = sharer) <> 300
       OR EXISTS (SELECT 1 FROM public.ordinance_batches WHERE contributor_id = sharer
           AND submission_key IN (failed_pdf_key, failed_invite_key, failed_daily_key)) THEN
        RAISE EXCEPTION 'A rejected submission left a partial ordinance or batch';
    END IF;
    UPDATE public.shared_ordinances SET created_at = now() - interval '24 hours 1 minute'
    WHERE id = pdf_ids[1] AND contributor_id = sharer;
    SET LOCAL ROLE authenticated;
    PERFORM public.create_card_draft(ward, 'Fictional draft after the window moved', 'Endowment', 'ward');
    RESET ROLE;
    IF (SELECT count(*) FROM public.shared_ordinances WHERE contributor_id = sharer) <> 301 THEN
        RAISE EXCEPTION 'A draft that aged out did not free one slot';
    END IF;

    completed_card := invite_ids[1];
    SET LOCAL ROLE authenticated;
    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    PERFORM public.claim_ordinance(completed_card, false);
    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    PERFORM public.mark_invitation_sent(completed_card);
    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    PERFORM public.accept_invitation(completed_card);
    PERFORM public.report_completion(completed_card);

    FOR n IN 1..100 LOOP
        PERFORM public.send_gratitude(completed_card, 'Fictional thank-you ' || n);
    END LOOP;
    BEGIN
        PERFORM public.send_gratitude(completed_card, 'Fictional hourly overflow');
        RAISE EXCEPTION 'The 101st hourly thank-you was accepted';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Hourly gratitude message limit reached' THEN RAISE; END IF;
    END;
    RESET ROLE;
    UPDATE public.gratitude_messages SET created_at = now() - interval '61 minutes' WHERE sender_id = server;
    SET LOCAL ROLE authenticated;
    FOR n IN 101..200 LOOP
        PERFORM public.send_gratitude(completed_card, 'Fictional thank-you ' || n);
    END LOOP;
    RESET ROLE;
    IF (SELECT count(*) FROM public.gratitude_messages WHERE sender_id = server) <> 200 THEN
        RAISE EXCEPTION 'The next hour did not accept another 100 thank-yous';
    END IF;
END
$test$;

ROLLBACK;
SELECT 'Temple Share service limit checks passed.' AS result;
