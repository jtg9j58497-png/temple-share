-- Run on a rehearsal database using a privileged psql connection.
-- Fictional records and Storage metadata roll back. No files or emails are sent.
BEGIN;

DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    ward_member uuid := gen_random_uuid();
    stake_member uuid := gen_random_uuid();
    other_member uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    other_stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    second_ward uuid := gen_random_uuid();
    outside_ward uuid := gen_random_uuid();
    ward_pdf uuid;
    stake_pdf uuid;
    ward_invite uuid;
    stake_invite uuid;
    card uuid;
    cards uuid[];
BEGIN
    INSERT INTO auth.users (id, email)
    SELECT actor, 'sharing-scope-' || actor::text || '@example.invalid'
    FROM unnest(ARRAY[sharer, ward_member, stake_member, other_member]) AS members(actor);
    INSERT INTO public.stakes (id, name) VALUES
        (stake, 'Fictional sharing scope stake ' || stake::text),
        (other_stake, 'Fictional sharing scope stake ' || other_stake::text);
    INSERT INTO public.wards (id, stake_id, name) VALUES
        (ward, stake, 'Fictional originating ward'),
        (second_ward, stake, 'Fictional neighboring ward'),
        (outside_ward, other_stake, 'Fictional ward outside the stake');
    INSERT INTO public.memberships (user_id, ward_id, status, verified_at) VALUES
        (sharer, ward, 'verified', now()), (ward_member, ward, 'verified', now()),
        (stake_member, second_ward, 'verified', now()), (other_member, outside_ward, 'verified', now());

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    SET LOCAL ROLE authenticated;
    ward_invite := public.publish_ordinance(ward, 'Fictional ward invitation', 'Endowment', 'ward', 'familysearch');
    stake_invite := public.publish_ordinance(ward, 'Fictional stake invitation', 'Endowment', 'stake', 'familysearch');
    ward_pdf := public.create_card_draft(ward, 'Fictional ward PDF', 'Endowment', 'ward');
    stake_pdf := public.create_card_draft(ward, 'Fictional stake PDF', 'Endowment', 'stake');
    cards := ARRAY[ward_invite, stake_invite, ward_pdf, stake_pdf];
    RESET ROLE;
    INSERT INTO storage.objects (bucket_id, name, metadata)
    SELECT 'temple-cards', id::text || '/card', '{"mimetype":"application/pdf","size":200}'
    FROM unnest(ARRAY[ward_pdf, stake_pdf]) AS pdf(id);
    SET LOCAL ROLE authenticated;
    PERFORM public.publish_card_draft(ward_pdf);
    PERFORM public.publish_card_draft(stake_pdf);

    PERFORM set_config('request.jwt.claim.sub', ward_member::text, true);
    IF (SELECT count(*) FROM public.shared_ordinances WHERE id = ANY(cards)) <> 4
       OR public.can_download_temple_card(ward_pdf) OR public.can_download_temple_card(stake_pdf) THEN
        RAISE EXCEPTION 'Same-ward browsing or unassigned PDF access was wrong';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', other_member::text, true);
    IF EXISTS (SELECT 1 FROM public.shared_ordinances WHERE id = ANY(cards))
       OR public.can_download_temple_card(ward_pdf) OR public.can_download_temple_card(stake_pdf) THEN
        RAISE EXCEPTION 'An outside-stake member could see a listing or PDF';
    END IF;
    FOREACH card IN ARRAY cards LOOP
        BEGIN
            PERFORM public.claim_ordinance(card, false);
            RAISE EXCEPTION 'An outside-stake member claimed an ordinance';
        EXCEPTION WHEN raise_exception THEN
            IF SQLERRM <> 'Ordinance unavailable' THEN RAISE; END IF;
        END;
    END LOOP;

    PERFORM set_config('request.jwt.claim.sub', stake_member::text, true);
    IF (SELECT count(*) FROM public.shared_ordinances WHERE id IN (stake_invite, stake_pdf)) <> 2
       OR EXISTS (SELECT 1 FROM public.shared_ordinances WHERE id IN (ward_invite, ward_pdf))
       OR public.can_download_temple_card(stake_pdf) THEN
        RAISE EXCEPTION 'Another ward could not browse stake listings or could see private ward listings or PDFs';
    END IF;
    FOREACH card IN ARRAY ARRAY[ward_invite, ward_pdf] LOOP
        BEGIN
            PERFORM public.claim_ordinance(card, false);
            RAISE EXCEPTION 'Another ward claimed a ward-only ordinance';
        EXCEPTION WHEN raise_exception THEN
            IF SQLERRM <> 'Ordinance unavailable' THEN RAISE; END IF;
        END;
    END LOOP;
    PERFORM public.claim_ordinance(stake_invite, false);
    PERFORM public.claim_ordinance(stake_pdf, false);
    IF NOT public.can_download_temple_card(stake_pdf)
       OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'temple-cards' AND name = stake_pdf::text || '/card') THEN
        RAISE EXCEPTION 'The stake assignee could not use only the guarded download path';
    END IF;
    PERFORM public.request_ordinance_return(stake_pdf);
    IF public.can_download_temple_card(stake_pdf) THEN
        RAISE EXCEPTION 'The former stake assignee retained PDF access after return';
    END IF;
    RESET ROLE;
    IF NOT EXISTS (SELECT 1 FROM public.shared_ordinances WHERE id = stake_pdf AND contributor_id = sharer
        AND ward_id = ward AND sharing_scope = 'stake' AND status = 'available' AND volunteer_id IS NULL) THEN
        RAISE EXCEPTION 'A return changed the source ward, sharer, or sharing scope';
    END IF;
END
$test$;

ROLLBACK;
SELECT 'Temple Share sharing scope checks passed.' AS result;
