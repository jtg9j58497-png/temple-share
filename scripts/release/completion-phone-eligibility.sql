DO $guard$ BEGIN
 IF md5((SELECT prosrc FROM pg_proc WHERE oid='temple_private.completion_phone_eligible(uuid,uuid)'::regprocedure))<>'658e2ae14296d6c5a0ac763cc8e818bc' OR has_function_privilege('anon','temple_private.completion_phone_eligible(uuid,uuid)','EXECUTE') OR has_function_privilege('authenticated','temple_private.completion_phone_eligible(uuid,uuid)','EXECUTE') OR (SELECT prosecdef FROM pg_proc WHERE oid='temple_private.completion_phone_eligible(uuid,uuid)'::regprocedure) THEN RAISE EXCEPTION 'Original private function or privileges changed'; END IF;
END $guard$;
CREATE OR REPLACE FUNCTION temple_private.completion_phone_eligible(p_card uuid,p_recipient uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO ''
AS $function$
SELECT EXISTS (
SELECT 1 FROM public.shared_ordinances o JOIN auth.users u ON u.id=p_recipient
WHERE o.id=p_card AND o.contributor_id=p_recipient AND o.volunteer_id IS NOT NULL AND o.status='reported_complete' AND o.completed_at IS NOT NULL
AND (NOT o.family_trade_only OR (o.return_held_at IS NULL AND o.volunteer_id<>o.contributor_id AND EXISTS (
 SELECT 1 FROM temple_private.family_trade_exchanges e
 JOIN public.shared_ordinances partner ON partner.id=CASE WHEN e.proposer_card_id=o.id THEN e.recipient_card_id ELSE e.proposer_card_id END
 WHERE e.status='accepted' AND o.id IN (e.proposer_card_id,e.recipient_card_id)
 AND partner.contributor_id=o.volunteer_id AND partner.volunteer_id=o.contributor_id
 AND partner.family_trade_only))) AND NOT o.contributor_suspended
AND u.email_confirmed_at IS NOT NULL AND (u.banned_until IS NULL OR u.banned_until<=now())
AND temple_private.contributor_is_verified(o.contributor_id,o.ward_id));
$function$;
DO $guard$ BEGIN
 IF has_function_privilege('anon','temple_private.completion_phone_eligible(uuid,uuid)','EXECUTE') OR has_function_privilege('authenticated','temple_private.completion_phone_eligible(uuid,uuid)','EXECUTE') OR (SELECT prosecdef FROM pg_proc WHERE oid='temple_private.completion_phone_eligible(uuid,uuid)'::regprocedure) THEN RAISE EXCEPTION 'Private function or privileges changed'; END IF;
END $guard$;
