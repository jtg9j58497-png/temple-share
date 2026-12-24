CREATE OR REPLACE FUNCTION public.create_familysearch_trade_offer(p_submission_key uuid, p_ward_id uuid, p_deceased_name text, p_ordinance_type text, p_sharing_scope text, p_card_gender text, p_relationship text DEFAULT NULL)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
              AND f.card_gender = p_card_gender AND o.sharing_method='familysearch'
              AND (SELECT r.relationship FROM temple_private.card_relationships r WHERE r.card_id=card)
                IS NOT DISTINCT FROM nullif(btrim(p_relationship),'')
        ) THEN RAISE EXCEPTION 'This draft is already saved with different details'; END IF;
        RETURN card;
    END IF;

    card := public.create_card_draft(p_ward_id, p_deceased_name, p_ordinance_type, p_sharing_scope);
    IF nullif(btrim(p_relationship),'') IS NOT NULL THEN
        PERFORM temple_private.record_card_relationship(card,p_relationship);
    END IF;
    UPDATE public.shared_ordinances SET family_trade_only = true, sharing_method='familysearch' WHERE id = card;
    INSERT INTO temple_private.family_trade_offers (card_id, contributor_id, submission_key, card_gender)
    VALUES (card, viewer, p_submission_key, p_card_gender);
    RETURN card;
END;
$function$
;
REVOKE ALL ON FUNCTION public.create_familysearch_trade_offer(uuid,uuid,text,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_familysearch_trade_offer(uuid,uuid,text,text,text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_family_trade_offer(p_submission_key uuid, p_ward_id uuid, p_deceased_name text, p_ordinance_type text, p_sharing_scope text, p_card_gender text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
              AND f.card_gender = p_card_gender AND o.sharing_method='card'
        ) THEN RAISE EXCEPTION 'This draft is already saved with different details'; END IF;
        RETURN card;
    END IF;

    card := public.create_card_draft(p_ward_id, p_deceased_name, p_ordinance_type, p_sharing_scope);
    UPDATE public.shared_ordinances SET family_trade_only = true WHERE id = card;
    INSERT INTO temple_private.family_trade_offers (card_id, contributor_id, submission_key, card_gender)
    VALUES (card, viewer, p_submission_key, p_card_gender);
    RETURN card;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.open_family_trade_offer(p_card_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    IF card.sharing_method='card' AND NOT temple_private.family_trade_card_has_pdf(card.id) THEN
        RAISE EXCEPTION 'Upload a valid PDF card before posting this offer';
    END IF;
    IF card.contributor_suspended THEN
        UPDATE public.shared_ordinances SET contributor_suspended = false WHERE id = card.id;
    END IF;
    UPDATE temple_private.family_trade_offers
    SET opened_at = coalesce(opened_at, now()) WHERE card_id = card.id;
    RETURN card.id;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.request_name_exchange(p_my_card_id uuid, p_other_card_id uuid, p_email_consent boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    IF p_email_consent IS NOT TRUE AND EXISTS (
      SELECT FROM public.shared_ordinances WHERE id=p_other_card_id AND sharing_method='familysearch'
    ) THEN RAISE EXCEPTION 'Allow the other member to use your email for this FamilySearch invitation before requesting the trade'; END IF;
    INSERT INTO temple_private.family_trade_exchanges (proposer_card_id, recipient_card_id)
    VALUES (p_my_card_id, p_other_card_id) RETURNING id INTO exchange_id;
    RETURN exchange_id;
END;
$function$
;
REVOKE ALL ON FUNCTION public.request_name_exchange(uuid,uuid,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.request_name_exchange(uuid,uuid,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.decide_name_exchange(p_exchange_id uuid, p_decision text, p_email_consent boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        IF proposer.sharing_method='familysearch' AND p_email_consent IS NOT TRUE THEN
            RAISE EXCEPTION 'Allow the other member to use your email for this FamilySearch invitation before accepting the trade';
        END IF;
        IF NOT temple_private.family_trade_compatible(proposer.id, recipient.id)
            OR (proposer.sharing_method='card' AND NOT temple_private.family_trade_card_has_pdf(proposer.id))
            OR (recipient.sharing_method='card' AND NOT temple_private.family_trade_card_has_pdf(recipient.id)) THEN
            RAISE EXCEPTION 'Both cards and verified memberships are required to accept this trade';
        END IF;
        UPDATE public.shared_ordinances
        SET volunteer_id = CASE WHEN id = proposer.id THEN recipient.contributor_id ELSE proposer.contributor_id END,
            contact_consent = (sharing_method='familysearch'),
            status = CASE WHEN sharing_method='familysearch' THEN 'awaiting_invitation' ELSE 'ready_to_perform' END,
            claimed_at = now(), published_at = coalesce(published_at, now()), updated_at = now()
        WHERE id IN (proposer.id, recipient.id);
    END IF;
    UPDATE temple_private.family_trade_exchanges
    SET status = next_status
    WHERE id = exchange.id;
    RETURN exchange.id;
END;
$function$
;
REVOKE ALL ON FUNCTION public.decide_name_exchange(uuid,text,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.decide_name_exchange(uuid,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.propose_family_trade(p_my_card_id uuid, p_other_card_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ BEGIN RETURN public.request_name_exchange(p_my_card_id,p_other_card_id,false); END; $function$;
CREATE OR REPLACE FUNCTION public.respond_family_trade(p_exchange_id uuid, p_decision text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ BEGIN RETURN public.decide_name_exchange(p_exchange_id,p_decision,false); END; $function$;
CREATE OR REPLACE FUNCTION public.list_family_name_trades()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
                'method', o.sharing_method, 'has_pdf', temple_private.family_trade_card_has_pdf(o.id), 'offered_at', f.opened_at
            ) ORDER BY o.created_at DESC)
            FROM temple_private.family_trade_offers f
            JOIN public.shared_ordinances o ON o.id = f.card_id
            WHERE f.contributor_id = auth.uid() AND o.status = 'draft'
        ), '[]'::jsonb),
        'available', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', o.id, 'ordinance', o.ordinance_type, 'gender', f.card_gender, 'scope', o.sharing_scope, 'method', o.sharing_method,
                'offered_at', f.opened_at,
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
                'my_method', CASE WHEN a.contributor_id=auth.uid() THEN a.sharing_method ELSE b.sharing_method END,
                'other_method', CASE WHEN a.contributor_id=auth.uid() THEN b.sharing_method ELSE a.sharing_method END,
                'other_status', CASE WHEN a.contributor_id=auth.uid() THEN b.status ELSE a.status END,
                'my_status', CASE WHEN a.contributor_id=auth.uid() THEN a.status ELSE b.status END,
                'my_card_id', CASE WHEN a.contributor_id = auth.uid() THEN a.id ELSE b.id END,
                'received_card_id', CASE WHEN e.status = 'accepted' THEN CASE
                    WHEN a.contributor_id = auth.uid() AND b.volunteer_id = auth.uid() THEN b.id
                    WHEN b.contributor_id = auth.uid() AND a.volunteer_id = auth.uid() THEN a.id
                END END,
                'my_name', CASE WHEN a.contributor_id = auth.uid() THEN a.deceased_name ELSE b.deceased_name END,
                'my_ordinance', CASE WHEN a.contributor_id = auth.uid() THEN a.ordinance_type ELSE b.ordinance_type END,
                'other_ordinance', CASE WHEN a.contributor_id = auth.uid() THEN b.ordinance_type ELSE a.ordinance_type END,
                'can_accept', e.status = 'pending' AND b.contributor_id = auth.uid()
                    AND temple_private.family_trade_compatible(a.id, b.id),
                'both_complete', a.status = 'reported_complete' AND b.status = 'reported_complete',
                'assigned_card_id', CASE WHEN e.status = 'accepted' THEN (
                    SELECT assigned.id
                    FROM public.shared_ordinances assigned
                    WHERE assigned.id = CASE WHEN a.contributor_id = auth.uid() THEN b.id ELSE a.id END
                      AND assigned.volunteer_id = auth.uid() AND ((assigned.sharing_method='card' AND assigned.status='ready_to_perform'
                        AND public.can_download_temple_card(assigned.id)) OR (assigned.sharing_method='familysearch'
                        AND assigned.status IN ('awaiting_invitation','invitation_sent','ready_to_perform')
                        AND assigned.return_held_at IS NULL AND NOT assigned.contributor_suspended
                        AND public.can_access_sharing_scope(assigned.ward_id,assigned.sharing_scope)))
                ) END
            ) ORDER BY e.created_at DESC)
            FROM temple_private.family_trade_exchanges e
            JOIN public.shared_ordinances a ON a.id = e.proposer_card_id
            JOIN public.shared_ordinances b ON b.id = e.recipient_card_id
            WHERE auth.uid() IN (a.contributor_id, b.contributor_id)
              AND e.status IN ('pending','accepted','closed')
        ), '[]'::jsonb)
    );
$function$
;
CREATE OR REPLACE FUNCTION temple_private.name_shared_phone_eligible(p_card uuid, p_recipient uuid, p_claim uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT EXISTS (
   SELECT 1 FROM public.shared_ordinances o JOIN auth.users u ON u.id=p_recipient
   WHERE o.id=p_card AND o.volunteer_id=p_recipient AND o.claim_chat_id=p_claim
     AND o.contributor_id<>p_recipient AND o.status='invitation_sent' AND o.sharing_method='familysearch'
     AND (NOT o.family_trade_only OR EXISTS (
       SELECT FROM temple_private.family_trade_exchanges e WHERE e.status='accepted'
         AND o.id IN (e.proposer_card_id,e.recipient_card_id))) AND NOT o.contributor_suspended AND o.return_held_at IS NULL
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
$function$
;