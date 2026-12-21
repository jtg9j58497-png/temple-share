alter table public.wards add column if not exists archived_at timestamptz;
create function account_role_private.can_manage_stake_wards(p_stake_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
 select auth.uid() is not null and exists (
   select 1 from public.membership_administrators a
   left join public.wards anchor on anchor.id=a.ward_id
   where a.user_id=auth.uid() and (a.authority='global_admin' or
     (a.authority='stake_admin' and anchor.stake_id=p_stake_id
     and temple_private.is_verified_stake_peer(a.user_id,a.ward_id)))
 );
$$;
create function account_role_private.managed_stake_wards()
returns table(stake_id uuid, stake_name text, ward_id uuid, ward_name text, archived boolean, can_archive boolean)
language sql stable security definer set search_path = '' as $$
 select s.id,s.name,w.id,w.name,w.archived_at is not null,
   w.id is not null and not exists(select 1 from public.memberships m where m.ward_id=w.id)
   and not exists(select 1 from public.membership_administrators a where a.ward_id=w.id)
   and not exists(select 1 from public.shared_ordinances o where o.ward_id=w.id)
   and not exists(select 1 from public.account_invitation_attempts i where i.ward_id=w.id)
 from public.stakes s left join public.wards w on w.stake_id=s.id
 where account_role_private.can_manage_stake_wards(s.id)
 order by s.name,w.name;
$$;
create function account_role_private.save_stake_ward(p_stake_id uuid,p_ward_id uuid,p_name text,p_archived boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_name text:= btrim(p_name); v_archived timestamptz;
begin
 if not account_role_private.can_manage_stake_wards(p_stake_id) then raise exception 'Not authorized to manage this Stake' using errcode='42501'; end if;
 if v_name is null or char_length(v_name) not between 1 and 120 or v_name ~ '[[:cntrl:]]' or p_archived is null then raise exception 'Enter a valid Ward name (1–120 characters)'; end if;
 perform 1 from public.stakes where id=p_stake_id for update;
 if not found then raise exception 'Stake not found'; end if;
 if p_ward_id is not null then
   select id,archived_at into v_id,v_archived from public.wards where id=p_ward_id and stake_id=p_stake_id for update;
   if not found then raise exception 'Ward not found in this Stake'; end if;
 end if;
 if exists(select 1 from public.wards where stake_id=p_stake_id and lower(btrim(name))=lower(v_name) and id is distinct from p_ward_id) then
   raise exception 'A Ward with that name already exists in this Stake';
 end if;
 if p_ward_id is null then
   if p_archived then raise exception 'New Wards must be active'; end if;
   insert into public.wards(stake_id,name) values(p_stake_id,v_name) returning id into v_id;
 else
   if p_archived and v_archived is null and (
      exists(select 1 from public.memberships where ward_id=v_id)
      or exists(select 1 from public.membership_administrators where ward_id=v_id)
      or exists(select 1 from public.shared_ordinances where ward_id=v_id)
      or exists(select 1 from public.account_invitation_attempts where ward_id=v_id)
   ) then raise exception 'This Ward has membership, card, administrator or invitation records and cannot be deactivated'; end if;
   update public.wards set name=v_name,archived_at=case when p_archived then coalesce(v_archived,now()) else null end where id=v_id;
 end if;
 return v_id;
end;
$$;
create function public.managed_stake_wards()
returns table(stake_id uuid, stake_name text, ward_id uuid, ward_name text, archived boolean, can_archive boolean)
language sql stable security invoker set search_path = '' as $$
 select * from account_role_private.managed_stake_wards();
$$;
create function public.save_stake_ward(p_stake_id uuid,p_ward_id uuid,p_name text,p_archived boolean)
returns uuid language sql security invoker set search_path = '' as $$
 select account_role_private.save_stake_ward(p_stake_id,p_ward_id,p_name,p_archived);
$$;
revoke all on function account_role_private.can_manage_stake_wards(uuid), account_role_private.managed_stake_wards(), account_role_private.save_stake_ward(uuid,uuid,text,boolean), public.managed_stake_wards(), public.save_stake_ward(uuid,uuid,text,boolean) from public,anon,authenticated;
grant execute on function account_role_private.managed_stake_wards(), account_role_private.save_stake_ward(uuid,uuid,text,boolean), public.managed_stake_wards(), public.save_stake_ward(uuid,uuid,text,boolean) to authenticated;
create function account_role_private.guard_active_ward_reference()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
 if new.ward_id is null then return new; end if;
 perform 1 from public.wards where id=new.ward_id and archived_at is null for share;
 if not found then raise exception 'Ward is inactive or invalid'; end if;
 return new;
end; $$;
revoke all on function account_role_private.guard_active_ward_reference() from public,anon,authenticated;
create trigger active_ward_membership before insert or update of ward_id on public.memberships for each row execute function account_role_private.guard_active_ward_reference();
create trigger active_ward_admin before insert or update of ward_id on public.membership_administrators for each row execute function account_role_private.guard_active_ward_reference();
create trigger active_ward_card before insert or update of ward_id on public.shared_ordinances for each row execute function account_role_private.guard_active_ward_reference();
create trigger active_ward_invite before insert or update of ward_id on public.account_invitation_attempts for each row execute function account_role_private.guard_active_ward_reference();
create or replace function public.list_wards()
returns table(ward_id uuid, ward_name text, stake_name text)
language sql stable security definer set search_path = '' as $$
 select w.id,w.name,s.name from public.wards w join public.stakes s on s.id=w.stake_id
 where auth.uid() is not null and w.archived_at is null order by s.name,w.name;
$$;
create or replace function public.list_my_stake_wards()
returns table(ward_id uuid, ward_name text, stake_name text)
language sql stable security definer set search_path = '' as $$
 select w.id,w.name,s.name from public.wards w join public.stakes s on s.id=w.stake_id
 where w.archived_at is null and exists(select 1 from public.memberships m join public.wards own_ward on own_ward.id=m.ward_id where m.user_id=auth.uid() and m.status='verified' and own_ward.stake_id=w.stake_id)
 order by s.name,w.name,w.id;
$$;
