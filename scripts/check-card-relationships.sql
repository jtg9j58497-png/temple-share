BEGIN;

DO $test$
DECLARE
  owner_id uuid := md5('rel-owner')::uuid;
  receiver_id uuid := md5('rel-receiver')::uuid;
  outsider_id uuid := md5('rel-outsider')::uuid;
  ward_id uuid := md5('rel-ward')::uuid;
  stake_id uuid := md5('rel-stake')::uuid;
  batch_key uuid := md5('rel-batch')::uuid;
  trade_key uuid := md5('rel-trade')::uuid;
  payload jsonb;
  ids uuid[];
  trade_card uuid;
  other_card uuid;
  exchange uuid;
BEGIN
  INSERT INTO auth.users (id,email)
  SELECT actor, 'fictional-' || actor || '@example.invalid'
  FROM unnest(ARRAY[owner_id,receiver_id,outsider_id]) AS people(actor);
  INSERT INTO public.stakes (id,name) VALUES (stake_id,'Fictional relationship Stake');
  INSERT INTO public.wards (id,stake_id,name) VALUES (ward_id,stake_id,'Fictional relationship Ward');
  INSERT INTO public.memberships (user_id,ward_id,status,verified_at)
  SELECT actor,ward_id,'verified',now() FROM unnest(ARRAY[owner_id,receiver_id,outsider_id]) AS people(actor);

  IF has_table_privilege('authenticated','temple_private.card_relationships','SELECT')
     OR has_function_privilege('anon','public.list_card_relationships(uuid[])','EXECUTE') THEN
    RAISE EXCEPTION 'Wrong direct access to relationship records';
  END IF;
  payload := jsonb_build_array(
    jsonb_build_object('ward_id',ward_id,'deceased_name','Fictional shared related card','ordinance_type','Endowment','sharing_scope','ward','sharing_method','card','relationship','  Great-grandfather '),
    jsonb_build_object('ward_id',ward_id,'deceased_name','Fictional shared blank card','ordinance_type','Endowment','sharing_scope','ward','sharing_method','card')
  );

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
  ids := public.prepare_related_card_batch(batch_key,payload);
  IF public.prepare_related_card_batch(batch_key,payload) IS DISTINCT FROM ids THEN RAISE EXCEPTION 'Batch retry changed IDs'; END IF;
  IF (SELECT relationship FROM public.list_card_relationships(ids)) IS DISTINCT FROM 'Great-grandfather'
    OR (SELECT card_id FROM public.list_card_relationships(ids)) IS DISTINCT FROM ids[1] THEN
    RAISE EXCEPTION 'Relationship was missing, not trimmed, or attached to the wrong card';
  END IF;
  BEGIN
    PERFORM public.prepare_related_card_batch(batch_key,jsonb_set(payload,'{0,relationship}','"Aunt"'));
    RAISE EXCEPTION 'Expected a conflicting retry to fail';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'This submission is already saved%' THEN RAISE; END IF;
  END;
  trade_card := public.create_related_family_trade_offer(trade_key,ward_id,'Fictional trade card','Endowment','ward','male','Great-uncle');
  IF public.create_related_family_trade_offer(trade_key,ward_id,'Fictional trade card','Endowment','ward','male','Great-uncle') <> trade_card THEN
    RAISE EXCEPTION 'Trade retry changed the card ID';
  END IF;

  PERFORM set_config('request.jwt.claim.sub',receiver_id::text,true);
  other_card := public.create_family_trade_offer(md5('rel-other-trade')::uuid,ward_id,'Fictional other trade card','Endowment','ward','female');
  RESET ROLE;
  INSERT INTO storage.objects (bucket_id,name,metadata)
  SELECT 'temple-cards',card || '/card',jsonb_build_object('mimetype','application/pdf','size',200)
  FROM unnest(ids || ARRAY[trade_card,other_card]) AS cards(card);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
  PERFORM public.publish_card_batch(batch_key);
  PERFORM public.open_family_trade_offer(trade_card);
  PERFORM set_config('request.jwt.claim.sub',receiver_id::text,true);
  PERFORM public.open_family_trade_offer(other_card);
  exchange := public.propose_family_trade(other_card,trade_card);
  IF EXISTS (SELECT FROM public.list_card_relationships(ids || trade_card)) THEN RAISE EXCEPTION 'Note visible before claim or acceptance'; END IF;

  PERFORM public.claim_ordinance(ids[1],false);
  IF (SELECT relationship FROM public.list_card_relationships(ids)) IS DISTINCT FROM 'Great-grandfather' THEN
    RAISE EXCEPTION 'Accepted volunteer cannot see the note';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
  PERFORM public.respond_family_trade(exchange,'accept');
  PERFORM set_config('request.jwt.claim.sub',receiver_id::text,true);
  IF (SELECT relationship FROM public.list_card_relationships(ARRAY[trade_card])) IS DISTINCT FROM 'Great-uncle' THEN
    RAISE EXCEPTION 'Trade partner cannot see the note after acceptance';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',outsider_id::text,true);
  IF EXISTS (SELECT FROM public.list_card_relationships(ids || trade_card)) THEN RAISE EXCEPTION 'Outsider can see notes'; END IF;
  PERFORM set_config('request.jwt.claim.sub',receiver_id::text,true);
  PERFORM public.request_ordinance_return(ids[1]);
  IF EXISTS (SELECT FROM public.list_card_relationships(ids)) THEN RAISE EXCEPTION 'Returning the PDF left the note visible'; END IF;
END
$test$;

ROLLBACK;
