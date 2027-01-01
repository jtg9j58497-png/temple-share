-- Emergency schema-only rollback; never run during a normal release.
-- This restores the two original functions and removes only the two new functions
-- and one new trigger. It does not restore data or undo user activity.
-- First revert the published frontend to its previous verified commit.
-- Run only after checking current production state and the incident plan.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $rollback_guard$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('public.request_membership(uuid)')) IS DISTINCT FROM '7d6a1d289d9770661d3714fabf8deef0' THEN RAISE EXCEPTION 'Rollback refused: public.request_membership(uuid) differs from the rehearsed release'; END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('temple_private.completion_phone_eligible(uuid,uuid)')) IS DISTINCT FROM 'd6b2782904ae698e3388ec9fbf1bee4c' THEN RAISE EXCEPTION 'Rollback refused: temple_private.completion_phone_eligible(uuid,uuid) differs from the rehearsed release'; END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('temple_private.guard_profile_full_name()')) IS DISTINCT FROM '8cc6036ede4ba78eae101ffa9173377b' THEN RAISE EXCEPTION 'Rollback refused: temple_private.guard_profile_full_name() differs from the rehearsed release'; END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('public.get_temple_trade_alerts()')) IS DISTINCT FROM '836d05225087190a073af244b31241ca' THEN RAISE EXCEPTION 'Rollback refused: public.get_temple_trade_alerts() differs from the rehearsed release'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid='public.profiles'::regclass AND t.tgname='guard_profile_full_name' AND t.tgenabled='O' AND pg_get_triggerdef(t.oid)='CREATE TRIGGER guard_profile_full_name BEFORE UPDATE OF full_name ON public.profiles FOR EACH ROW EXECUTE FUNCTION temple_private.guard_profile_full_name()') THEN RAISE EXCEPTION 'Rollback refused: trigger definition changed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('public.request_membership(uuid)') AND prosecdef AND proacl::text='{postgres=X/postgres,authenticated=X/postgres}') THEN RAISE EXCEPTION 'Rollback refused: membership permissions changed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('temple_private.completion_phone_eligible(uuid,uuid)') AND NOT prosecdef AND proacl::text='{postgres=X/postgres}') THEN RAISE EXCEPTION 'Rollback refused: completion permissions changed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('public.get_temple_trade_alerts()') AND prosecdef AND proacl::text='{postgres=X/postgres,authenticated=X/postgres}') THEN RAISE EXCEPTION 'Rollback refused: trade alert permissions changed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('temple_private.guard_profile_full_name()') AND NOT prosecdef AND proacl::text='{postgres=X/postgres}') THEN RAISE EXCEPTION 'Rollback refused: profile guard permissions changed'; END IF;
END;
$rollback_guard$;
DROP TRIGGER guard_profile_full_name ON public.profiles;
CREATE OR REPLACE FUNCTION public.request_membership(p_ward_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_membership_id UUID;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.wards
        WHERE id = p_ward_id
    ) THEN
        RAISE EXCEPTION 'Invalid ward';
    END IF;

    -- A verified member already has access throughout their stake.
    IF EXISTS (
        SELECT 1 FROM public.memberships m
        JOIN public.wards current_ward ON current_ward.id = m.ward_id
        JOIN public.wards requested_ward ON requested_ward.id = p_ward_id
        WHERE m.user_id = v_user_id AND m.status = 'verified'
          AND current_ward.stake_id = requested_ward.stake_id
    ) THEN
        RAISE EXCEPTION 'You are already a verified member of this Stake';
    END IF;

    INSERT INTO public.memberships (
        user_id,
        ward_id,
        status
    )
    VALUES (
        v_user_id,
        p_ward_id,
        'pending'
    )
    ON CONFLICT (user_id, ward_id)
    DO NOTHING
    RETURNING id INTO v_membership_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Membership record already exists';
    END IF;

    RETURN v_membership_id;
END;
$function$;
CREATE OR REPLACE FUNCTION temple_private.completion_phone_eligible(p_card uuid, p_recipient uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists (
   select 1 from public.shared_ordinances o join auth.users u on u.id=p_recipient
   where o.id=p_card and o.contributor_id=p_recipient and o.volunteer_id is not null
   and o.status='reported_complete' and o.completed_at is not null
   and not o.family_trade_only and not o.contributor_suspended
   and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())
   and temple_private.contributor_is_verified(o.contributor_id,o.ward_id)
 );
$function$;
DROP FUNCTION temple_private.guard_profile_full_name() RESTRICT;
DROP FUNCTION public.get_temple_trade_alerts() RESTRICT;
DO $rollback_verify$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('public.request_membership(uuid)')) IS DISTINCT FROM 'cce27e7e89b01333c954722d5239e643' THEN RAISE EXCEPTION 'Restored function differs: public.request_membership(uuid)'; END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure('temple_private.completion_phone_eligible(uuid,uuid)')) IS DISTINCT FROM '658e2ae14296d6c5a0ac763cc8e818bc' THEN RAISE EXCEPTION 'Restored function differs: temple_private.completion_phone_eligible(uuid,uuid)'; END IF;
END;
$rollback_verify$;
COMMIT;

