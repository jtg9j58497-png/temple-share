-- Notify only the currently assigned, eligible volunteer after FamilySearch sharing is confirmed.
ALTER TABLE temple_private.phone_alert_deliveries DROP CONSTRAINT phone_alert_deliveries_kind_check;
ALTER TABLE temple_private.phone_alert_deliveries ADD CONSTRAINT phone_alert_deliveries_kind_check CHECK (kind IN ('share','trade','chat','private_offer','completion','name_shared'));

CREATE FUNCTION temple_private.name_shared_phone_eligible(p_card uuid,p_recipient uuid,p_claim uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT EXISTS (
   SELECT 1 FROM public.shared_ordinances o JOIN auth.users u ON u.id=p_recipient
   WHERE o.id=p_card AND o.volunteer_id=p_recipient AND o.claim_chat_id=p_claim
     AND o.contributor_id<>p_recipient AND o.status='invitation_sent' AND o.sharing_method='familysearch'
     AND NOT o.family_trade_only AND NOT o.contributor_suspended AND o.return_held_at IS NULL
     AND (o.direct_recipient_id IS NULL OR o.direct_recipient_id=p_recipient)
     AND u.email_confirmed_at IS NOT NULL AND (u.banned_until IS NULL OR u.banned_until<=now())
     AND temple_private.contributor_is_verified(o.contributor_id,o.ward_id)
     AND EXISTS (
       SELECT 1 FROM public.memberships m
       JOIN public.wards vw ON vw.id=m.ward_id JOIN public.wards ow ON ow.id=o.ward_id
       WHERE m.user_id=p_recipient AND m.status='verified'
         AND (m.ward_id=o.ward_id OR (o.sharing_scope='stake' AND vw.stake_id=ow.stake_id))
     )
 );
$$;
CREATE FUNCTION temple_private.queue_phone_name_shared()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF OLD.status='awaiting_invitation' AND NEW.status='invitation_sent'
     AND OLD.volunteer_id=NEW.volunteer_id AND OLD.claim_chat_id=NEW.claim_chat_id
     AND temple_private.name_shared_phone_eligible(NEW.id,NEW.volunteer_id,NEW.claim_chat_id) THEN
    PERFORM temple_private.enqueue_phone_alert(NEW.volunteer_id,'name_shared',NEW.id,NEW.claim_chat_id);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION temple_private.name_shared_phone_eligible(uuid,uuid,uuid),temple_private.queue_phone_name_shared() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER queue_temple_phone_name_shared AFTER UPDATE OF status ON public.shared_ordinances
FOR EACH ROW EXECUTE FUNCTION temple_private.queue_phone_name_shared();
CREATE OR REPLACE FUNCTION public.save_temple_phone_alerts(p_subscription jsonb, p_events text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    caller uuid := auth.uid();
    address text := p_subscription->>'endpoint';
BEGIN
    IF caller IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = caller)
        OR length(address) > 2048 OR address IS NULL
        OR address !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com)/[!-~]+$'
        OR coalesce(p_subscription #>> '{keys,p256dh}', '') !~ '^[A-Za-z0-9_-]{87}$'
        OR coalesce(p_subscription #>> '{keys,auth}', '') !~ '^[A-Za-z0-9_-]{22}$'
        OR coalesce(cardinality(p_events), 0) NOT BETWEEN 1 AND 6
        OR array_position(p_events, NULL) IS NOT NULL
        OR NOT p_events <@ ARRAY['share','trade','chat','private_offer','completion','name_shared']::text[] THEN
        RAISE EXCEPTION 'Invalid phone alert subscription' USING ERRCODE = '22023';
    END IF;

    INSERT INTO temple_private.phone_alert_subscriptions AS saved (endpoint, user_id, subscription, events)
    VALUES (address, caller, jsonb_build_object('endpoint', address, 'keys',
        jsonb_build_object('p256dh', p_subscription #>> '{keys,p256dh}', 'auth', p_subscription #>> '{keys,auth}')), p_events)
    ON CONFLICT (endpoint) DO UPDATE
        SET subscription = EXCLUDED.subscription, events = EXCLUDED.events
        WHERE saved.user_id = caller;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'This device has a subscription for another account' USING ERRCODE = '42501';
    END IF;
END;
$function$;
CREATE OR REPLACE FUNCTION public.take_temple_phone_alerts(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    expected text;
    batch jsonb;
BEGIN
    SELECT decrypted_secret INTO expected FROM vault.decrypted_secrets WHERE name = 'temple_phone_alert_worker';
    IF expected IS NULL OR p_token IS NULL
        OR sha256(convert_to(expected, 'UTF8')) IS DISTINCT FROM sha256(convert_to(p_token, 'UTF8')) THEN
        RAISE EXCEPTION 'Unauthorized' USING ERRCODE = '42501';
    END IF;

    DELETE FROM temple_private.phone_alert_deliveries d WHERE d.expires_at <= now();
    WITH due AS (
        SELECT d.id, s.subscription
        FROM temple_private.phone_alert_deliveries d
        JOIN temple_private.phone_alert_subscriptions s ON s.endpoint = d.endpoint
        JOIN auth.users u ON u.id = s.user_id
        WHERE d.next_attempt <= now() AND d.attempts < 3
            AND d.kind = ANY(s.events) AND (u.banned_until IS NULL OR u.banned_until <= now())
            AND (d.kind <> 'share' OR EXISTS (
                SELECT 1 FROM public.shared_ordinances o
                WHERE o.id = d.entity_id AND o.volunteer_id IS NOT NULL AND NOT o.contributor_suspended
            ))
            AND (d.kind <> 'private_offer' OR temple_private.private_offer_phone_eligible(d.entity_id,s.user_id))
            AND (d.kind <> 'completion' OR temple_private.completion_phone_eligible(d.entity_id,s.user_id))
            AND (d.kind <> 'name_shared' OR temple_private.name_shared_phone_eligible(d.entity_id,s.user_id,d.thread_id))
            AND (d.kind <> 'trade' OR EXISTS (
                SELECT 1 FROM temple_private.family_trade_exchanges t
                WHERE t.id = d.entity_id AND t.status IN ('pending','accepted')
            ))
            AND (d.kind <> 'chat' OR NOT EXISTS (
                SELECT 1 FROM temple_private.chat_message_reads r
                WHERE r.viewer_id = s.user_id AND r.claim_id = d.thread_id AND r.message_id = d.message_id
            ))
        ORDER BY d.next_attempt, d.id LIMIT 20 FOR UPDATE OF d SKIP LOCKED
    ), leased AS (
        UPDATE temple_private.phone_alert_deliveries d
        SET next_attempt = now() + interval '2 minutes', attempts = attempts + 1
        FROM due WHERE d.id = due.id
        RETURNING d.id, d.kind, d.entity_id, d.attempts, due.subscription
    )
    SELECT coalesce(jsonb_agg(to_jsonb(leased)), '[]'::jsonb) INTO batch FROM leased;
    IF batch = '[]'::jsonb THEN RETURN jsonb_build_object('deliveries', batch); END IF;
    RETURN jsonb_build_object('deliveries', batch,
        'public_key', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'temple_phone_alert_public_key'),
        'private_key', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'temple_phone_alert_private_key'));
END;
$function$;
