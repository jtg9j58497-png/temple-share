CREATE TABLE temple_private.chat_message_reads (
    viewer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    claim_id uuid NOT NULL,
    message_id uuid NOT NULL,
    PRIMARY KEY (viewer_id, claim_id, message_id)
);
ALTER TABLE temple_private.chat_message_reads ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE temple_private.chat_message_reads FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.get_temple_share_alerts() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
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
               max((m.value->>'created_at')::timestamptz) AS newest
        FROM conversations c
        CROSS JOIN LATERAL jsonb_array_elements(c.chat->'messages') m
        WHERE m.value->>'mine' = 'false'
          AND NOT EXISTS (
              SELECT 1 FROM temple_private.chat_message_reads seen
              WHERE seen.viewer_id = auth.uid() AND seen.claim_id = (c.chat->>'claim_id')::uuid
                AND seen.message_id = (m.value->>'id')::uuid
          )
        GROUP BY c.id, c.chat->>'partner_name'
    )
    SELECT jsonb_build_object(
        'membership_requests', (SELECT count(*) FROM public.memberships m
            WHERE m.status = 'pending' AND public.can_manage_membership(m.ward_id)),
        'unread_chats', coalesce((SELECT jsonb_agg(jsonb_build_object(
            'id', id, 'partner_name', partner_name) ORDER BY newest DESC, id) FROM unread), '[]'::jsonb)
    );
$$;

CREATE FUNCTION public.mark_temple_share_chat_read(p_conversation_id uuid, p_claim_id uuid, p_message_ids uuid[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    viewer uuid := auth.uid();
    chat jsonb;
BEGIN
    IF viewer IS NULL OR cardinality(p_message_ids) IS NULL OR cardinality(p_message_ids) = 0 THEN RETURN; END IF;
    chat := public.get_claim_chat(p_conversation_id);
    IF p_claim_id IS NULL OR (chat->>'claim_id')::uuid IS DISTINCT FROM p_claim_id THEN RETURN; END IF;

    INSERT INTO temple_private.chat_message_reads (viewer_id, claim_id, message_id)
    SELECT viewer, p_claim_id, (m.value->>'id')::uuid
    FROM jsonb_array_elements(chat->'messages') m
    WHERE m.value->>'mine' = 'false' AND (m.value->>'id')::uuid = ANY(p_message_ids)
    ON CONFLICT DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION public.get_temple_share_alerts(),
    public.mark_temple_share_chat_read(uuid, uuid, uuid[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_temple_share_alerts(),
    public.mark_temple_share_chat_read(uuid, uuid, uuid[]) TO authenticated;
