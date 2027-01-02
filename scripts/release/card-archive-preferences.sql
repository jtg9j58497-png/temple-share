-- Account-private presentation preferences only; no ordinance or trade mutations.
create table public.card_archive_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  ordinance_ids uuid[] not null default '{}',
  exchange_ids uuid[] not null default '{}',
  constraint card_archive_pref_limits check (
    cardinality(ordinance_ids) <= 5000 and cardinality(exchange_ids) <= 5000
    and array_position(ordinance_ids, null) is null
    and array_position(exchange_ids, null) is null
  )
);
alter table public.card_archive_preferences enable row level security;
revoke all on table public.card_archive_preferences from public, anon, authenticated;
grant select, insert, update on public.card_archive_preferences to authenticated;
create policy archive_read_own on public.card_archive_preferences for select to authenticated
  using ((select auth.uid()) = user_id);
create policy archive_insert_own on public.card_archive_preferences for insert to authenticated
  with check ((select auth.uid()) = user_id);
create policy archive_update_own on public.card_archive_preferences for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
-- Atomic changes so two devices do not overwrite each other's preferences.
-- The IDs are opaque display preferences; access to card content is still governed by existing RLS/RPCs.
create function public.set_card_archive_preference(p_kind text, p_item uuid, p_archive boolean)
returns void language plpgsql security invoker set search_path = '' as $$
declare owner_id uuid := auth.uid();
begin
  if owner_id is null or p_kind is null or p_kind not in ('ordinance','exchange') or p_item is null or p_archive is null then
    raise exception 'Invalid archive preference' using errcode = '22023';
  end if;
  insert into public.card_archive_preferences (user_id) values (owner_id)
    on conflict (user_id) do nothing;
  if p_kind = 'ordinance' then
    update public.card_archive_preferences set ordinance_ids =
      case when p_archive then array_append(array_remove(ordinance_ids, p_item), p_item)
           else array_remove(ordinance_ids, p_item) end where user_id = owner_id;
  else
    update public.card_archive_preferences set exchange_ids =
      case when p_archive then array_append(array_remove(exchange_ids, p_item), p_item)
           else array_remove(exchange_ids, p_item) end where user_id = owner_id;
  end if;
end;
$$;
revoke all on function public.set_card_archive_preference(text, uuid, boolean) from public, anon, authenticated;
grant execute on function public.set_card_archive_preference(text, uuid, boolean) to authenticated;
