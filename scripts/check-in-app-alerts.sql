-- Fictional alerts only. Run using a privileged connection to a rehearsal project.
BEGIN;
DO $test$
DECLARE
    sharer uuid := gen_random_uuid();
    server uuid := gen_random_uuid();
    admin uuid := gen_random_uuid();
    outside_admin uuid := gen_random_uuid();
    applicant uuid := gen_random_uuid();
    stake uuid := gen_random_uuid();
    ward uuid := gen_random_uuid();
    other_ward uuid := gen_random_uuid();
    membership uuid;
    card uuid;
    thread uuid;
    first_message uuid;
    second_message uuid;
    outgoing_trade uuid;
    incoming_trade uuid;
    exchange uuid;
    alerts jsonb;
BEGIN
    INSERT INTO auth.users (id, email)
    SELECT u.id, 'alert-rehearsal-' || u.id::text || '@example.invalid'
    FROM unnest(ARRAY[sharer, server, admin, outside_admin, applicant]) u(id);
    INSERT INTO public.profiles (id,full_name)
    SELECT u.id,'Fictional alert rehearsal member'
    FROM unnest(ARRAY[sharer, server, admin, outside_admin, applicant]) u(id)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.stakes (id,name) VALUES (stake,'Fictional alert stake ' || stake::text);
    INSERT INTO public.wards (id,stake_id,name) VALUES
        (ward,stake,'Fictional first ward'), (other_ward,stake,'Fictional second ward');
    INSERT INTO public.memberships (user_id,ward_id,status,verified_at) VALUES
        (sharer,ward,'verified',now()), (server,ward,'verified',now()),
        (admin,ward,'verified',now()), (outside_admin,other_ward,'verified',now());
    INSERT INTO public.membership_administrators (user_id,authority,ward_id) VALUES
        (admin,'ward_admin',ward), (outside_admin,'ward_admin',other_ward);

    IF has_function_privilege('anon','public.get_temple_share_alerts()','execute')
       OR has_function_privilege('anon','public.mark_temple_share_chat_read(uuid,uuid,uuid[])','execute')
       OR has_table_privilege('authenticated','temple_private.chat_message_reads','select') THEN
        RAISE EXCEPTION 'Alert state has an unexpected direct grant';
    END IF;
    SET LOCAL ROLE authenticated;
    PERFORM set_config('request.jwt.claim.sub',applicant::text,true);
    membership := public.request_membership(ward);
    IF (public.get_temple_share_alerts()->>'membership_requests')::int <> 0 THEN
        RAISE EXCEPTION 'An applicant saw the administrative alert';
    END IF;
    PERFORM set_config('request.jwt.claim.sub',outside_admin::text,true);
    IF (public.get_temple_share_alerts()->>'membership_requests')::int <> 0 THEN
        RAISE EXCEPTION 'An administrator saw another ward''s alert';
    END IF;
    PERFORM set_config('request.jwt.claim.sub',admin::text,true);
    IF (public.get_temple_share_alerts()->>'membership_requests')::int <> 1 THEN
        RAISE EXCEPTION 'The ward administrator did not receive the pending alert';
    END IF;
    PERFORM public.review_membership(membership,'approve');
    IF (public.get_temple_share_alerts()->>'membership_requests')::int <> 0 THEN
        RAISE EXCEPTION 'An approved request remained in the alert count';
    END IF;

    PERFORM set_config('request.jwt.claim.sub',sharer::text,true);
    card := public.publish_ordinance(ward,'Fictional name for alerts','Endowment','ward','familysearch');
    PERFORM set_config('request.jwt.claim.sub',server::text,true);
    PERFORM public.claim_ordinance(card,false);
    thread := (public.get_claim_chat(card)->>'claim_id')::uuid;
    first_message := public.send_claim_chat(card,thread,'Fictional first reply',false);
    second_message := public.send_claim_chat(card,thread,'Fictional second reply',false);
    IF public.get_temple_share_alerts()->'unread_chats' <> '[]'::jsonb THEN
        RAISE EXCEPTION 'A sender saw an alert for their own messages';
    END IF;
    PERFORM set_config('request.jwt.claim.sub',admin::text,true);
    IF public.get_temple_share_alerts()->'unread_chats' <> '[]'::jsonb THEN
        RAISE EXCEPTION 'A nonparticipant administrator saw the private conversation';
    END IF;
    PERFORM public.mark_temple_share_chat_read(card,thread,ARRAY[first_message,second_message]);

    PERFORM set_config('request.jwt.claim.sub',sharer::text,true);
    alerts := public.get_temple_share_alerts();
    IF jsonb_array_length(alerts->'unread_chats') <> 1
        OR alerts#>>'{unread_chats,0,id}' IS DISTINCT FROM card::text
        OR alerts::text LIKE '%Fictional first reply%' THEN
        RAISE EXCEPTION 'The recipient alert was missing or included the message body';
    END IF;
    PERFORM public.mark_temple_share_chat_read(card,gen_random_uuid(),ARRAY[first_message,second_message]);
    PERFORM public.mark_temple_share_chat_read(card,thread,ARRAY[first_message]);
    IF jsonb_array_length(public.get_temple_share_alerts()->'unread_chats') <> 1 THEN
        RAISE EXCEPTION 'An unmarked message was cleared';
    END IF;
    PERFORM public.mark_temple_share_chat_read(card,thread,ARRAY[second_message]);
    PERFORM public.mark_temple_share_chat_read(card,thread,ARRAY[second_message]);
    IF public.get_temple_share_alerts()->'unread_chats' <> '[]'::jsonb THEN
        RAISE EXCEPTION 'Read messages still appeared as unread';
    END IF;

    outgoing_trade := public.create_family_trade_offer(gen_random_uuid(),ward,'Fictional trade offer',
        'Endowment','ward','male');
    PERFORM set_config('request.jwt.claim.sub',server::text,true);
    incoming_trade := public.create_family_trade_offer(gen_random_uuid(),ward,'Fictional reciprocal offer',
        'Endowment','ward','female');
    RESET ROLE;
    INSERT INTO storage.objects (bucket_id,name,metadata)
    SELECT 'temple-cards',id::text || '/card','{"mimetype":"application/pdf","size":200}'
    FROM unnest(ARRAY[outgoing_trade,incoming_trade]) cards(id);
    SET LOCAL ROLE authenticated;
    PERFORM public.open_family_trade_offer(incoming_trade);
    PERFORM set_config('request.jwt.claim.sub',sharer::text,true);
    PERFORM public.open_family_trade_offer(outgoing_trade);
    PERFORM set_config('request.jwt.claim.sub',server::text,true);
    exchange := public.propose_family_trade(incoming_trade,outgoing_trade);
    PERFORM set_config('request.jwt.claim.sub',sharer::text,true);
    IF public.get_temple_share_alerts()->'unread_chats' <> '[]'::jsonb THEN
        RAISE EXCEPTION 'A pending trade exposed a chat alert';
    END IF;
    PERFORM public.respond_family_trade(exchange,'accept');
    first_message := public.send_claim_chat(exchange,exchange,'Fictional trade alert',false);
    PERFORM set_config('request.jwt.claim.sub',server::text,true);
    IF public.get_temple_share_alerts()#>>'{unread_chats,0,id}' IS DISTINCT FROM exchange::text THEN
        RAISE EXCEPTION 'A trade reply did not alert its recipient';
    END IF;
    PERFORM public.mark_temple_share_chat_read(exchange,exchange,ARRAY[first_message]);
    IF public.get_temple_share_alerts()->'unread_chats' <> '[]'::jsonb THEN
        RAISE EXCEPTION 'A read trade reply remained in the alert list';
    END IF;
    RESET ROLE;
END
$test$;
ROLLBACK;
SELECT 'Temple Share in-app alert checks passed.' AS result;
