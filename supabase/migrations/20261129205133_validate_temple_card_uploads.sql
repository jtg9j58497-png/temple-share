-- All new card bytes must pass the upload-temple-card Edge Function.
-- Existing published cards retain their original download permissions.
alter policy temple_cards_insert_contributor on storage.objects with check (false);

create policy temple_cards_server_upload_only on storage.objects
as restrictive for insert to anon, authenticated
with check (bucket_id <> 'temple-cards');

-- Keep downloads tied to the current assignment and membership at request time.
-- Signed URLs would remain usable after an assignment was returned or revoked.
create policy temple_cards_authenticated_download_only on storage.objects
as restrictive for select to anon, authenticated
using (
    bucket_id <> 'temple-cards'
    or storage.allow_any_operation(array['object.get_authenticated', 'object.get_authenticated_info'])
);
