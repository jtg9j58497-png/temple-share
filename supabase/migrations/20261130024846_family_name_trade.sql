ALTER TABLE public.shared_ordinances ADD COLUMN family_trade_only boolean NOT NULL DEFAULT false;

CREATE TABLE temple_private.family_trade_offers (
    card_id uuid PRIMARY KEY REFERENCES public.shared_ordinances(id),
    contributor_id uuid NOT NULL REFERENCES public.profiles(id),
    submission_key uuid NOT NULL,
    card_gender text NOT NULL CHECK (card_gender IN ('male','female')),
    opened_at timestamptz,
    UNIQUE (contributor_id, submission_key)
);
CREATE TABLE temple_private.family_trade_exchanges (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    proposer_card_id uuid NOT NULL REFERENCES temple_private.family_trade_offers(card_id),
    recipient_card_id uuid NOT NULL REFERENCES temple_private.family_trade_offers(card_id),
    status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','accepted','declined','canceled','closed')),
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (proposer_card_id <> recipient_card_id)
);
CREATE INDEX family_trade_proposer ON temple_private.family_trade_exchanges (proposer_card_id, status);
CREATE INDEX family_trade_recipient ON temple_private.family_trade_exchanges (recipient_card_id, status);
ALTER TABLE temple_private.family_trade_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE temple_private.family_trade_exchanges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON temple_private.family_trade_offers, temple_private.family_trade_exchanges
    FROM PUBLIC, anon, authenticated;

CREATE FUNCTION temple_private.family_trade_card_has_pdf(card_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT EXISTS (
        SELECT 1 FROM storage.objects s
        WHERE s.bucket_id = 'temple-cards' AND s.name = card_id::text || '/card'
          AND s.metadata->>'mimetype' = 'application/pdf'
          AND (s.metadata->>'size')::bigint BETWEEN 1 AND 5242880
    );
$$;

CREATE FUNCTION temple_private.family_trade_is_open(card_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT EXISTS (
        SELECT 1 FROM temple_private.family_trade_offers f
        JOIN public.shared_ordinances o ON o.id = f.card_id
        WHERE f.card_id = family_trade_is_open.card_id AND f.opened_at IS NOT NULL
          AND o.status = 'draft' AND o.volunteer_id IS NULL AND NOT o.contributor_suspended
          AND temple_private.contributor_is_verified(o.contributor_id, o.ward_id)
    );
$$;

CREATE FUNCTION temple_private.family_trade_is_pending(card_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT EXISTS (
        SELECT 1 FROM temple_private.family_trade_exchanges e
        WHERE e.status = 'pending' AND card_id IN (e.proposer_card_id, e.recipient_card_id)
    );
$$;

CREATE FUNCTION temple_private.family_trade_compatible(first_card uuid, second_card uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.shared_ordinances a
        JOIN temple_private.family_trade_offers fa ON fa.card_id = a.id
        CROSS JOIN public.shared_ordinances b
        JOIN temple_private.family_trade_offers fb ON fb.card_id = b.id
        WHERE a.id = first_card AND b.id = second_card
          AND a.contributor_id <> b.contributor_id AND fa.card_gender <> fb.card_gender
          AND temple_private.family_trade_is_open(a.id) AND temple_private.family_trade_is_open(b.id)
          AND EXISTS (
              SELECT 1 FROM public.memberships m
              JOIN public.wards mw ON mw.id = m.ward_id
              JOIN public.wards bw ON bw.id = b.ward_id
              WHERE m.user_id = a.contributor_id AND m.status = 'verified'
                AND (m.ward_id = b.ward_id OR (b.sharing_scope = 'stake' AND mw.stake_id = bw.stake_id))
          )
          AND EXISTS (
              SELECT 1 FROM public.memberships m
              JOIN public.wards mw ON mw.id = m.ward_id
              JOIN public.wards aw ON aw.id = a.ward_id
              WHERE m.user_id = b.contributor_id AND m.status = 'verified'
                AND (m.ward_id = a.ward_id OR (a.sharing_scope = 'stake' AND mw.stake_id = aw.stake_id))
          )
    );
$$;

CREATE FUNCTION temple_private.keep_family_trade_private()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF NOT OLD.family_trade_only THEN RETURN NEW; END IF;
    IF NEW.status = 'available' THEN
        IF OLD.volunteer_id IS NULL OR NEW.volunteer_id IS NOT NULL THEN
            RAISE EXCEPTION 'Post this card through Family Name Trade';
        END IF;
        -- Existing return and administrator repost workflows release cards back to their original channel.
        NEW.status := 'draft';
        UPDATE temple_private.family_trade_exchanges e SET status = 'closed'
        WHERE e.status = 'accepted' AND OLD.id IN (e.proposer_card_id, e.recipient_card_id);
    ELSIF NEW.status = 'withdrawn' AND OLD.status <> 'withdrawn' THEN
        UPDATE temple_private.family_trade_exchanges e SET status = 'canceled'
        WHERE e.status = 'pending' AND OLD.id IN (e.proposer_card_id, e.recipient_card_id);
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER family_trade_keep_private
BEFORE UPDATE ON public.shared_ordinances
FOR EACH ROW EXECUTE FUNCTION temple_private.keep_family_trade_private();

CREATE FUNCTION public.create_family_trade_offer(
    p_submission_key uuid, p_ward_id uuid, p_deceased_name text, p_ordinance_type text,
    p_sharing_scope text, p_card_gender text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    viewer uuid := auth.uid();
    card uuid;
BEGIN
    IF viewer IS NULL OR p_submission_key IS NULL OR p_card_gender IS NULL
        OR p_card_gender NOT IN ('male','female') THEN
        RAISE EXCEPTION 'Choose the gender of the card you are offering';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('trade:' || viewer::text || ':' || p_submission_key::text, 0));
    SELECT f.card_id INTO card FROM temple_private.family_trade_offers f
    WHERE f.contributor_id = viewer AND f.submission_key = p_submission_key;
    IF FOUND THEN
        IF NOT EXISTS (
            SELECT 1 FROM temple_private.family_trade_offers f
            JOIN public.shared_ordinances o ON o.id = f.card_id
            WHERE o.id = card AND o.ward_id = p_ward_id AND o.deceased_name = btrim(p_deceased_name)
              AND o.ordinance_type = btrim(p_ordinance_type) AND o.sharing_scope = p_sharing_scope
              AND f.card_gender = p_card_gender
        ) THEN RAISE EXCEPTION 'This draft is already saved with different details'; END IF;
        RETURN card;
    END IF;

    card := public.create_card_draft(p_ward_id, p_deceased_name, p_ordinance_type, p_sharing_scope);
    UPDATE public.shared_ordinances SET family_trade_only = true WHERE id = card;
    INSERT INTO temple_private.family_trade_offers (card_id, contributor_id, submission_key, card_gender)
    VALUES (card, viewer, p_submission_key, p_card_gender);
    RETURN card;
END;
$$;

CREATE FUNCTION public.open_family_trade_offer(p_card_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    card public.shared_ordinances;
BEGIN
    SELECT * INTO card FROM public.shared_ordinances
    WHERE id = p_card_id AND family_trade_only AND contributor_id = auth.uid()
    FOR UPDATE;
    IF NOT FOUND OR card.status <> 'draft' OR card.volunteer_id IS NOT NULL
        OR NOT temple_private.contributor_is_verified(card.contributor_id, card.ward_id) THEN
        RAISE EXCEPTION 'This trade offer is unavailable';
    END IF;
    IF NOT temple_private.family_trade_card_has_pdf(card.id) THEN
        RAISE EXCEPTION 'Upload a valid PDF card before posting this offer';
    END IF;
    IF card.contributor_suspended THEN
        UPDATE public.shared_ordinances SET contributor_suspended = false WHERE id = card.id;
    END IF;
    UPDATE temple_private.family_trade_offers
    SET opened_at = coalesce(opened_at, now()) WHERE card_id = card.id;
    RETURN card.id;
END;
$$;

CREATE FUNCTION public.propose_family_trade(p_my_card_id uuid, p_other_card_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    exchange_id uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM temple_private.family_trade_offers f
        WHERE f.card_id = p_my_card_id AND f.contributor_id = auth.uid()
    ) OR NOT temple_private.family_trade_compatible(p_my_card_id, p_other_card_id) THEN
        RAISE EXCEPTION 'Choose two compatible, available trade offers';
    END IF;
    PERFORM 1 FROM public.shared_ordinances WHERE id IN (p_my_card_id, p_other_card_id) ORDER BY id FOR UPDATE;
    SELECT e.id INTO exchange_id FROM temple_private.family_trade_exchanges e
    WHERE e.proposer_card_id = p_my_card_id AND e.recipient_card_id = p_other_card_id AND e.status = 'pending';
    IF FOUND THEN RETURN exchange_id; END IF;
    IF NOT temple_private.family_trade_compatible(p_my_card_id, p_other_card_id)
        OR temple_private.family_trade_is_pending(p_my_card_id)
        OR temple_private.family_trade_is_pending(p_other_card_id) THEN
        RAISE EXCEPTION 'One of these offers is no longer available';
    END IF;
    INSERT INTO temple_private.family_trade_exchanges (proposer_card_id, recipient_card_id)
    VALUES (p_my_card_id, p_other_card_id) RETURNING id INTO exchange_id;
    RETURN exchange_id;
END;
$$;

CREATE FUNCTION public.respond_family_trade(p_exchange_id uuid, p_decision text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    exchange temple_private.family_trade_exchanges;
    proposer public.shared_ordinances;
    recipient public.shared_ordinances;
    next_status text;
    viewer uuid := auth.uid();
BEGIN
    SELECT e.* INTO exchange FROM temple_private.family_trade_exchanges e
    JOIN temple_private.family_trade_offers a ON a.card_id = e.proposer_card_id
    JOIN temple_private.family_trade_offers b ON b.card_id = e.recipient_card_id
    WHERE e.id = p_exchange_id AND viewer IN (a.contributor_id, b.contributor_id);
    IF NOT FOUND OR p_decision IS NULL OR p_decision NOT IN ('accept','decline','cancel') THEN
        RAISE EXCEPTION 'This trade request is unavailable';
    END IF;

    IF p_decision = 'accept' THEN
        -- Match the existing revocation order: secure verified memberships before taking the card locks.
        PERFORM 1 FROM public.memberships m
        WHERE m.status = 'verified' AND m.user_id IN (
            SELECT o.contributor_id FROM public.shared_ordinances o
            WHERE o.id IN (exchange.proposer_card_id, exchange.recipient_card_id)
        ) ORDER BY m.id FOR SHARE;
    END IF;
    PERFORM 1 FROM public.shared_ordinances WHERE id IN (exchange.proposer_card_id, exchange.recipient_card_id)
        ORDER BY id FOR UPDATE;
    SELECT * INTO exchange FROM temple_private.family_trade_exchanges WHERE id = p_exchange_id FOR UPDATE;
    SELECT * INTO proposer FROM public.shared_ordinances WHERE id = exchange.proposer_card_id;
    SELECT * INTO recipient FROM public.shared_ordinances WHERE id = exchange.recipient_card_id;
    IF (p_decision = 'cancel' AND viewer <> proposer.contributor_id)
        OR (p_decision IN ('accept','decline') AND viewer <> recipient.contributor_id) THEN
        RAISE EXCEPTION 'This trade action is unavailable';
    END IF;
    next_status := CASE p_decision WHEN 'accept' THEN 'accepted' WHEN 'decline' THEN 'declined' ELSE 'canceled' END;
    IF exchange.status = next_status THEN
        RETURN exchange.id;
    END IF;
    IF exchange.status <> 'pending' THEN RAISE EXCEPTION 'This trade request is no longer pending'; END IF;

    IF p_decision = 'accept' THEN
        IF NOT temple_private.family_trade_compatible(proposer.id, recipient.id)
            OR NOT temple_private.family_trade_card_has_pdf(proposer.id)
            OR NOT temple_private.family_trade_card_has_pdf(recipient.id) THEN
            RAISE EXCEPTION 'Both cards and verified memberships are required to accept this trade';
        END IF;
        UPDATE public.shared_ordinances
        SET volunteer_id = CASE WHEN id = proposer.id THEN recipient.contributor_id ELSE proposer.contributor_id END,
            contact_consent = false, status = 'ready_to_perform',
            claimed_at = now(), published_at = coalesce(published_at, now()), updated_at = now()
        WHERE id IN (proposer.id, recipient.id);
    END IF;
    UPDATE temple_private.family_trade_exchanges
    SET status = next_status
    WHERE id = exchange.id;
    RETURN exchange.id;
END;
$$;

CREATE FUNCTION public.list_family_name_trades()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
    SELECT jsonb_build_object(
        'wards', coalesce((
            SELECT jsonb_agg(jsonb_build_object('id', w.id, 'name', w.name || ' — ' || s.name) ORDER BY s.name, w.name)
            FROM public.memberships m
            JOIN public.wards w ON w.id = m.ward_id
            JOIN public.stakes s ON s.id = w.stake_id
            WHERE m.user_id = auth.uid() AND m.status = 'verified'
        ), '[]'::jsonb),
        'my_offers', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', o.id, 'name', o.deceased_name, 'ordinance', o.ordinance_type, 'gender', f.card_gender,
                'status', CASE WHEN temple_private.family_trade_is_pending(o.id) THEN 'pending'
                    WHEN temple_private.family_trade_is_open(o.id) THEN 'open' ELSE o.status END,
                'has_pdf', temple_private.family_trade_card_has_pdf(o.id)
            ) ORDER BY o.created_at DESC)
            FROM temple_private.family_trade_offers f
            JOIN public.shared_ordinances o ON o.id = f.card_id
            WHERE f.contributor_id = auth.uid() AND o.status = 'draft'
        ), '[]'::jsonb),
        'available', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', o.id, 'ordinance', o.ordinance_type, 'gender', f.card_gender, 'scope', o.sharing_scope,
                'compatible', ARRAY(
                    SELECT mine.card_id FROM temple_private.family_trade_offers mine
                    WHERE mine.contributor_id = auth.uid()
                      AND NOT temple_private.family_trade_is_pending(mine.card_id)
                      AND temple_private.family_trade_compatible(mine.card_id, o.id)
                )
            ) ORDER BY f.opened_at, o.id)
            FROM temple_private.family_trade_offers f
            JOIN public.shared_ordinances o ON o.id = f.card_id
            WHERE f.contributor_id <> auth.uid() AND temple_private.family_trade_is_open(o.id)
              AND NOT temple_private.family_trade_is_pending(o.id)
              AND public.can_access_sharing_scope(o.ward_id, o.sharing_scope)
        ), '[]'::jsonb),
        'exchanges', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', e.id, 'status', e.status, 'sent_by_me', a.contributor_id = auth.uid(),
                'my_name', CASE WHEN a.contributor_id = auth.uid() THEN a.deceased_name ELSE b.deceased_name END,
                'my_ordinance', CASE WHEN a.contributor_id = auth.uid() THEN a.ordinance_type ELSE b.ordinance_type END,
                'other_ordinance', CASE WHEN a.contributor_id = auth.uid() THEN b.ordinance_type ELSE a.ordinance_type END,
                'can_accept', e.status = 'pending' AND b.contributor_id = auth.uid()
                    AND temple_private.family_trade_compatible(a.id, b.id),
                'both_complete', a.status = 'reported_complete' AND b.status = 'reported_complete'
            ) ORDER BY e.created_at DESC)
            FROM temple_private.family_trade_exchanges e
            JOIN public.shared_ordinances a ON a.id = e.proposer_card_id
            JOIN public.shared_ordinances b ON b.id = e.recipient_card_id
            WHERE auth.uid() IN (a.contributor_id, b.contributor_id)
              AND e.status IN ('pending','accepted','closed')
        ), '[]'::jsonb)
    );
$$;

CREATE FUNCTION temple_private.family_trade_chat_context(exchange_id uuid)
RETURNS TABLE (card_id uuid, partner_id uuid, writable boolean, complete boolean)
LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT a.id,
        CASE WHEN a.contributor_id = auth.uid() THEN b.contributor_id ELSE a.contributor_id END,
        temple_private.claim_chat_can_write(a) AND temple_private.claim_chat_can_write(b),
        a.status = 'reported_complete' AND b.status = 'reported_complete'
    FROM temple_private.family_trade_exchanges e
    JOIN public.shared_ordinances a ON a.id = e.proposer_card_id
    JOIN public.shared_ordinances b ON b.id = e.recipient_card_id
    WHERE e.id = exchange_id AND e.status = 'accepted'
      AND auth.uid() IN (a.contributor_id, b.contributor_id)
      AND a.volunteer_id = b.contributor_id AND b.volunteer_id = a.contributor_id;
$$;

CREATE FUNCTION temple_private.guard_trade_gratitude()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.shared_ordinances o WHERE o.id = NEW.ordinance_id AND o.family_trade_only
    ) AND NOT EXISTS (
        SELECT 1 FROM temple_private.family_trade_exchanges e
        CROSS JOIN LATERAL temple_private.family_trade_chat_context(e.id) c
        WHERE e.proposer_card_id = NEW.ordinance_id AND c.writable AND c.complete
    ) THEN
        RAISE EXCEPTION 'Circle of Gratitude opens after both trade cards are reported complete';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER guard_trade_gratitude BEFORE INSERT ON public.gratitude_messages
FOR EACH ROW EXECUTE FUNCTION temple_private.guard_trade_gratitude();

REVOKE ALL ON FUNCTION temple_private.family_trade_card_has_pdf(uuid), temple_private.family_trade_is_open(uuid),
    temple_private.family_trade_is_pending(uuid), temple_private.family_trade_compatible(uuid, uuid),
    temple_private.keep_family_trade_private(), temple_private.family_trade_chat_context(uuid),
    temple_private.guard_trade_gratitude() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.create_family_trade_offer(uuid, uuid, text, text, text, text),
    public.open_family_trade_offer(uuid), public.propose_family_trade(uuid, uuid),
    public.respond_family_trade(uuid, text), public.list_family_name_trades() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_family_trade_offer(uuid, uuid, text, text, text, text),
    public.open_family_trade_offer(uuid), public.propose_family_trade(uuid, uuid),
    public.respond_family_trade(uuid, text), public.list_family_name_trades() TO authenticated;

CREATE OR REPLACE FUNCTION public.get_claim_chat(p_ordinance_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    viewer uuid := auth.uid();
    o public.shared_ordinances;
    trade record;
    thread uuid;
    gratitude_card uuid;
    complete boolean;
    partner uuid;
    partner_name text;
    writable boolean;
    history jsonb;
BEGIN
    SELECT * INTO trade FROM temple_private.family_trade_chat_context(p_ordinance_id);
    IF FOUND THEN
        writable := trade.writable;
        complete := trade.complete;
        partner := trade.partner_id;
        thread := p_ordinance_id;
        gratitude_card := trade.card_id;
        partner_name := 'Trade partner';
    ELSE
        SELECT * INTO o FROM public.shared_ordinances
        WHERE id = p_ordinance_id AND NOT family_trade_only AND claim_chat_id IS NOT NULL
            AND viewer IN (contributor_id, volunteer_id);
        IF NOT FOUND THEN RETURN NULL; END IF;
        writable := temple_private.claim_chat_can_write(o);
        complete := o.status = 'reported_complete';
        partner := CASE WHEN viewer = o.contributor_id THEN o.volunteer_id ELSE o.contributor_id END;
        thread := o.claim_chat_id;
        gratitude_card := o.id;
        partner_name := CASE WHEN viewer = o.contributor_id THEN 'Server' ELSE 'Sharer' END;
    END IF;
    IF NOT writable AND NOT complete THEN RETURN NULL; END IF;

    partner_name := coalesce((SELECT NULLIF(btrim(full_name), '') FROM public.profiles WHERE id = partner), partner_name);

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', m.id, 'mine', m.sender_id = viewer, 'message', m.message,
        'created_at', m.created_at, 'is_gratitude', m.is_gratitude
    ) ORDER BY m.created_at, m.id), '[]'::jsonb) INTO history
    FROM (
        SELECT c.id, c.sender_id, c.message, c.created_at,
            false AS is_gratitude
        FROM temple_private.claim_chat_messages c
        WHERE writable AND c.claim_chat_id = thread
        UNION ALL
        SELECT g.id, g.sender_id, g.message, g.created_at, true
        FROM public.gratitude_messages g
        WHERE complete AND g.ordinance_id = gratitude_card
            AND g.sender_id IN (viewer, partner)
    ) m;

    RETURN jsonb_build_object(
        'claim_id', thread, 'can_write', writable,
        'can_thank', writable AND complete,
        'partner_name', partner_name,
        'messages', history
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.send_claim_chat(
    p_ordinance_id uuid, p_claim_id uuid, p_message text, p_is_gratitude boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    sender uuid := auth.uid();
    o public.shared_ordinances;
    trade record;
    sent_id uuid;
BEGIN
    IF p_message IS NULL OR char_length(btrim(p_message)) NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Message must contain 1 to 1000 characters';
    END IF;

    SELECT * INTO trade FROM temple_private.family_trade_chat_context(p_ordinance_id);
    IF FOUND THEN
        PERFORM 1 FROM public.shared_ordinances locked_card
        JOIN temple_private.family_trade_exchanges e ON locked_card.id IN (e.proposer_card_id, e.recipient_card_id)
        WHERE e.id = p_ordinance_id ORDER BY locked_card.id FOR UPDATE OF locked_card;
        SELECT * INTO trade FROM temple_private.family_trade_chat_context(p_ordinance_id);
        IF NOT FOUND OR NOT trade.writable OR p_claim_id IS DISTINCT FROM p_ordinance_id THEN
            RAISE EXCEPTION 'This conversation is unavailable';
        END IF;
        IF p_is_gratitude THEN
            IF NOT trade.complete THEN
                RAISE EXCEPTION 'Circle of Gratitude opens after both trade cards are reported complete';
            END IF;
            RETURN public.send_gratitude(trade.card_id, p_message);
        END IF;
        INSERT INTO temple_private.claim_chat_messages (claim_chat_id, ordinance_id, sender_id, message)
        VALUES (p_ordinance_id, trade.card_id, sender, btrim(p_message)) RETURNING id INTO sent_id;
        RETURN sent_id;
    END IF;

    SELECT * INTO o FROM public.shared_ordinances
    WHERE id = p_ordinance_id AND NOT family_trade_only AND claim_chat_id = p_claim_id
        AND sender IN (contributor_id, volunteer_id)
    FOR UPDATE;
    IF NOT FOUND OR NOT temple_private.claim_chat_can_write(o) THEN
        RAISE EXCEPTION 'This conversation is unavailable';
    END IF;

    IF p_is_gratitude THEN
        RETURN public.send_gratitude(o.id, p_message);
    ELSE
        INSERT INTO temple_private.claim_chat_messages (claim_chat_id, ordinance_id, sender_id, message)
        VALUES (o.claim_chat_id, o.id, sender, btrim(p_message)) RETURNING id INTO sent_id;
    END IF;
    RETURN sent_id;
END;
$$;
