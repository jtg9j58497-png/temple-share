-- Run on a Temple Share rehearsal database with a privileged psql connection.
-- Uses rolled-back fictional metadata. It never invokes the job or the Storage API.
BEGIN;

DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    server uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    fixture text;
    card uuid;
    returned_card uuid;
    withdrawn_card uuid;
    fixture_paths text[] := ARRAY[]::text[];
    expected_paths text[] := ARRAY[]::text[];
    actual_paths text[];
    request_minute bigint := floor(extract(epoch FROM now()) / 60)::bigint;
    signature text;
    stale_signature text;
BEGIN
    INSERT INTO auth.users (id, email)
    SELECT actor, 'pdf-retention-test-' || actor::text || '@example.invalid'
    FROM unnest(ARRAY[sharer, server]) AS accounts(actor);

    INSERT INTO public.profiles (id, full_name)
    SELECT actor, 'Fictional PDF retention test member'
    FROM unnest(ARRAY[sharer, server]) AS accounts(actor)
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.stakes (id, name) VALUES (stake, 'Fictional PDF retention test ' || stake::text);
    INSERT INTO public.wards (id, stake_id, name) VALUES (ward, stake, 'Fictional PDF retention test ward');
    INSERT INTO public.memberships (user_id, ward_id, status, verified_at)
    VALUES (sharer, ward, 'verified', now()), (server, ward, 'verified', now());

    FOREACH fixture IN ARRAY ARRAY[
        'completed_at_cutoff', 'completed_just_before_cutoff', 'completed_without_date',
        'withdrawn_at_cutoff', 'newly_withdrawn', 'active', 'held', 'returned', 'draft'
    ] LOOP
        card := gen_random_uuid();
        fixture_paths := array_append(fixture_paths, card::text || '/card');
        INSERT INTO storage.objects (bucket_id, name, metadata)
        VALUES ('temple-cards', card::text || '/card', '{"mimetype":"application/pdf","size":200}');
        INSERT INTO public.shared_ordinances (
            id, contributor_id, volunteer_id, ward_id, deceased_name, ordinance_type,
            sharing_scope, sharing_method, status, completed_at, return_held_at, return_previous_status
        ) VALUES (
            card, sharer, CASE WHEN fixture IN ('active', 'held', 'returned') THEN server END,
            ward, 'Fictional retention fixture ' || fixture, 'Endowment', 'ward', 'card',
            CASE
                WHEN fixture LIKE 'completed%' THEN 'reported_complete'
                WHEN fixture IN ('active', 'returned') THEN 'ready_to_perform'
                WHEN fixture = 'held' THEN 'return_pending'
                ELSE 'draft'
            END,
            CASE
                WHEN fixture = 'completed_at_cutoff' THEN now() - interval '72 hours'
                WHEN fixture = 'completed_just_before_cutoff' THEN now() - interval '72 hours' + interval '1 second'
            END,
            CASE WHEN fixture = 'held' THEN now() - interval '100 hours' END,
            CASE WHEN fixture = 'held' THEN 'ready_to_perform' END
        );

        IF fixture = 'returned' THEN
            returned_card := card;
        ELSIF fixture IN ('withdrawn_at_cutoff', 'newly_withdrawn') THEN
            IF fixture = 'withdrawn_at_cutoff' THEN withdrawn_card := card; END IF;
            PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
            SET LOCAL ROLE authenticated;
            PERFORM public.withdraw_ordinance(card);
            RESET ROLE;
            IF (SELECT withdrawn_at FROM public.shared_ordinances WHERE id = card) IS DISTINCT FROM now() THEN
                RAISE EXCEPTION 'Withdrawal did not record a closure timestamp';
            END IF;
        END IF;
        IF fixture IN ('completed_at_cutoff', 'withdrawn_at_cutoff') THEN
            expected_paths := array_append(expected_paths, card::text || '/card');
        END IF;
    END LOOP;

    UPDATE public.shared_ordinances SET withdrawn_at = now() - interval '72 hours' WHERE id = withdrawn_card;
    UPDATE public.shared_ordinances SET updated_at = now() WHERE id = withdrawn_card;
    PERFORM set_config('request.jwt.claim.sub', server::text, true);
    SET LOCAL ROLE authenticated;
    PERFORM public.request_ordinance_return(returned_card);
    RESET ROLE;

    card := gen_random_uuid();
    fixture_paths := array_append(fixture_paths, card::text || '/card');
    INSERT INTO storage.objects (bucket_id, name, metadata)
    VALUES ('temple-cards', card::text || '/card', '{"mimetype":"application/pdf","size":200}');

    IF has_function_privilege('anon', 'public.get_expired_temple_pdfs(bigint,text)', 'execute')
       OR has_function_privilege('authenticated', 'public.get_expired_temple_pdfs(bigint,text)', 'execute')
       OR has_function_privilege('authenticated', 'temple_private.run_pdf_retention(text)', 'execute')
       OR has_function_privilege('authenticated', 'temple_private.pdf_retention_signature(bigint)', 'execute') THEN
        RAISE EXCEPTION 'Retention candidates, signing, or dispatch are available to app users';
    END IF;

    signature := temple_private.pdf_retention_signature(request_minute);
    stale_signature := temple_private.pdf_retention_signature(request_minute - 3);
    SET LOCAL ROLE service_role;
    SELECT array_agg(path ORDER BY path) INTO actual_paths
    FROM unnest(public.get_expired_temple_pdfs(request_minute, signature)) AS files(path)
    WHERE path = ANY(fixture_paths);
    IF actual_paths IS DISTINCT FROM (SELECT array_agg(path ORDER BY path) FROM unnest(expected_paths) AS files(path)) THEN
        RAISE EXCEPTION 'The 72-hour cutoff selected the wrong fixture files';
    END IF;
    BEGIN
        PERFORM public.get_expired_temple_pdfs(request_minute, repeat('0', 64));
        RAISE EXCEPTION 'An incorrect signature was accepted';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.get_expired_temple_pdfs(request_minute - 3, stale_signature);
        RAISE EXCEPTION 'A stale signature was accepted';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;
END
$test$;

ROLLBACK;
SELECT 'Three-day PDF retention checks passed.' AS result;
