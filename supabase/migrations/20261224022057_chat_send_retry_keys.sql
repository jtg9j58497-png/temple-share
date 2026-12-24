-- Keep retry identifiers private and delete them with their messages.
create table temple_private.chat_send_keys (
  sender_id uuid not null,
  request_id uuid not null,
  chat_id uuid references temple_private.claim_chat_messages(id) on delete cascade,
  thanks_id uuid references public.gratitude_messages(id) on delete cascade,
  primary key (sender_id, request_id),
  check (num_nonnulls(chat_id,thanks_id)=1)
);
alter table temple_private.chat_send_keys enable row level security;
revoke all on temple_private.chat_send_keys from public, anon, authenticated;
create index on temple_private.chat_send_keys(chat_id);
create index on temple_private.chat_send_keys(thanks_id);

create function temple_private.send_claim_chat_once(p_ordinance_id uuid, p_claim_id uuid, p_message text, p_is_gratitude boolean, p_request_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  sender uuid := auth.uid();
  sent uuid;
  thread jsonb;
begin
  if sender is null or p_request_id is null or p_is_gratitude is null then
    raise exception 'Invalid message request';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(sender::text || p_request_id::text,0));
  select coalesce(chat_id,thanks_id) into sent from temple_private.chat_send_keys
    where sender_id=sender and request_id=p_request_id;
  if found then
    thread := public.get_claim_chat(p_ordinance_id);
    if p_claim_id is null or thread->>'claim_id' is distinct from p_claim_id::text or not exists (
      select from jsonb_array_elements(thread->'messages') m
      where m->>'id'=sent::text and m->>'mine'='true' and m->>'message'=btrim(p_message)
      and (m->>'is_gratitude')::boolean=p_is_gratitude
    ) then raise exception 'Message request no longer matches'; end if;
    return sent;
  end if;
  sent := public.send_claim_chat(p_ordinance_id,p_claim_id,p_message,p_is_gratitude);
  insert into temple_private.chat_send_keys values
    (sender,p_request_id,case when not p_is_gratitude then sent end,case when p_is_gratitude then sent end);
  return sent;
end $$;
create function public.send_claim_chat_once(p_ordinance_id uuid, p_claim_id uuid, p_message text, p_is_gratitude boolean, p_request_id uuid)
returns uuid language sql security invoker set search_path = '' as $$
  select temple_private.send_claim_chat_once($1,$2,$3,$4,$5);
$$;
revoke all on function temple_private.send_claim_chat_once(uuid,uuid,text,boolean,uuid), public.send_claim_chat_once(uuid,uuid,text,boolean,uuid) from public,anon;
grant execute on function temple_private.send_claim_chat_once(uuid,uuid,text,boolean,uuid), public.send_claim_chat_once(uuid,uuid,text,boolean,uuid) to authenticated;
notify pgrst, 'reload schema';