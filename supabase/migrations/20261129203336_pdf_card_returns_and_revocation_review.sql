-- PDF card return and revocation review. Church-record verification is manual.

CREATE OR REPLACE FUNCTION public.request_ordinance_return(p_ordinance_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_updated_id UUID;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    -- The current assignee may relinquish a PDF card even after membership revocation.
    UPDATE public.shared_ordinances
    SET status = 'available',
        volunteer_id = NULL,
        contact_consent = false,
        claimed_at = NULL,
        return_requested_at = NULL,
        return_previous_status = NULL,
        return_held_at = NULL,
        updated_at = now()
    WHERE id = p_ordinance_id
      AND volunteer_id = v_user_id
      AND sharing_method = 'card'
      AND status IN ('ready_to_perform', 'return_pending')
    RETURNING id INTO v_updated_id;

    IF FOUND THEN
        RETURN v_updated_id;
    END IF;

    UPDATE public.shared_ordinances
    SET return_previous_status = status,
        status = 'return_pending',
        return_requested_at = NOW(),
        updated_at = NOW()
    WHERE id = p_ordinance_id
      AND volunteer_id = v_user_id
      AND sharing_method = 'familysearch'
      AND status IN (
          'awaiting_invitation',
          'invitation_sent',
          'ready_to_perform'
      )
      AND EXISTS (
          SELECT 1
          FROM public.memberships m
          JOIN public.wards own_ward
              ON own_ward.id = m.ward_id
          JOIN public.wards shared_ward
              ON shared_ward.id = shared_ordinances.ward_id
          WHERE m.user_id = v_user_id
            AND m.status = 'verified'
            AND (
                (
                    shared_ordinances.sharing_scope = 'ward'
                    AND m.ward_id = shared_ordinances.ward_id
                )
                OR
                (
                    shared_ordinances.sharing_scope = 'stake'
                    AND own_ward.stake_id = shared_ward.stake_id
                )
            )
          FOR SHARE OF m
      )
    RETURNING id INTO v_updated_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Return action unavailable';
    END IF;

    RETURN v_updated_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_ordinance_return(p_ordinance_id uuid, p_decision text, p_safety_confirmed boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_updated_id UUID;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF p_decision IS NULL
       OR p_decision NOT IN ('approve', 'hold') THEN
        RAISE EXCEPTION 'Invalid return decision';
    END IF;

    IF p_decision = 'approve'
       AND p_safety_confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'Safety confirmation required';
    END IF;

    UPDATE public.shared_ordinances
    SET status = CASE
            WHEN p_decision = 'approve'
            THEN 'available'
            ELSE 'return_pending'
        END,
        volunteer_id = CASE
            WHEN p_decision = 'approve'
            THEN NULL ELSE volunteer_id
        END,
        contact_consent = CASE
            WHEN p_decision = 'approve'
            THEN FALSE ELSE contact_consent
        END,
        claimed_at = CASE
            WHEN p_decision = 'approve'
            THEN NULL ELSE claimed_at
        END,
        return_requested_at = CASE
            WHEN p_decision = 'approve'
            THEN NULL ELSE return_requested_at
        END,
        return_previous_status = CASE
            WHEN p_decision = 'approve'
            THEN NULL ELSE return_previous_status
        END,
        return_held_at = CASE
            WHEN p_decision = 'hold'
            THEN NOW() ELSE NULL
        END,
        updated_at = NOW()
    WHERE id = p_ordinance_id
      AND contributor_id = v_user_id
      AND sharing_method = 'familysearch'
      AND status = 'return_pending'
      AND volunteer_id IS NOT NULL
      AND EXISTS (
          SELECT 1
          FROM public.memberships m
          WHERE m.user_id = v_user_id
            AND m.ward_id = shared_ordinances.ward_id
            AND m.status = 'verified'
          FOR SHARE
      )
    RETURNING id INTO v_updated_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Return review unavailable';
    END IF;

    RETURN v_updated_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.hold_revoked_assignment(p_ordinance_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_updated_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    UPDATE public.shared_ordinances o
    SET
        return_previous_status = CASE
            WHEN o.status = 'return_pending'
            THEN o.return_previous_status
            ELSE o.status
        END,
        status = 'return_pending',
        return_requested_at =
            COALESCE(o.return_requested_at, NOW()),
        return_held_at = NOW(),
        contact_consent = FALSE,
        updated_at = NOW()
    WHERE o.id = p_ordinance_id
      AND o.sharing_method = 'familysearch'
      AND EXISTS (
          SELECT 1
          FROM public.list_revoked_assignments() r
          WHERE r.ordinance_id = o.id
      )
      AND EXISTS (
          SELECT 1
          FROM public.membership_administrators a
          WHERE a.user_id = auth.uid()
            AND (
                a.authority = 'global_admin'
                OR (
                    a.authority = 'ward_admin'
                    AND a.ward_id = o.ward_id AND EXISTS (
                SELECT 1
                FROM public.memberships am
                WHERE am.user_id = a.user_id
                AND am.ward_id = a.ward_id
                AND am.status = 'verified'
            )
                )
            )
          FOR SHARE OF a
      )
      AND o.volunteer_id IS NOT NULL
      AND o.status IN (
          'awaiting_invitation',
          'invitation_sent',
          'ready_to_perform',
          'return_pending'
      )
    RETURNING o.id INTO v_updated_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Revoked assignment hold unavailable';
    END IF;

    RETURN v_updated_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_revoked_assignments()
 RETURNS TABLE(ordinance_id uuid, deceased_name text, ordinance_type text, sharing_method text, assignment_status text, ward_id uuid, volunteer_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    SELECT
        o.id,
        o.deceased_name,
        o.ordinance_type,
        o.sharing_method,
        o.status,
        o.ward_id,
        o.volunteer_id
    FROM public.shared_ordinances o
    JOIN public.wards sw
        ON sw.id = o.ward_id
    WHERE auth.uid() IS NOT NULL
      AND public.can_manage_membership(o.ward_id)
      AND o.volunteer_id IS NOT NULL
      AND o.status IN (
          'awaiting_invitation',
          'invitation_sent',
          'ready_to_perform',
          'return_pending'
      )
      AND (
          (o.sharing_method = 'card' AND o.return_held_at IS NOT NULL)
          OR (
              EXISTS (
                  SELECT 1
                  FROM public.memberships cm
                  WHERE cm.user_id = o.contributor_id
                    AND cm.ward_id = o.ward_id
                    AND cm.status = 'revoked'
              )
              AND NOT temple_private.contributor_is_verified(
                  o.contributor_id, o.ward_id
              )
          )
          OR
          (
              EXISTS (
                  SELECT 1
                  FROM public.memberships rm
                  JOIN public.wards rw
                      ON rw.id = rm.ward_id
                  WHERE rm.user_id = o.volunteer_id
                    AND rm.status = 'revoked'
                    AND (
                        rm.ward_id = o.ward_id
                        OR (
                            o.sharing_scope = 'stake'
                            AND rw.stake_id = sw.stake_id
                        )
                    )
              )
              AND NOT EXISTS (
                  SELECT 1
                  FROM public.memberships m
                  JOIN public.wards vw
                      ON vw.id = m.ward_id
                  WHERE m.user_id = o.volunteer_id
                    AND m.status = 'verified'
                    AND (
                        m.ward_id = o.ward_id
                        OR (
                            o.sharing_scope = 'stake'
                            AND vw.stake_id = sw.stake_id
                        )
                    )
              )
          )
      )
    ORDER BY o.created_at;
$function$;

CREATE OR REPLACE FUNCTION public.suspend_revoked_contributions()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status
       AND NEW.status = 'revoked' THEN

        UPDATE public.shared_ordinances
        SET contributor_suspended = true,
            updated_at = NOW()
        WHERE contributor_id = NEW.user_id
          AND ward_id = NEW.ward_id
          AND status = 'available'
          AND volunteer_id IS NULL
          AND sharing_method <> 'card';

        -- A held assignment stays with its assignee until they return it or an admin
        -- confirms it is incomplete. Another verified ward in the stake still qualifies.
        UPDATE public.shared_ordinances o
        SET status = CASE
                WHEN o.volunteer_id IS NULL THEN o.status
                ELSE 'return_pending'
            END,
            return_previous_status = CASE
                WHEN o.volunteer_id IS NOT NULL AND o.status <> 'return_pending' THEN o.status
                ELSE o.return_previous_status
            END,
            return_held_at = CASE
                WHEN o.volunteer_id IS NOT NULL THEN coalesce(o.return_held_at, now())
                ELSE o.return_held_at
            END,
            contact_consent = false,
            contributor_suspended = o.contributor_suspended
                OR (o.contributor_id = NEW.user_id AND o.ward_id = NEW.ward_id),
            updated_at = now()
        FROM public.wards sharing_ward, public.wards revoked_ward
        WHERE o.ward_id = sharing_ward.id
          AND revoked_ward.id = NEW.ward_id
          AND o.sharing_method = 'card'
          AND (
              (
                  o.contributor_id = NEW.user_id
                  AND o.ward_id = NEW.ward_id
                  AND (
                      (o.status = 'available' AND o.volunteer_id IS NULL)
                      OR (o.status IN ('ready_to_perform', 'return_pending') AND o.volunteer_id IS NOT NULL)
                  )
              )
              OR (
                  o.volunteer_id = NEW.user_id
                  AND o.status IN ('ready_to_perform', 'return_pending')
                  AND (
                      o.ward_id = NEW.ward_id
                      OR (o.sharing_scope = 'stake' AND sharing_ward.stake_id = revoked_ward.stake_id)
                  )
                  AND NOT EXISTS (
                      SELECT 1
                      FROM public.memberships active_membership
                      JOIN public.wards active_ward ON active_ward.id = active_membership.ward_id
                      WHERE active_membership.user_id = NEW.user_id
                        AND active_membership.status = 'verified'
                        AND (
                            active_ward.id = o.ward_id
                            OR (o.sharing_scope = 'stake' AND active_ward.stake_id = sharing_ward.stake_id)
                        )
                      FOR SHARE OF active_membership
                  )
              )
          );

    END IF;

    RETURN NEW;
END;
$function$;

CREATE FUNCTION public.list_revoked_pdf_cards_for_return()
RETURNS TABLE(ordinance_id uuid, ordinance_type text, claimed_at timestamptz)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
    SELECT o.id, o.ordinance_type, o.claimed_at
    FROM public.shared_ordinances o
    WHERE o.volunteer_id = auth.uid()
      AND o.sharing_method = 'card'
      AND o.status = 'return_pending'
      AND o.return_held_at IS NOT NULL
      AND NOT public.can_access_sharing_scope(o.ward_id, o.sharing_scope)
    ORDER BY o.claimed_at, o.id;
$function$;

REVOKE ALL ON FUNCTION public.list_revoked_pdf_cards_for_return() FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.list_revoked_pdf_cards_for_return() TO authenticated;

CREATE FUNCTION public.repost_held_pdf_card(
    p_ordinance_id uuid,
    p_confirmed_incomplete boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF p_confirmed_incomplete IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Confirm in Church records that the ordinance is incomplete';
    END IF;

    UPDATE public.shared_ordinances o
    SET status = 'available',
        volunteer_id = NULL,
        contact_consent = false,
        claimed_at = NULL,
        return_requested_at = NULL,
        return_previous_status = NULL,
        return_held_at = NULL,
        contributor_suspended = false,
        updated_at = now()
    WHERE o.id = p_ordinance_id
      AND o.sharing_method = 'card'
      AND o.status = 'return_pending'
      AND o.return_held_at IS NOT NULL
      AND o.volunteer_id IS NOT NULL
      AND public.can_manage_membership(o.ward_id)
      AND EXISTS (
          SELECT 1
          FROM public.memberships m
          WHERE m.user_id = o.contributor_id
            AND m.ward_id = o.ward_id
            AND m.status = 'verified'
          FOR SHARE
      )
    RETURNING o.id INTO v_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'This held card is unavailable for reposting. The sharer must have verified membership.';
    END IF;

    RETURN v_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.repost_held_pdf_card(uuid,boolean) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.repost_held_pdf_card(uuid,boolean) TO authenticated;

ALTER POLICY temple_cards_select_authorized ON storage.objects
USING (
    bucket_id = 'temple-cards'
    AND EXISTS (
        SELECT 1
        FROM public.shared_ordinances o
        WHERE storage.objects.name = o.id::text || '/card'
          AND o.status IN ('draft', 'available', 'awaiting_invitation',
                           'invitation_sent', 'ready_to_perform', 'return_pending')
          AND (
              (o.contributor_id = auth.uid()
               AND temple_private.contributor_is_verified(auth.uid(), o.ward_id))
              OR
              (o.volunteer_id = auth.uid()
               AND (o.sharing_method <> 'card' OR o.return_held_at IS NULL)
               AND public.can_access_sharing_scope(o.ward_id, o.sharing_scope))
          )
    )
);
