-- Reference schema for the deployed account invitation service. Already applied to the pilot project.
create table public.account_invitation_attempts (
  id uuid primary key default gen_random_uuid(),
  inviter_id uuid not null,
  ward_id uuid not null,
  recipient_hash text not null check (recipient_hash ~ '^[0-9a-f]{64}$'),
  attempted_at timestamptz not null default now(),
  outcome text not null default 'attempted' check (outcome in ('attempted','sent','failed'))
);
alter table public.account_invitation_attempts enable row level security;
revoke all on public.account_invitation_attempts from public, anon, authenticated;
grant select, insert, update on public.account_invitation_attempts to service_role;
create index account_invitation_attempts_time_idx on public.account_invitation_attempts (attempted_at);
create index account_invitation_attempts_inviter_idx on public.account_invitation_attempts (inviter_id, attempted_at);
create index account_invitation_attempts_recipient_idx on public.account_invitation_attempts (recipient_hash, attempted_at);
create function public.reserve_account_invitation(p_inviter_id uuid, p_ward_id uuid, p_recipient_hash text)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare v_id uuid;
begin
  -- Serialize the small pilot invitation quota across all administrators.
  perform pg_catalog.pg_advisory_xact_lock(731635102);
  if (select count(*) from public.account_invitation_attempts where attempted_at > now() - interval '1 hour') >= 30
    or (select count(*) from public.account_invitation_attempts where inviter_id = p_inviter_id and attempted_at > now() - interval '1 hour') >= 5
    or exists (select 1 from public.account_invitation_attempts where recipient_hash = p_recipient_hash and attempted_at > now() - interval '10 minutes')
  then raise exception 'invitation_limit'; end if;
  insert into public.account_invitation_attempts(inviter_id,ward_id,recipient_hash)
  values (p_inviter_id,p_ward_id,p_recipient_hash) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.reserve_account_invitation(uuid,uuid,text) from public, anon, authenticated;
grant execute on function public.reserve_account_invitation(uuid,uuid,text) to service_role;