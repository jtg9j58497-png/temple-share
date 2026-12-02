CREATE TABLE temple_private.card_relationships (
    card_id uuid PRIMARY KEY REFERENCES public.shared_ordinances(id) ON DELETE CASCADE,
    relationship text NOT NULL CHECK (char_length(relationship) BETWEEN 1 AND 80)
);
ALTER TABLE temple_private.card_relationships ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON temple_private.card_relationships FROM PUBLIC, anon, authenticated;

CREATE FUNCTION temple_private.record_card_relationship(p_card_id uuid, p_relationship text)
RETURNS void
LANGUAGE plpgsql
SET search_path TO ''
AS $$
DECLARE
    note text := nullif(btrim(p_relationship), '');
    card_status text;
    saved text;
BEGIN
    IF char_length(note) > 80 THEN
        RAISE EXCEPTION 'Keep the relationship to 80 characters or fewer';
    END IF;

    SELECT o.status INTO card_status
    FROM public.shared_ordinances o
    WHERE o.id = p_card_id AND o.contributor_id = auth.uid() AND o.sharing_method = 'card'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'This PDF card is unavailable';
    END IF;

    SELECT r.relationship INTO saved
    FROM temple_private.card_relationships r
    WHERE r.card_id = p_card_id;
    IF saved IS NOT DISTINCT FROM note THEN
        RETURN;
    END IF;
    IF saved IS NOT NULL OR card_status <> 'draft' THEN
        RAISE EXCEPTION 'This submission is already saved with a different relationship';
    END IF;

    INSERT INTO temple_private.card_relationships (card_id, relationship)
    VALUES (p_card_id, note);
END;
$$;

CREATE FUNCTION public.prepare_related_card_batch(p_submission_key uuid, p_entries jsonb)
RETURNS uuid[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
    original_entries jsonb;
    card_ids uuid[];
    entry record;
BEGIN
    IF jsonb_typeof(p_entries) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Invalid batch submission';
    END IF;
    SELECT coalesce(jsonb_agg(item - 'relationship' ORDER BY position), '[]'::jsonb)
    INTO original_entries
    FROM jsonb_array_elements(p_entries) WITH ORDINALITY AS entries(item, position);
    card_ids := public.prepare_card_batch(p_submission_key, original_entries);
    FOR entry IN SELECT item, position
        FROM jsonb_array_elements(p_entries) WITH ORDINALITY AS entries(item, position)
    LOOP
        IF entry.item ? 'relationship' AND jsonb_typeof(entry.item->'relationship') NOT IN ('string', 'null') THEN
            RAISE EXCEPTION 'Enter the relationship as text';
        END IF;
        PERFORM temple_private.record_card_relationship(
            card_ids[entry.position::integer], entry.item->>'relationship'
        );
    END LOOP;
    RETURN card_ids;
END;
$$;

CREATE FUNCTION public.create_related_family_trade_offer(
    p_submission_key uuid, p_ward_id uuid, p_deceased_name text,
    p_ordinance_type text, p_sharing_scope text, p_card_gender text,
    p_relationship text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
    card_id uuid;
BEGIN
    card_id := public.create_family_trade_offer(
        p_submission_key, p_ward_id, p_deceased_name, p_ordinance_type,
        p_sharing_scope, p_card_gender
    );
    PERFORM temple_private.record_card_relationship(card_id, p_relationship);
    RETURN card_id;
END;
$$;

CREATE FUNCTION public.list_card_relationships(p_card_ids uuid[])
RETURNS TABLE(card_id uuid, relationship text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
    SELECT r.card_id, r.relationship
    FROM temple_private.card_relationships r
    JOIN public.shared_ordinances o ON o.id = r.card_id
    WHERE r.card_id = ANY(p_card_ids)
      AND auth.uid() IN (o.contributor_id, o.volunteer_id)
      AND public.can_download_temple_card(o.id)
$$;

REVOKE ALL ON FUNCTION temple_private.record_card_relationship(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.prepare_related_card_batch(uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.create_related_family_trade_offer(uuid, uuid, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.list_card_relationships(uuid[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.prepare_related_card_batch(uuid, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_related_family_trade_offer(uuid, uuid, text, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_card_relationships(uuid[]) TO authenticated;
