-- Candidate only, not a production migration. Review and test on fictional isolated project.
-- Preserve signup's initially empty profile and existing records. No backfill.
DO $$ BEGIN
    IF md5((SELECT prosrc FROM pg_proc WHERE oid='public.request_membership(uuid)'::regprocedure)) IS DISTINCT FROM 'cce27e7e89b01333c954722d5239e643'
    THEN RAISE EXCEPTION 'request_membership definition changed; reconcile candidate before applying'; END IF;
END $$;

CREATE FUNCTION temple_private.guard_profile_full_name()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $function$
BEGIN
    IF NULLIF(pg_catalog.btrim(NEW.full_name, U&'\0009\000A\000B\000C\000D\0020\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF'), '') IS NULL THEN
        RAISE EXCEPTION 'Enter your full name before saving your profile.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION temple_private.guard_profile_full_name() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER guard_profile_full_name
BEFORE UPDATE OF full_name ON public.profiles
FOR EACH ROW EXECUTE FUNCTION temple_private.guard_profile_full_name();

-- Preserve the existing authenticated RPC and its signature, privileges and security context.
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

    -- Existing unnamed profiles remain valid until a name is explicitly saved.
    -- A new membership request must identify the requesting member.
    IF NOT EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE p.id = v_user_id
          AND NULLIF(pg_catalog.btrim(p.full_name, U&'\0009\000A\000B\000C\000D\0020\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF'), '') IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Save your full name in My Profile before requesting Ward membership.'
            USING ERRCODE = '23514';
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
$function$
;
