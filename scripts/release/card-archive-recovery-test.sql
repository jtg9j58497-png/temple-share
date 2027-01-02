do $test$
declare ids uuid[]; item uuid := gen_random_uuid(); affected integer;
begin
  select array(select id from auth.users order by id limit 2) into ids;
  if cardinality(ids) <> 2 then raise exception 'Need two fictional recovery identities'; end if;
  if has_table_privilege('anon','public.card_archive_preferences','SELECT') or has_function_privilege('anon','public.set_card_archive_preference(text,uuid,boolean)','EXECUTE') then raise exception 'Anonymous permission leak'; end if;
  begin
    perform set_config('request.jwt.claim.sub', ids[1]::text, true);
    set local role authenticated;
    perform public.set_card_archive_preference('ordinance',item,true);
    perform public.set_card_archive_preference('ordinance',item,true);
    if not exists(select 1 from public.card_archive_preferences where user_id=ids[1] and ordinance_ids = array[item]) then raise exception 'Archive or idempotency failed'; end if;
    perform public.set_card_archive_preference('exchange',item,true);
    if not exists(select 1 from public.card_archive_preferences where user_id=ids[1] and exchange_ids = array[item]) then raise exception 'Trade archive failed'; end if;
    perform set_config('request.jwt.claim.sub', ids[2]::text, true);
    if exists(select 1 from public.card_archive_preferences where user_id=ids[1]) then raise exception 'Cross-account read'; end if;
    update public.card_archive_preferences set ordinance_ids='{}' where user_id=ids[1]; get diagnostics affected = row_count;
    if affected<>0 then raise exception 'Cross-account write'; end if;
    begin
      insert into public.card_archive_preferences(user_id) values(ids[1]);
      raise exception 'Cross-account insert';
    exception when insufficient_privilege then null; end;
    perform public.set_card_archive_preference('ordinance',item,true);
    if not exists(select 1 from public.card_archive_preferences where user_id=ids[2] and ordinance_ids=array[item]) then raise exception 'Second account failed'; end if;
    perform set_config('request.jwt.claim.sub', ids[1]::text, true);
    perform public.set_card_archive_preference('ordinance',item,false);
    if not exists(select 1 from public.card_archive_preferences where user_id=ids[1] and ordinance_ids='{}'::uuid[] and exchange_ids=array[item]) then raise exception 'Restore failed'; end if;
    perform public.set_card_archive_preference('exchange',item,false);
    if not exists(select 1 from public.card_archive_preferences where user_id=ids[1] and exchange_ids='{}'::uuid[]) then raise exception 'Trade restore failed'; end if;
    raise exception 'rollback_archive_rehearsal' using errcode='P0004';
  exception when sqlstate 'P0004' then null; end;
  reset role;
end $test$;