-- Artisan Krew · simpanan dokumen cawangan (Supabase Storage, bucket peribadi "krew-docs")
-- Laluan fail: outlets/<id outlet>/<kod dokumen>-<masa>.<ext>
-- Baca & tulis: Pemilik / Area Manager / Akaun. Baca sahaja: SV (role 'oic') untuk outlet sendiri.

insert into storage.buckets (id, name, public, file_size_limit)
values ('krew-docs', 'krew-docs', false, 10485760)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

create or replace function public.krew_doc_ok(p_path text, p_write boolean) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c record;
begin
  select * into c from public.krew_ctx();
  if c.emp_id is null then return false; end if;
  if c.mgmt then return true; end if;
  return not p_write and c.role = 'oic' and split_part(p_path, '/', 1) = 'outlets' and split_part(p_path, '/', 2) = c.outlet;
end $$;
revoke execute on function public.krew_doc_ok from public, anon;
grant execute on function public.krew_doc_ok to authenticated;

drop policy if exists krew_docs_read   on storage.objects;
drop policy if exists krew_docs_insert on storage.objects;
drop policy if exists krew_docs_update on storage.objects;
drop policy if exists krew_docs_delete on storage.objects;
create policy krew_docs_read   on storage.objects for select to authenticated using (bucket_id = 'krew-docs' and public.krew_doc_ok(name, false));
create policy krew_docs_insert on storage.objects for insert to authenticated with check (bucket_id = 'krew-docs' and public.krew_doc_ok(name, true));
create policy krew_docs_update on storage.objects for update to authenticated using (bucket_id = 'krew-docs' and public.krew_doc_ok(name, true));
create policy krew_docs_delete on storage.objects for delete to authenticated using (bucket_id = 'krew-docs' and public.krew_doc_ok(name, true));
