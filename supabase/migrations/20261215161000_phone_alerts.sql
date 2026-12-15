CREATE TABLE temple_private.phone_alert_subscriptions (
    endpoint text PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    subscription jsonb NOT NULL,
    events text[] NOT NULL
);
CREATE INDEX phone_alert_subscriptions_user ON temple_private.phone_alert_subscriptions (user_id);

CREATE TABLE temple_private.phone_alert_deliveries (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    endpoint text NOT NULL REFERENCES temple_private.phone_alert_subscriptions(endpoint) ON DELETE CASCADE,
    kind text NOT NULL CHECK (kind IN ('share','trade','chat')),
    entity_id uuid,
    thread_id uuid,
    message_id uuid,
    expires_at timestamptz NOT NULL DEFAULT now() + interval '10 minutes',
    next_attempt timestamptz NOT NULL DEFAULT now(),
    attempts integer NOT NULL DEFAULT 0
);
CREATE INDEX phone_alert_deliveries_due ON temple_private.phone_alert_deliveries (next_attempt, id);
ALTER TABLE temple_private.phone_alert_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE temple_private.phone_alert_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON temple_private.phone_alert_subscriptions, temple_private.phone_alert_deliveries
    FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.get_temple_phone_alert_settings(p_endpoint text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
    SELECT jsonb_build_object(
        'public_key', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'temple_phone_alert_public_key'),
        'events', (SELECT events FROM temple_private.phone_alert_subscriptions
            WHERE endpoint = p_endpoint AND user_id = auth.uid())
    ) WHERE auth.uid() IS NOT NULL;
$$;

CREATE FUNCTION public.save_temple_phone_alerts(p_subscription jsonb, p_events text[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    caller uuid := auth.uid();
    address text := p_subscription->>'endpoint';
BEGIN
    IF caller IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = caller)
        OR length(address) > 2048 OR address IS NULL
        OR address !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com)/[!-~]+$'
        OR coalesce(p_subscription #>> '{keys,p256dh}', '') !~ '^[A-Za-z0-9_-]{87}$'
        OR coalesce(p_subscription #>> '{keys,auth}', '') !~ '^[A-Za-z0-9_-]{22}$'
        OR coalesce(cardinality(p_events), 0) NOT BETWEEN 1 AND 3
        OR array_position(p_events, NULL) IS NOT NULL
        OR NOT p_events <@ ARRAY['share','trade','chat']::text[] THEN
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
$$;

CREATE FUNCTION public.remove_temple_phone_alerts(p_endpoint text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
    DELETE FROM temple_private.phone_alert_subscriptions
    WHERE endpoint = p_endpoint AND user_id = auth.uid();
$$;

CREATE FUNCTION temple_private.enqueue_phone_alert(
    recipient uuid, event_kind text, entity uuid, thread uuid DEFAULT NULL, message uuid DEFAULT NULL
)
RETURNS void LANGUAGE sql SET search_path = '' AS $$
    INSERT INTO temple_private.phone_alert_deliveries (endpoint, kind, entity_id, thread_id, message_id)
    SELECT endpoint, event_kind, entity, thread, message FROM temple_private.phone_alert_subscriptions
    WHERE user_id = recipient AND event_kind = ANY(events);
$$;

CREATE FUNCTION temple_private.queue_phone_share()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF NOT NEW.family_trade_only AND OLD.status = 'available' AND OLD.volunteer_id IS NULL
        AND NEW.volunteer_id IS NOT NULL AND NEW.status IN ('awaiting_invitation','ready_to_perform') THEN
        PERFORM temple_private.enqueue_phone_alert(NEW.contributor_id, 'share', NEW.id);
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER queue_temple_phone_share AFTER UPDATE OF volunteer_id ON public.shared_ordinances
FOR EACH ROW EXECUTE FUNCTION temple_private.queue_phone_share();

CREATE FUNCTION temple_private.queue_phone_trade()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    card uuid;
    recipient uuid;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status = 'pending' THEN card := NEW.recipient_card_id; END IF;
    ELSIF NEW.status = 'accepted' AND OLD.status = 'pending' THEN
        card := NEW.proposer_card_id;
    END IF;
    IF card IS NOT NULL THEN
        SELECT contributor_id INTO recipient FROM public.shared_ordinances WHERE id = card;
        PERFORM temple_private.enqueue_phone_alert(recipient, 'trade', NEW.id);
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER queue_temple_phone_trade AFTER INSERT OR UPDATE OF status
ON temple_private.family_trade_exchanges FOR EACH ROW EXECUTE FUNCTION temple_private.queue_phone_trade();

CREATE FUNCTION temple_private.queue_phone_chat()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    card public.shared_ordinances;
    recipient uuid;
    conversation uuid;
BEGIN
    SELECT * INTO card FROM public.shared_ordinances WHERE id = NEW.ordinance_id;
    IF card.family_trade_only THEN
        SELECT CASE WHEN first_card.contributor_id = NEW.sender_id
            THEN second_card.contributor_id ELSE first_card.contributor_id END, trade.id
        INTO recipient, conversation
        FROM temple_private.family_trade_exchanges trade
        JOIN public.shared_ordinances first_card ON first_card.id = trade.proposer_card_id
        JOIN public.shared_ordinances second_card ON second_card.id = trade.recipient_card_id
        WHERE trade.id = NEW.claim_chat_id AND trade.status = 'accepted'
            AND NEW.sender_id IN (first_card.contributor_id, second_card.contributor_id);
    ELSIF card.claim_chat_id = NEW.claim_chat_id
        AND NEW.sender_id IN (card.contributor_id, card.volunteer_id) THEN
        recipient := CASE WHEN card.contributor_id = NEW.sender_id THEN card.volunteer_id ELSE card.contributor_id END;
        conversation := card.id;
    END IF;
    PERFORM temple_private.enqueue_phone_alert(recipient, 'chat', conversation, NEW.claim_chat_id, NEW.id);
    RETURN NEW;
END;
$$;
CREATE TRIGGER queue_temple_phone_chat AFTER INSERT ON temple_private.claim_chat_messages
FOR EACH ROW EXECUTE FUNCTION temple_private.queue_phone_chat();

CREATE FUNCTION public.take_temple_phone_alerts(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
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
$$;

CREATE FUNCTION public.finish_temple_phone_alert(p_id uuid, p_attempt integer, p_outcome text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF p_outcome = 'expired' THEN
        DELETE FROM temple_private.phone_alert_subscriptions s USING temple_private.phone_alert_deliveries d
        WHERE s.endpoint = d.endpoint AND d.id = p_id AND d.attempts = p_attempt;
    ELSIF p_outcome = 'done' THEN
        DELETE FROM temple_private.phone_alert_deliveries WHERE id = p_id AND attempts = p_attempt;
    END IF;
END;
$$;

CREATE FUNCTION temple_private.run_phone_alert_worker()
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
    SELECT net.http_post(
        url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'temple_phone_alert_worker_url'),
        headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization',
            'Bearer ' || (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'temple_phone_alert_worker')),
        body := '{}'::jsonb, timeout_milliseconds := 45000
    )
    WHERE EXISTS (
        SELECT 1 FROM temple_private.phone_alert_deliveries d
        WHERE d.next_attempt <= now() OR d.expires_at <= now()
    );
$$;

REVOKE ALL ON FUNCTION public.get_temple_phone_alert_settings(text), public.save_temple_phone_alerts(jsonb,text[]),
    public.remove_temple_phone_alerts(text), public.take_temple_phone_alerts(text),
    public.finish_temple_phone_alert(uuid,integer,text)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION temple_private.enqueue_phone_alert(uuid,text,uuid,uuid,uuid),
    temple_private.queue_phone_share(), temple_private.queue_phone_trade(), temple_private.queue_phone_chat(),
    temple_private.run_phone_alert_worker() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_temple_phone_alert_settings(text), public.save_temple_phone_alerts(jsonb,text[]),
    public.remove_temple_phone_alerts(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.take_temple_phone_alerts(text), public.finish_temple_phone_alert(uuid,integer,text)
    TO service_role;
