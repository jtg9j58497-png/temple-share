-- Fictional status must be explicitly recorded by the verified contributor.
create table temple_private.fictional_card_markers (
  card_id uuid primary key references public.shared_ordinances(id) on delete cascade,
  marked_by uuid not null references auth.users(id),
  marked_at timestamptz not null default now()
);
alter table temple_private.fictional_card_markers enable row level security;
revoke all on temple_private.fictional_card_markers from public, anon, authenticated;

create table temple_private.card_cleanup_audit (
  deleted_at timestamptz not null default now(),
  actor_id uuid not null, card_id uuid not null, ward_id uuid not null, fictional boolean not null
);
alter table temple_private.card_cleanup_audit enable row level security;
revoke all on temple_private.card_cleanup_audit from public,anon,authenticated;

create function temple_private.mark_fictional_cards(p_ids uuid[], p_marked boolean)
returns integer language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); n integer;
begin
  if actor is null or p_marked is null or p_ids is null or cardinality(p_ids) not between 1 and 100
     or array_position(p_ids,null) is not null then raise exception 'Invalid test card selection'; end if;
  perform 1 from public.shared_ordinances c where c.id=any(p_ids) order by c.id for update;
  select count(*) into n from public.shared_ordinances c where c.id=any(p_ids) and c.contributor_id=actor
    and temple_private.contributor_is_verified(actor,c.ward_id);
  if n <> (select count(distinct x) from unnest(p_ids) x) then raise exception 'Test card selection unavailable'; end if;
  if p_marked then
    insert into temple_private.fictional_card_markers(card_id,marked_by)
      select distinct x, actor from unnest(p_ids) x on conflict(card_id) do nothing;
  else delete from temple_private.fictional_card_markers where card_id=any(p_ids);
  end if;
  return n;
end; $$;

-- No private card names are exposed to an administrator unless deliberately marked fictional.
create function temple_private.list_card_cleanup()
returns table(id uuid, name text, status text, fictional boolean, own boolean, pdf_present boolean, admin_scope boolean)
language sql stable security definer set search_path='' as $$
  select c.id,c.deceased_name,c.status, m.card_id is not null,c.contributor_id=auth.uid(),
    exists(select 1 from storage.objects o where o.bucket_id='temple-cards' and o.name=c.id::text||'/card'),
    public.can_manage_membership(c.ward_id)
  from public.shared_ordinances c
  left join temple_private.fictional_card_markers m on m.card_id=c.id
  where auth.uid() is not null and (
    (c.contributor_id=auth.uid() and temple_private.contributor_is_verified(auth.uid(),c.ward_id))
    or (m.card_id is not null and public.can_manage_membership(c.ward_id))
  )
  order by c.created_at desc,c.id limit 500;
$$;

-- Atomic delete: lock selected rows; nothing outside the selection is modified
-- except dependent records of the selected cards. Storage files must have expired
-- through the existing Storage API retention job before deleting the parent.
create function temple_private.delete_card_records(p_ids uuid[], p_test boolean)
returns integer language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); ids uuid[]; n integer; exchanges uuid[]; threads uuid[]; messages uuid[];
begin
  if actor is null or p_test is null or p_ids is null or cardinality(p_ids) not between 1 and 100
    or array_position(p_ids,null) is not null then raise exception 'Invalid deletion selection'; end if;
  select array_agg(distinct x order by x) into ids from unnest(p_ids) x;
  -- Serialize cleanup with batch publication (which locks batches before cards).
  perform 1 from public.ordinance_batches b where b.ordinance_ids && ids order by b.id for update;
  perform 1 from public.shared_ordinances c where c.id=any(ids) order by c.id for update;
  select count(*) into n from public.shared_ordinances c where c.id=any(ids) and (
    (p_test and public.can_manage_membership(c.ward_id)
      and exists(select 1 from temple_private.fictional_card_markers m where m.card_id=c.id))
    or (not p_test and c.contributor_id=actor and temple_private.contributor_is_verified(actor,c.ward_id)
      and c.status in ('draft','withdrawn') and c.volunteer_id is null and c.claimed_at is null
      and c.return_held_at is null and c.return_requested_at is null and c.claim_chat_id is null
      and not exists(select 1 from temple_private.family_trade_offers o where o.card_id=c.id)
      and not exists(select 1 from public.gratitude_messages g where g.ordinance_id=c.id)
      and not exists(select 1 from temple_private.claim_chat_messages m where m.ordinance_id=c.id))
  );
  if n <> cardinality(ids) then raise exception 'Only confirmed fictional cards in your administrative area, or your unused withdrawn/draft cards, can be deleted'; end if;
  if exists(select 1 from storage.objects o where o.bucket_id='temple-cards'
    and o.name in (select x::text||'/card' from unnest(ids) x))
  then raise exception 'A selected card still has an attached PDF. Wait for the existing PDF retention cleanup before deleting it.'; end if;
  if exists(select 1 from public.shared_ordinances c where c.id=any(ids) and c.sharing_method='card'
    and (c.status not in ('reported_complete','withdrawn') or coalesce(case when c.status='reported_complete' then c.completed_at else c.withdrawn_at end,'infinity'::timestamptz)>now()-interval '72 hours'))
  then raise exception 'PDF cards must be closed for 72 hours before permanent deletion'; end if;
  -- A trade can only be removed when every linked card is selected and eligible.
  perform 1 from temple_private.family_trade_exchanges e where e.proposer_card_id=any(ids) or e.recipient_card_id=any(ids) order by e.id for update;
  if exists(select 1 from temple_private.family_trade_exchanges e
    where (e.proposer_card_id=any(ids) or e.recipient_card_id=any(ids))
      and not (e.proposer_card_id=any(ids) and e.recipient_card_id=any(ids)))
  then raise exception 'Select both explicitly marked fictional cards in every linked trade'; end if;
  select coalesce(array_agg(e.id),'{}') into exchanges from temple_private.family_trade_exchanges e
    where e.proposer_card_id=any(ids) and e.recipient_card_id=any(ids);
  select coalesce(array_agg(distinct c.claim_chat_id) filter(where c.claim_chat_id is not null),'{}') into threads
    from public.shared_ordinances c where c.id=any(ids);
  select coalesce(array_agg(m.id),'{}') into messages from (
    select id from temple_private.claim_chat_messages where ordinance_id=any(ids)
    union select id from public.gratitude_messages where ordinance_id=any(ids)
  ) m;
  -- Reject partial unpublished batches rather than silently alter a pending upload.
  if exists(select 1 from public.ordinance_batches b where b.ordinance_ids && ids
    and exists(select 1 from public.shared_ordinances c where c.id=any(b.ordinance_ids) and not c.id=any(ids) and c.published_at is null))
  then raise exception 'Select the entire unfinished submission'; end if;
  if exists(select 1 from public.ordinance_batches b where b.ordinance_ids && ids
    and jsonb_array_length(b.submission_payload) <> cardinality(b.ordinance_ids))
  then raise exception 'Submission history requires manual review'; end if;
  -- Remove selected names from batch payloads but keep the original submission key
  -- so a delayed retry cannot recreate a deleted submission.
  update public.ordinance_batches b set
    submission_payload=(select coalesce(jsonb_agg(b.submission_payload->(u.ord::int-1) order by u.ord),'[]'::jsonb)
      from unnest(b.ordinance_ids) with ordinality u(item,ord) where not u.item=any(ids)),
    ordinance_ids=(select coalesce(array_agg(u.item order by u.ord),'{}'::uuid[])
      from unnest(b.ordinance_ids) with ordinality u(item,ord) where not u.item=any(ids))
  where b.ordinance_ids && ids;
  delete from temple_private.phone_alert_deliveries d where d.entity_id=any(ids||exchanges) or d.thread_id=any(threads||exchanges) or d.message_id=any(messages);
  delete from temple_private.chat_message_reads r where r.message_id=any(messages) or r.claim_id=any(threads||exchanges);
  delete from public.gratitude_messages g where g.ordinance_id=any(ids);
  delete from temple_private.family_trade_exchanges e where e.id=any(exchanges);
  delete from temple_private.family_trade_offers o where o.card_id=any(ids);
  update public.card_archive_preferences a set
    ordinance_ids=array(select x from unnest(a.ordinance_ids) x where not x=any(ids)),
    exchange_ids=array(select x from unnest(a.exchange_ids) x where not x=any(exchanges))
    where a.ordinance_ids && ids or a.exchange_ids && exchanges;
  -- Record only opaque identifiers and the actor, not names or chat contents.
  insert into temple_private.card_cleanup_audit(actor_id,card_id,ward_id,fictional)
    select actor,c.id,c.ward_id,p_test
    from public.shared_ordinances c where c.id=any(ids);
  delete from public.shared_ordinances c where c.id=any(ids);
  get diagnostics n=row_count;
  return n;
end; $$;

create function public.mark_fictional_cards(p_ids uuid[],p_marked boolean) returns integer
language sql security invoker set search_path='' as $$select temple_private.mark_fictional_cards(p_ids,p_marked)$$;
create function public.list_card_cleanup() returns table(id uuid,name text,status text,fictional boolean,own boolean,pdf_present boolean,admin_scope boolean)
language sql stable security invoker set search_path='' as $$select * from temple_private.list_card_cleanup()$$;
create function public.delete_card_records(p_ids uuid[],p_test boolean) returns integer
language sql security invoker set search_path='' as $$select temple_private.delete_card_records(p_ids,p_test)$$;
revoke all on function temple_private.mark_fictional_cards(uuid[],boolean),temple_private.list_card_cleanup(),temple_private.delete_card_records(uuid[],boolean),
 public.mark_fictional_cards(uuid[],boolean),public.list_card_cleanup(),public.delete_card_records(uuid[],boolean) from public,anon,authenticated;
grant execute on function temple_private.mark_fictional_cards(uuid[],boolean),temple_private.list_card_cleanup(),temple_private.delete_card_records(uuid[],boolean),
 public.mark_fictional_cards(uuid[],boolean),public.list_card_cleanup(),public.delete_card_records(uuid[],boolean) to authenticated;
