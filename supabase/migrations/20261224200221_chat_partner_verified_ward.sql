CREATE OR REPLACE FUNCTION public.get_claim_chat(p_ordinance_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    viewer uuid := auth.uid();
    o public.shared_ordinances;
    trade record;
    thread uuid;
    gratitude_card uuid;
    complete boolean;
    partner uuid;
    partner_name text;
    partner_ward text;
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

    -- Only identify the already-authorized conversation partner.
    SELECT w.name INTO partner_ward
    FROM public.memberships m
    JOIN public.wards w ON w.id = m.ward_id
    LEFT JOIN public.profiles p ON p.id = partner
    WHERE m.user_id = partner AND m.status = 'verified' AND w.archived_at IS NULL
    ORDER BY (w.name = p.ward_name) DESC NULLS LAST, m.verified_at DESC NULLS LAST, w.id
    LIMIT 1;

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
        'partner_ward', partner_ward,
        'messages', history
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_temple_share_alerts()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    WITH candidates AS (
        SELECT id FROM public.shared_ordinances
        WHERE NOT family_trade_only AND claim_chat_id IS NOT NULL
          AND (contributor_id = auth.uid() OR volunteer_id = auth.uid())
        UNION
        SELECT trade.id FROM temple_private.family_trade_exchanges trade
        JOIN public.shared_ordinances first_card ON first_card.id = trade.proposer_card_id
        JOIN public.shared_ordinances second_card ON second_card.id = trade.recipient_card_id
        WHERE trade.status = 'accepted' AND auth.uid() IN (first_card.contributor_id, second_card.contributor_id)
    ), conversations AS MATERIALIZED (
        SELECT id, public.get_claim_chat(id) AS chat FROM candidates
    ), unread AS (
        SELECT c.id, c.chat->>'partner_name' AS partner_name,
               c.chat->>'partner_ward' AS partner_ward,
               max((m.value->>'created_at')::timestamptz) AS newest
        FROM conversations c
        CROSS JOIN LATERAL jsonb_array_elements(c.chat->'messages') m
        WHERE m.value->>'mine' = 'false'
          AND NOT EXISTS (
              SELECT 1 FROM temple_private.chat_message_reads seen
              WHERE seen.viewer_id = auth.uid() AND seen.claim_id = (c.chat->>'claim_id')::uuid
                AND seen.message_id = (m.value->>'id')::uuid
          )
        GROUP BY c.id, c.chat->>'partner_name', c.chat->>'partner_ward'
    )
    SELECT jsonb_build_object(
        'membership_requests', (SELECT count(*) FROM public.memberships m
            WHERE m.status = 'pending' AND public.can_manage_membership(m.ward_id)),
        'unread_chats', coalesce((SELECT jsonb_agg(jsonb_build_object(
            'id', id, 'partner_name', partner_name, 'partner_ward', partner_ward) ORDER BY newest DESC, id) FROM unread), '[]'::jsonb)
    );
$function$;
