-- Run on a Temple Share rehearsal database with a privileged psql connection.
-- The test creates and rolls back fictional records. It sends no invitations or emails.
BEGIN;

DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    server uuid := gen_random_uuid();
    next_server uuid := gen_random_uuid();
    ward_admin uuid := gen_random_uuid();
    applicant uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    server_email text := 'share-serve-' || server::text || '@example.invalid';
    server_membership uuid;
    consented uuid;
    private_claim uuid;
    old_thread uuid;
    new_thread uuid;
    private_thread uuid;
    chat jsonb;
BEGIN
    INSERT INTO auth.users (id, email)
    SELECT actor, 'share-serve-' || actor::text || '@example.invalid'
    FROM unnest(ARRAY[sharer, server, next_server, ward_admin, applicant]) AS accounts(actor);

    INSERT INTO public.profiles (id, full_name)
    SELECT actor, 'Fictional Share and Serve test member'
    FROM unnest(ARRAY[sharer, server, next_server, ward_admin, applicant]) AS accounts(actor)
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.stakes (id, name) VALUES (stake, 'Fictional Share and Serve stake ' || stake::text);
    INSERT INTO public.wards (id, stake_id, name) VALUES (ward, stake, 'Fictional Share and Serve ward');
    INSERT INTO public.memberships (user_id, ward_id, status, verified_at)
    SELECT actor, ward, 'verified', now()
    FROM unnest(ARRAY[sharer, server, next_server, ward_admin]) AS accounts(actor);
    INSERT INTO public.memberships (user_id, ward_id, status) VALUES (applicant, ward, 'pending');
    SELECT id INTO STRICT server_membership FROM public.memberships WHERE user_id = server AND ward_id = ward;
    INSERT INTO public.membership_administrators (user_id, authority, ward_id)
    VALUES (ward_admin, 'ward_admin', ward);

    IF has_function_privilege('anon', 'public.get_volunteer_email(uuid)', 'execute')
       OR has_function_privilege('anon', 'public.get_claim_chat(uuid)', 'execute')
       OR has_function_privilege('anon', 'public.send_claim_chat(uuid,uuid,text,boolean)', 'execute')
       OR has_function_privilege('anon', 'public.list_gratitude(uuid)', 'execute')
       OR has_table_privilege('authenticated', 'public.gratitude_messages', 'select')
       OR has_table_privilege('authenticated', 'temple_private.claim_chat_messages', 'select') THEN
        RAISE EXCEPTION 'Email or chat has an unexpected direct access grant';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    SET LOCAL ROLE authenticated;
    consented := public.publish_ordinance(
        ward, 'Fictional ancestor with consent', 'Endowment', 'ward', 'familysearch'
    );
    private_claim := public.publish_ordinance(
        ward, 'Fictional ancestor without consent', 'Endowment', 'ward', 'familysearch'
    );

    PERFORM set_config('request.jwt.claim.sub', applicant::text, true);
    IF EXISTS (SELECT 1 FROM public.shared_ordinances WHERE id = consented) THEN
        RAISE EXCEPTION 'A pending member could see the available ordinance';
    END IF;
    BEGIN
        PERFORM public.claim_ordinance(consented, true);
        RAISE EXCEPTION 'A pending member claimed the available ordinance';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Ordinance unavailable' THEN RAISE; END IF;
    END;

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    PERFORM public.claim_ordinance(consented, true);
    PERFORM public.claim_ordinance(private_claim, false);
    old_thread := (public.get_claim_chat(consented)->>'claim_id')::uuid;
    chat := public.get_claim_chat(private_claim);
    private_thread := (chat->>'claim_id')::uuid;
    IF old_thread IS NULL OR private_thread IS NULL
       OR chat->>'can_write' IS DISTINCT FROM 'true'
       OR chat->>'can_thank' IS DISTINCT FROM 'false' THEN
        RAISE EXCEPTION 'The expected chat or thank-you state is wrong immediately after claiming';
    END IF;
    PERFORM public.send_claim_chat(consented, old_thread, 'Fictional message for the original Server', false);
    PERFORM public.send_claim_chat(private_claim, private_thread, 'Fictional message without email consent', false);
    BEGIN
        PERFORM public.send_claim_chat(private_claim, private_thread, 'Fictional early thank-you', true);
        RAISE EXCEPTION 'A thank-you was sent before completion';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Gratitude access denied' THEN RAISE; END IF;
    END;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    IF public.get_volunteer_email(consented) IS NOT NULL
       OR public.get_claim_chat(consented) IS NOT NULL
       OR public.get_claim_chat(private_claim) IS NOT NULL THEN
        RAISE EXCEPTION 'A nonparticipant ward admin could see someone else''s email or chat';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF public.get_volunteer_email(consented) IS DISTINCT FROM server_email
       OR public.get_volunteer_email(private_claim) IS NOT NULL
       OR public.get_claim_chat(private_claim)#>>'{messages,0,message}' IS DISTINCT FROM
            'Fictional message without email consent' THEN
        RAISE EXCEPTION 'The Sharer did not receive the correct consented email and private message';
    END IF;
    PERFORM public.mark_invitation_sent(private_claim);

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    BEGIN
        PERFORM public.report_completion(private_claim);
        RAISE EXCEPTION 'Completion was accepted before invitation acceptance';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Completion action unavailable' THEN RAISE; END IF;
    END;
    PERFORM public.accept_invitation(private_claim);
    PERFORM public.report_completion(private_claim);
    IF public.get_claim_chat(private_claim)->>'can_thank' IS DISTINCT FROM 'true' THEN
        RAISE EXCEPTION 'Circle of Gratitude did not open after completion';
    END IF;
    PERFORM public.send_claim_chat(private_claim, private_thread, 'Fictional private thank-you', true);
    PERFORM public.request_ordinance_return(consented);

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF NOT (public.get_claim_chat(private_claim)->'messages' @>
        '[{"message":"Fictional private thank-you","is_gratitude":true}]'::jsonb) THEN
        RAISE EXCEPTION 'The Sharer could not read the completed thank-you';
    END IF;
    PERFORM public.review_ordinance_return(consented, 'approve', true);

    PERFORM set_config('request.jwt.claim.sub', next_server::text, true);
    PERFORM public.claim_ordinance(consented, false);
    chat := public.get_claim_chat(consented);
    new_thread := (chat->>'claim_id')::uuid;
    IF new_thread IS NULL OR new_thread = old_thread OR jsonb_array_length(chat->'messages') <> 0
       OR public.get_claim_chat(private_claim) IS NOT NULL THEN
        RAISE EXCEPTION 'The replacement Server could read an earlier private conversation';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    IF public.get_claim_chat(consented) IS NOT NULL THEN
        RAISE EXCEPTION 'The former Server could read the new claim';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    BEGIN
        PERFORM public.send_claim_chat(consented, old_thread, 'Fictional stale message', false);
        RAISE EXCEPTION 'A stale chat message was delivered to the replacement Server';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'This conversation is unavailable' THEN RAISE; END IF;
    END;
    IF public.get_volunteer_email(consented) IS NOT NULL THEN
        RAISE EXCEPTION 'The replacement claim inherited email consent';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    IF public.get_claim_chat(private_claim) IS NOT NULL
       OR EXISTS (SELECT 1 FROM public.list_gratitude(private_claim)) THEN
        RAISE EXCEPTION 'A nonparticipant ward admin could read the completed thank-you';
    END IF;
    PERFORM public.revoke_membership(server_membership);

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    chat := public.get_claim_chat(private_claim);
    IF chat->>'can_write' IS DISTINCT FROM 'false'
       OR NOT (chat->'messages' @> '[{"message":"Fictional private thank-you","is_gratitude":true}]'::jsonb) THEN
        RAISE EXCEPTION 'Revocation did not preserve read-only thank-you history';
    END IF;
    BEGIN
        PERFORM public.send_claim_chat(private_claim, private_thread, 'Fictional revoked send', false);
        RAISE EXCEPTION 'The revoked Server sent a new chat message';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'This conversation is unavailable' THEN RAISE; END IF;
    END;
    RESET ROLE;
END
$test$;

ROLLBACK;
SELECT 'Share and Serve privacy checks passed.' AS result;
