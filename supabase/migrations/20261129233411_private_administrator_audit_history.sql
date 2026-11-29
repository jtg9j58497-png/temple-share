-- Keep administrator action history in the existing private schema.
-- The event retains identifiers if the source records are removed.
create table temple_private.administrator_audit_events (
    id bigint generated always as identity primary key,
    occurred_at timestamptz not null default clock_timestamp(),
    actor_id uuid not null,
    action text not null check (action in (
        'membership_approved',
        'membership_rejected',
        'membership_revoked',
        'membership_reinstated',
        'held_pdf_reposted'
    )),
    ward_id uuid not null,
    target_id uuid not null
);

alter table temple_private.administrator_audit_events enable row level security;
revoke all on table temple_private.administrator_audit_events from public, anon, authenticated, service_role;
revoke all on sequence temple_private.administrator_audit_events_id_seq from public, anon, authenticated, service_role;

-- Record each successful action in the same transaction as the existing update.

CREATE OR REPLACE FUNCTION public.review_membership(p_membership_id uuid, p_decision text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_updated_id UUID;
    v_ward_id uuid;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF p_decision IS NULL
       OR p_decision NOT IN ('approve', 'reject')
    THEN
        RAISE EXCEPTION 'Invalid membership decision';
    END IF;

    UPDATE public.memberships m
    SET status = CASE
            WHEN p_decision = 'approve'
            THEN 'verified'
            ELSE 'rejected'
        END,
        verified_at = CASE
            WHEN p_decision = 'approve'
            THEN NOW()
            ELSE NULL
        END
    WHERE m.id = p_membership_id
      AND m.status = 'pending'
      AND m.user_id <> v_user_id
      AND EXISTS (
          SELECT 1
          FROM public.membership_administrators a
          WHERE a.user_id = v_user_id
          AND (
              a.authority = 'global_admin'
              OR (
                  a.authority = 'ward_admin'
                  AND a.ward_id = m.ward_id AND EXISTS (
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
    RETURNING m.id, m.ward_id INTO v_updated_id, v_ward_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Membership review unavailable';
    END IF;

    INSERT INTO temple_private.administrator_audit_events (
        actor_id, action, ward_id, target_id
    ) VALUES (
        v_user_id,
        CASE WHEN p_decision = 'approve' THEN 'membership_approved' ELSE 'membership_rejected' END,
        v_ward_id,
        v_updated_id
    );

    RETURN v_updated_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_membership(p_membership_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_updated_id UUID;
    v_ward_id uuid;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    UPDATE public.memberships m
    SET status = 'revoked',
        verified_at = NULL
    WHERE m.id = p_membership_id
      AND m.status = 'verified'
      AND m.user_id <> v_user_id
      AND EXISTS (
          SELECT 1
          FROM public.membership_administrators a
          WHERE a.user_id = v_user_id
          AND (
              a.authority = 'global_admin'
              OR (
                  a.authority = 'ward_admin'
                  AND a.ward_id = m.ward_id AND EXISTS (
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
    RETURNING m.id, m.ward_id INTO v_updated_id, v_ward_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Membership revocation unavailable';
    END IF;

    INSERT INTO temple_private.administrator_audit_events (
        actor_id, action, ward_id, target_id
    ) VALUES (
        v_user_id,
        'membership_revoked',
        v_ward_id,
        v_updated_id
    );

    RETURN v_updated_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.reinstate_membership(p_membership_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    v_updated_id uuid;
    v_ward_id uuid;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    UPDATE public.memberships m
    SET status = 'verified',
        verified_at = NOW()
    WHERE m.id = p_membership_id
      AND m.status = 'revoked'
      AND m.user_id <> v_user_id
      AND EXISTS (
          SELECT 1
          FROM public.membership_administrators a
          WHERE a.user_id = v_user_id
            AND (
                a.authority = 'global_admin'
                OR (
                    a.authority = 'ward_admin'
                    AND a.ward_id = m.ward_id AND EXISTS (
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
    RETURNING m.id, m.ward_id INTO v_updated_id, v_ward_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Membership reinstatement unavailable';
    END IF;

    INSERT INTO temple_private.administrator_audit_events (
        actor_id, action, ward_id, target_id
    ) VALUES (
        v_user_id,
        'membership_reinstated',
        v_ward_id,
        v_updated_id
    );

    RETURN v_updated_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.repost_held_pdf_card(p_ordinance_id uuid, p_confirmed_incomplete boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_id uuid;
    v_ward_id uuid;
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
    RETURNING o.id, o.ward_id INTO v_id, v_ward_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'This held card is unavailable for reposting. The sharer must have verified membership.';
    END IF;

    INSERT INTO temple_private.administrator_audit_events (
        actor_id, action, ward_id, target_id
    ) VALUES (
        auth.uid(),
        'held_pdf_reposted',
        v_ward_id,
        v_id
    );

    RETURN v_id;
END;
$function$;
