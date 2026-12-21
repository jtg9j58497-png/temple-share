alter table temple_private.phone_alert_deliveries drop constraint phone_alert_deliveries_kind_check;
alter table temple_private.phone_alert_deliveries add constraint phone_alert_deliveries_kind_check check (kind in ('share','trade','chat','private_offer'));
create function temple_private.private_offer_phone_eligible(p_card uuid,p_recipient uuid)
returns boolean language sql stable security invoker set search_path = '' as $$
 select exists (
   select 1 from public.shared_ordinances o join auth.users u on u.id=p_recipient
   where o.id=p_card and o.direct_recipient_id=p_recipient and o.contributor_id<>p_recipient
   and o.status='available' and o.published_at is not null and o.volunteer_id is null
   and not o.contributor_suspended and not o.family_trade_only
   and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())
   and temple_private.contributor_is_verified(o.contributor_id,o.ward_id)
   and temple_private.is_verified_stake_peer(p_recipient,o.ward_id)
 );
$$;
create function temple_private.queue_phone_private_offer()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
 if NEW.direct_recipient_id is null or NEW.status <> 'available' or NEW.published_at is null then return NEW; end if;
 if TG_OP='UPDATE' then
   if OLD.published_at is not null then return NEW; end if;
 end if;
 if temple_private.private_offer_phone_eligible(NEW.id,NEW.direct_recipient_id) then
   perform temple_private.enqueue_phone_alert(NEW.direct_recipient_id,'private_offer',NEW.id);
 end if;
 return NEW;
end;
$$;
revoke all on function temple_private.private_offer_phone_eligible(uuid,uuid),temple_private.queue_phone_private_offer() from public,anon,authenticated;
create trigger queue_temple_phone_private_offer after insert or update of status,published_at on public.shared_ordinances
for each row execute function temple_private.queue_phone_private_offer();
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
        OR coalesce(cardinality(p_events), 0) NOT BETWEEN 1 AND 4
        OR array_position(p_events, NULL) IS NOT NULL
        OR NOT p_events <@ ARRAY['share','trade','chat','private_offer']::text[] THEN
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
$function$
;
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
$function$
;
