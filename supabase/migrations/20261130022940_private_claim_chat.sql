ALTER TABLE public.shared_ordinances ADD COLUMN claim_chat_id uuid;
UPDATE public.shared_ordinances SET claim_chat_id = gen_random_uuid()
WHERE volunteer_id IS NOT NULL;

CREATE FUNCTION temple_private.assign_claim_chat_id()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
    IF TG_OP = 'INSERT' OR NEW.volunteer_id IS DISTINCT FROM OLD.volunteer_id THEN
        NEW.claim_chat_id := CASE WHEN NEW.volunteer_id IS NOT NULL THEN gen_random_uuid() END;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION temple_private.assign_claim_chat_id() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER assign_claim_chat_id
BEFORE INSERT OR UPDATE OF volunteer_id ON public.shared_ordinances
FOR EACH ROW EXECUTE FUNCTION temple_private.assign_claim_chat_id();

CREATE TABLE temple_private.claim_chat_messages (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    claim_chat_id uuid NOT NULL,
    ordinance_id uuid NOT NULL REFERENCES public.shared_ordinances(id) ON DELETE CASCADE,
    sender_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    message text NOT NULL CHECK (char_length(btrim(message)) BETWEEN 1 AND 1000),
    created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE temple_private.claim_chat_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE temple_private.claim_chat_messages FROM PUBLIC, anon, authenticated;
CREATE INDEX claim_chat_messages_thread_time
    ON temple_private.claim_chat_messages (claim_chat_id, created_at, id);

ALTER TABLE public.gratitude_messages ADD COLUMN thank_you_level text
    CHECK (thank_you_level IN ('star', 'moon', 'sun'));

CREATE FUNCTION temple_private.claim_chat_can_write(o public.shared_ordinances)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT o.return_held_at IS NULL
      AND NOT o.contributor_suspended
      AND o.status IN ('awaiting_invitation', 'invitation_sent', 'ready_to_perform',
                       'return_pending', 'reported_complete')
      AND temple_private.contributor_is_verified(o.contributor_id, o.ward_id)
      AND EXISTS (
          SELECT 1 FROM public.memberships m
          JOIN public.wards member_ward ON member_ward.id = m.ward_id
          JOIN public.wards origin_ward ON origin_ward.id = o.ward_id
          WHERE m.user_id = o.volunteer_id AND m.status = 'verified'
            AND (m.ward_id = o.ward_id OR
                 (o.sharing_scope = 'stake' AND member_ward.stake_id = origin_ward.stake_id))
      );
$$;
REVOKE ALL ON FUNCTION temple_private.claim_chat_can_write(public.shared_ordinances)
    FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.get_claim_chat(p_ordinance_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    viewer uuid := auth.uid();
    o public.shared_ordinances;
    partner uuid;
    partner_name text;
    partner_thanks bigint;
    writable boolean;
    history jsonb;
BEGIN
    SELECT * INTO o FROM public.shared_ordinances
    WHERE id = p_ordinance_id AND claim_chat_id IS NOT NULL
        AND viewer IN (contributor_id, volunteer_id);
    IF NOT FOUND THEN RETURN NULL; END IF;

    writable := temple_private.claim_chat_can_write(o);
    IF NOT writable AND o.status <> 'reported_complete' THEN RETURN NULL; END IF;

    partner := CASE WHEN viewer = o.contributor_id THEN o.volunteer_id ELSE o.contributor_id END;
    SELECT NULLIF(btrim(full_name), '') INTO partner_name FROM public.profiles WHERE id = partner;
    SELECT count(*) INTO partner_thanks
    FROM public.shared_ordinances completed
    WHERE completed.status = 'reported_complete'
      AND partner IN (completed.contributor_id, completed.volunteer_id)
      AND EXISTS (
          SELECT 1 FROM public.gratitude_messages g
          WHERE g.ordinance_id = completed.id
            AND g.sender_id = CASE WHEN partner = completed.contributor_id
                THEN completed.volunteer_id ELSE completed.contributor_id END
      );

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', m.id, 'mine', m.sender_id = viewer, 'message', m.message,
        'created_at', m.created_at, 'is_gratitude', m.is_gratitude, 'level', m.level
    ) ORDER BY m.created_at, m.id), '[]'::jsonb) INTO history
    FROM (
        SELECT c.id, c.sender_id, c.message, c.created_at,
            false AS is_gratitude, NULL::text AS level
        FROM temple_private.claim_chat_messages c
        WHERE writable AND c.claim_chat_id = o.claim_chat_id
        UNION ALL
        SELECT g.id, g.sender_id, g.message, g.created_at, true, g.thank_you_level
        FROM public.gratitude_messages g
        WHERE o.status = 'reported_complete' AND g.ordinance_id = o.id
            AND g.sender_id IN (o.contributor_id, o.volunteer_id)
    ) m;

    RETURN jsonb_build_object(
        'claim_id', o.claim_chat_id, 'can_write', writable,
        'can_thank', writable AND o.status = 'reported_complete',
        'partner_name', coalesce(partner_name, CASE WHEN viewer = o.contributor_id THEN 'Server' ELSE 'Sharer' END),
        'partner_thanks', partner_thanks, 'messages', history
    );
END;
$$;

CREATE FUNCTION public.send_claim_chat(
    p_ordinance_id uuid, p_claim_id uuid, p_message text, p_thank_you_level text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    sender uuid := auth.uid();
    o public.shared_ordinances;
    sent_id uuid;
BEGIN
    IF p_message IS NULL OR char_length(btrim(p_message)) NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Message must contain 1 to 1000 characters';
    END IF;
    IF p_thank_you_level IS NOT NULL AND p_thank_you_level NOT IN ('star','moon','sun') THEN
        RAISE EXCEPTION 'Choose Star, Moon or Sun';
    END IF;

    SELECT * INTO o FROM public.shared_ordinances
    WHERE id = p_ordinance_id AND claim_chat_id = p_claim_id
        AND sender IN (contributor_id, volunteer_id)
    FOR UPDATE;
    IF NOT FOUND OR NOT temple_private.claim_chat_can_write(o) THEN
        RAISE EXCEPTION 'This conversation is unavailable';
    END IF;

    IF p_thank_you_level IS NOT NULL THEN
        sent_id := public.send_gratitude(o.id, p_message);
        UPDATE public.gratitude_messages SET thank_you_level = p_thank_you_level WHERE id = sent_id;
    ELSE
        INSERT INTO temple_private.claim_chat_messages (claim_chat_id, ordinance_id, sender_id, message)
        VALUES (o.claim_chat_id, o.id, sender, btrim(p_message)) RETURNING id INTO sent_id;
    END IF;
    RETURN sent_id;
END;
$$;

REVOKE ALL ON FUNCTION public.get_claim_chat(uuid),
    public.send_claim_chat(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_claim_chat(uuid),
    public.send_claim_chat(uuid, uuid, text, text) TO authenticated;
