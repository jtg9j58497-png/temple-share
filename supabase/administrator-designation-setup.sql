-- Reference schema already deployed to the pilot project.
create schema account_role_private;
revoke all on schema account_role_private from public, anon, authenticated;
grant usage on schema account_role_private to authenticated;
create function account_role_private.my_administrator_designation()
returns jsonb language sql stable security definer set search_path = '' as $$
  with own as (
    select a.authority, a.ward_id from public.membership_administrators a
      where auth.uid() is not null and a.user_id=auth.uid()
  ), managed as (
    select distinct w.id, w.name as ward_name, s.name as stake_name
      from own a join public.wards w on w.id=a.ward_id
      join public.stakes s on s.id=w.stake_id
      where a.authority='ward_admin' and exists (
        select 1 from public.memberships m where m.user_id=auth.uid()
        and m.ward_id=w.id and m.status='verified')
  )
  select jsonb_build_object(
    'role', case when exists(select 1 from own where authority='global_admin') then 'global_admin'
      when exists(select 1 from managed) then 'ward_admin' else 'member' end,
    'verified_member', exists(select 1 from public.memberships where user_id=auth.uid() and status='verified'),
    'wards', coalesce((select jsonb_agg(jsonb_build_object('id',id,'ward_name',ward_name,'stake_name',stake_name) order by stake_name,ward_name,id) from managed),'[]'::jsonb)
  );
$$;
revoke all on function account_role_private.my_administrator_designation() from public, anon, authenticated;
grant execute on function account_role_private.my_administrator_designation() to authenticated;
create function public.my_administrator_designation()
returns jsonb language sql stable security invoker set search_path = '' as $$
  select account_role_private.my_administrator_designation();
$$;
revoke all on function public.my_administrator_designation() from public, anon, authenticated;
grant execute on function public.my_administrator_designation() to authenticated;