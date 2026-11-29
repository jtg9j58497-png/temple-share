-- Direct Storage responses can remain cached for a still-valid access token.
-- Authorize each new download before the Edge Function reads the private object.
create function public.can_download_temple_card(p_ordinance_id uuid)
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
    select exists (
        select 1
        from public.shared_ordinances o
        where o.id = p_ordinance_id
          and o.sharing_method = 'card'
          and o.status in ('draft', 'available', 'ready_to_perform', 'return_pending')
          and (
              (
                  o.contributor_id = (select auth.uid())
                  and temple_private.contributor_is_verified((select auth.uid()), o.ward_id)
              ) or (
                  o.volunteer_id = (select auth.uid())
                  and o.return_held_at is null
                  and public.can_access_sharing_scope(o.ward_id, o.sharing_scope)
              )
          )
    );
$$;

revoke execute on function public.can_download_temple_card(uuid) from public, anon;
grant execute on function public.can_download_temple_card(uuid) to authenticated;

alter policy temple_cards_authenticated_download_only on storage.objects
using (bucket_id <> 'temple-cards');
