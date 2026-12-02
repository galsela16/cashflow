begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('household-receipts','household-receipts',false,5242880,array['image/jpeg','image/png','image/webp'])
 on conflict(id) do nothing;
create policy household_receipt_read on storage.objects for select to authenticated using(
 bucket_id='household-receipts' and exists(select 1 from public.cf_household_entries e
 where e.id::text=(storage.foldername(name))[1]));
create policy household_receipt_upload on storage.objects for insert to authenticated with check(
 bucket_id='household-receipts' and exists(select 1 from public.cf_household_entries e
 where e.id::text=(storage.foldername(name))[1] and e.created_by=auth.uid()));
create policy household_receipt_delete on storage.objects for delete to authenticated using(
 bucket_id='household-receipts' and owner_id=auth.uid()::text);
commit;
