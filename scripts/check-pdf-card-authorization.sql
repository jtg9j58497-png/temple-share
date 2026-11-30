-- Run on a Temple Share rehearsal database with a privileged psql connection.
-- All records roll back. The fixture simulates Storage metadata without uploading files.
BEGIN;

DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    server uuid := gen_random_uuid();
    second_server uuid := gen_random_uuid();
    ward_admin uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    server_membership uuid;
    card uuid;
    path text;
BEGIN
    INSERT INTO auth.users (id, email)
    SELECT actor, 'pdf-permission-' || actor::text || '@example.invalid'
    FROM unnest(ARRAY[sharer, server, second_server, ward_admin]) AS accounts(actor);

    INSERT INTO public.profiles (id, full_name)
    SELECT actor, 'Fictional PDF authorization test member'
    FROM unnest(ARRAY[sharer, server, second_server, ward_admin]) AS accounts(actor)
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.stakes (id, name) VALUES (stake, 'Fictional PDF authorization stake ' || stake::text);
    INSERT INTO public.wards (id, stake_id, name) VALUES (ward, stake, 'Fictional PDF authorization ward');
    INSERT INTO public.memberships (user_id, ward_id, status, verified_at)
    SELECT actor, ward, 'verified', now()
    FROM unnest(ARRAY[sharer, server, second_server, ward_admin]) AS accounts(actor);
    SELECT id INTO STRICT server_membership FROM public.memberships WHERE user_id = server AND ward_id = ward;
    INSERT INTO public.membership_administrators (user_id, authority, ward_id)
    VALUES (ward_admin, 'ward_admin', ward);

    IF has_function_privilege('anon', 'public.can_download_temple_card(uuid)', 'execute')
       OR NOT has_function_privilege('authenticated', 'public.can_download_temple_card(uuid)', 'execute') THEN
        RAISE EXCEPTION 'Unexpected access grants on the card download check';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    SET LOCAL ROLE authenticated;
    card := public.create_card_draft(ward, 'Fictional PDF authorization ancestor', 'Endowment', 'ward');
    path := card::text || '/card';
    BEGIN
        PERFORM public.publish_card_draft(card);
        RAISE EXCEPTION 'A PDF card was published without an upload';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'PDF upload required' THEN RAISE; END IF;
    END;
    BEGIN
        INSERT INTO storage.objects (bucket_id, name, metadata)
        VALUES ('temple-cards', path, '{"mimetype":"application/pdf","size":200}');
        RAISE EXCEPTION 'The Sharer could upload directly to Storage';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    RESET ROLE;
    INSERT INTO storage.objects (bucket_id, name, metadata)
    VALUES ('temple-cards', path, '{"mimetype":"application/pdf","size":200}');
    SET LOCAL ROLE authenticated;
    PERFORM public.publish_card_draft(card);
    IF NOT public.can_download_temple_card(card)
       OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'temple-cards' AND name = path) THEN
        RAISE EXCEPTION 'The Sharer could not use the guarded download path or could read Storage directly';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'A prospective Server could download before claiming';
    END IF;
    PERFORM public.claim_ordinance(card, false);
    IF NOT public.can_download_temple_card(card)
       OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'temple-cards' AND name = path) THEN
        RAISE EXCEPTION 'A claimed card did not use only the guarded download path';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', second_server::text, true);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'An unrelated verified member could download the assigned card';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'A ward administrator could download someone else''s assigned card';
    END IF;
    PERFORM public.revoke_membership(server_membership);

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    IF public.can_download_temple_card(card)
       OR EXISTS (SELECT 1 FROM public.shared_ordinances WHERE id = card)
       OR NOT EXISTS (
           SELECT 1 FROM public.list_revoked_pdf_cards_for_return() WHERE ordinance_id = card
       ) THEN
        RAISE EXCEPTION 'Revocation retained PDF data or removed the safe return action';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', second_server::text, true);
    BEGIN
        PERFORM public.repost_held_pdf_card(card, true);
        RAISE EXCEPTION 'A non-admin reposted the held card';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'This held card is unavailable for reposting. The sharer must have verified membership.'
        THEN RAISE; END IF;
    END;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    BEGIN
        PERFORM public.repost_held_pdf_card(card, false);
        RAISE EXCEPTION 'A held card was reposted without confirmation';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Confirm in Church records that the ordinance is incomplete' THEN RAISE; END IF;
    END;
    PERFORM public.repost_held_pdf_card(card, true);
    PERFORM public.reinstate_membership(server_membership);

    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'Reinstatement restored the old PDF assignment';
    END IF;
    PERFORM public.claim_ordinance(card, false);
    IF NOT public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'The new claim did not authorize a PDF download';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    PERFORM public.revoke_membership(server_membership);
    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    PERFORM public.request_ordinance_return(card);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'The former Server retained access after returning the card';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF NOT EXISTS (
        SELECT 1 FROM public.shared_ordinances
        WHERE id = card AND contributor_id = sharer AND ward_id = ward AND sharing_scope = 'ward'
          AND status = 'available' AND volunteer_id IS NULL
    ) THEN
        RAISE EXCEPTION 'Voluntary return did not restore the original Sharer and sharing scope';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', second_server::text, true);
    PERFORM public.claim_ordinance(card, false);
    PERFORM public.report_completion(card);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'The Server could still download the completed card';
    END IF;
    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF public.can_download_temple_card(card) THEN
        RAISE EXCEPTION 'The Sharer could still download the completed card';
    END IF;
    RESET ROLE;
END
$test$;

ROLLBACK;
SELECT 'PDF card authorization checks passed.' AS result;
