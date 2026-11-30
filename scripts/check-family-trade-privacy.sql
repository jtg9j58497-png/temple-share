-- Run on a Temple Share rehearsal database with a privileged psql connection.
-- Every account, card, and Storage metadata record below is fictional and rolled back.
BEGIN;

DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    applicant uuid := gen_random_uuid();
    ward_admin uuid := gen_random_uuid();
    other_admin uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    other_ward uuid := gen_random_uuid();
    protected_name text := 'Fictional privacy test ancestor ' || left(ward::text, 8);
    membership uuid;
    original_card uuid;
    matching_card uuid;
    exchange_id uuid;
    trades jsonb;
BEGIN
    INSERT INTO auth.users (id, email)
    SELECT id, 'trade-privacy-' || id::text || '@example.invalid'
    FROM unnest(ARRAY[sharer, applicant, ward_admin, other_admin]) AS users(id);

    INSERT INTO public.profiles (id, full_name)
    SELECT id, 'Fictional trade privacy test member'
    FROM unnest(ARRAY[sharer, applicant, ward_admin, other_admin]) AS users(id)
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.stakes (id, name) VALUES (stake, 'Fictional privacy stake ' || stake::text);
    INSERT INTO public.wards (id, stake_id, name)
    VALUES (ward, stake, 'Fictional privacy ward'), (other_ward, stake, 'Fictional other ward');
    INSERT INTO public.memberships (user_id, ward_id, status, verified_at)
    VALUES (sharer, ward, 'verified', now()), (ward_admin, ward, 'verified', now()),
           (other_admin, other_ward, 'verified', now());
    INSERT INTO public.membership_administrators (user_id, authority, ward_id)
    VALUES (ward_admin, 'ward_admin', ward), (other_admin, 'ward_admin', other_ward);

    IF has_function_privilege('anon', 'public.list_family_name_trades()', 'execute')
       OR has_function_privilege('anon', 'public.count_incoming_family_trades()', 'execute')
       OR has_table_privilege('authenticated', 'temple_private.family_trade_offers', 'select')
       OR has_table_privilege('authenticated', 'temple_private.family_trade_exchanges', 'select')
       OR has_table_privilege('authenticated', 'temple_private.claim_chat_messages', 'select') THEN
        RAISE EXCEPTION 'Trade or chat data is directly accessible';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    SET LOCAL ROLE authenticated;
    original_card := public.create_family_trade_offer(
        gen_random_uuid(), ward, protected_name, 'Endowment', 'ward', 'male'
    );

    RESET ROLE;
    INSERT INTO storage.objects (bucket_id, name, metadata)
    VALUES ('temple-cards', original_card::text || '/card', '{"mimetype":"application/pdf","size":200}');
    SET LOCAL ROLE authenticated;
    PERFORM public.open_family_trade_offer(original_card);

    PERFORM set_config('request.jwt.claim.sub', applicant::text, true);
    UPDATE public.profiles SET ward_name = 'Fictional privacy ward' WHERE id = applicant;
    membership := public.request_membership(ward);
    trades := public.list_family_name_trades();
    IF jsonb_array_length(trades->'wards') <> 0
       OR jsonb_array_length(trades->'available') <> 0
       OR public.count_incoming_family_trades() <> 0
       OR public.can_download_temple_card(original_card) THEN
        RAISE EXCEPTION 'Pending membership granted trade access';
    END IF;
    BEGIN
        PERFORM public.create_family_trade_offer(
            gen_random_uuid(), ward, 'Fictional pending ancestor', 'Endowment', 'ward', 'female'
        );
        RAISE EXCEPTION 'A pending applicant created an offer';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Verified membership required' THEN RAISE; END IF;
    END;
    BEGIN
        PERFORM public.review_membership(membership, 'approve');
        RAISE EXCEPTION 'The applicant approved their own membership';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Membership review unavailable' THEN RAISE; END IF;
    END;

    PERFORM set_config('request.jwt.claim.sub', other_admin::text, true);
    BEGIN
        PERFORM public.review_membership(membership, 'approve');
        RAISE EXCEPTION 'The other ward administrator approved the membership';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Membership review unavailable' THEN RAISE; END IF;
    END;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    PERFORM public.review_membership(membership, 'approve');
    PERFORM set_config('request.jwt.claim.sub', applicant::text, true);
    trades := public.list_family_name_trades();
    IF NOT (trades->'available' @> jsonb_build_array(jsonb_build_object('id', original_card)))
       OR strpos(trades::text, protected_name) <> 0
       OR public.can_download_temple_card(original_card) THEN
        RAISE EXCEPTION 'Verified browsing did not preserve the family name and PDF privacy';
    END IF;
    matching_card := public.create_family_trade_offer(
        gen_random_uuid(), ward, 'Fictional matching ancestor', 'Endowment', 'ward', 'female'
    );

    RESET ROLE;
    INSERT INTO storage.objects (bucket_id, name, metadata)
    VALUES ('temple-cards', matching_card::text || '/card', '{"mimetype":"application/pdf","size":200}');
    SET LOCAL ROLE authenticated;
    PERFORM public.open_family_trade_offer(matching_card);
    exchange_id := public.propose_family_trade(matching_card, original_card);

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF public.count_incoming_family_trades() <> 1
       OR public.list_family_name_trades()#>>'{exchanges,0,assigned_card_id}' IS NOT NULL
       OR public.get_claim_chat(exchange_id) IS NOT NULL
       OR public.can_download_temple_card(matching_card) THEN
        RAISE EXCEPTION 'A pending trade exposed an assignment, chat or PDF';
    END IF;
    PERFORM public.respond_family_trade(exchange_id, 'accept');
    IF public.count_incoming_family_trades() <> 0
       OR public.list_family_name_trades()#>>'{exchanges,0,assigned_card_id}' IS DISTINCT FROM matching_card::text
       OR NOT public.can_download_temple_card(matching_card) THEN
        RAISE EXCEPTION 'The sharer did not receive their expected assignment after acceptance';
    END IF;
    PERFORM public.send_claim_chat(exchange_id, exchange_id, 'Fictional private trade message', false);

    PERFORM set_config('request.jwt.claim.sub', applicant::text, true);
    IF public.list_family_name_trades()#>>'{exchanges,0,assigned_card_id}' IS DISTINCT FROM original_card::text
       OR NOT public.can_download_temple_card(original_card)
       OR public.get_claim_chat(exchange_id)#>>'{messages,0,message}' IS DISTINCT FROM 'Fictional private trade message' THEN
        RAISE EXCEPTION 'The second participant did not receive the matching card and private chat';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', other_admin::text, true);
    IF jsonb_array_length(public.list_family_name_trades()->'exchanges') <> 0
       OR public.get_claim_chat(exchange_id) IS NOT NULL
       OR public.can_download_temple_card(original_card)
       OR public.can_download_temple_card(matching_card) THEN
        RAISE EXCEPTION 'An unrelated account saw a private trade, chat or card';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', ward_admin::text, true);
    PERFORM public.revoke_membership(membership);
    PERFORM set_config('request.jwt.claim.sub', applicant::text, true);
    IF public.list_family_name_trades()#>>'{exchanges,0,assigned_card_id}' IS NOT NULL
       OR public.get_claim_chat(exchange_id) IS NOT NULL
       OR public.can_download_temple_card(original_card)
       OR EXISTS (SELECT 1 FROM public.shared_ordinances WHERE id = original_card)
       OR NOT EXISTS (
           SELECT 1 FROM public.list_revoked_pdf_cards_for_return() WHERE ordinance_id = original_card
       ) THEN
        RAISE EXCEPTION 'Revocation did not protect the held card or preserve the return action';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF public.get_claim_chat(exchange_id) IS NOT NULL
       OR public.can_download_temple_card(matching_card)
       OR public.list_family_name_trades()#>>'{exchanges,0,assigned_card_id}' IS NOT NULL THEN
        RAISE EXCEPTION 'The other participant retained access to the held trade';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', applicant::text, true);
    PERFORM public.request_ordinance_return(original_card);
    PERFORM set_config('request.jwt.claim.sub', sharer::text, true);
    IF NOT (public.list_family_name_trades()->'my_offers' @>
            jsonb_build_array(jsonb_build_object('id', original_card, 'status', 'open')))
       OR NOT EXISTS (
           SELECT 1 FROM public.shared_ordinances
           WHERE id = original_card AND status = 'draft' AND family_trade_only AND volunteer_id IS NULL
       ) THEN
        RAISE EXCEPTION 'The returned card did not reopen in its original trade channel';
    END IF;
    RESET ROLE;
END
$test$;

ROLLBACK;
SELECT 'Family Name Trade privacy checks passed.' AS result;
