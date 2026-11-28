-- Artisan Krew · kawalan akses ikut peranan (dikuatkuasakan di pangkalan data)
--   Pemilik / Area Manager / Akaun : semua data
--   Supervisor (SV, role 'oic')    : data penuh staf outlet sendiri
--   Assistant SV (role 'supervisor'): data staf outlet sendiri HANYA jika diberi kebenaran oleh SV (krew_state 'grants')
--   Staf                           : data sendiri sahaja; rakan sekerja hanya nama, jawatan, outlet, syif & hari rehat
-- Semua bacaan/tulisan melalui fungsi krew_get_state / krew_put / krew_get_imgs / krew_put_img.

-- 1. Tutup akses terus ke jadual
drop policy if exists krew_state_rw on public.krew_state;
drop policy if exists krew_imgs_rw  on public.krew_imgs;
revoke all on public.krew_state, public.krew_imgs from anon, authenticated;

-- 2. Isyarat perubahan (untuk kemas kini masa nyata tanpa membocorkan data)
create table if not exists public.krew_ping (key text primary key, at timestamptz not null default now());
alter table public.krew_ping enable row level security;
drop policy if exists krew_ping_r on public.krew_ping;
create policy krew_ping_r on public.krew_ping for select to authenticated using (public.krew_is_member());
grant select on public.krew_ping to authenticated;
do $$ begin begin alter publication supabase_realtime add table public.krew_ping; exception when duplicate_object then null; end; end $$;
do $$ begin begin alter publication supabase_realtime drop table public.krew_state; exception when others then null; end;
             begin alter publication supabase_realtime drop table public.krew_imgs;  exception when others then null; end; end $$;

create or replace function public.krew_ping_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.krew_ping(key, at) values (case when tg_table_name = 'krew_imgs' then 'imgs' else new.key end, now())
    on conflict (key) do update set at = excluded.at;
  return new;
end $$;
drop trigger if exists krew_state_ping on public.krew_state;
drop trigger if exists krew_imgs_ping  on public.krew_imgs;
create trigger krew_state_ping after insert or update on public.krew_state for each row execute function public.krew_ping_trg();
create trigger krew_imgs_ping  after insert or update on public.krew_imgs  for each row execute function public.krew_ping_trg();

-- 3. Siapa yang sedang log masuk
create or replace function public.krew_ctx(out emp_id text, out role text, out outlet text, out mgmt boolean, out team boolean)
language plpgsql stable security definer set search_path = public as $$
declare e jsonb;
begin
  select m.emp_id into emp_id from public.krew_members m where m.user_id = auth.uid();
  if emp_id is null then return; end if;
  select x into e from public.krew_state s, jsonb_array_elements(s.value) x where s.key = 'employees' and x->>'id' = emp_id limit 1;
  role := e->>'role'; outlet := e->>'outlet';
  -- persediaan pertama: pemilik sudah berdaftar tetapi rekod pekerjanya belum disimpan
  if e is null and (select count(*) from public.krew_members) = 1 then role := 'owner'; end if;
  mgmt := role in ('owner','manager','accountant');
  team := role = 'oic' or (role = 'supervisor' and exists (
            select 1 from public.krew_state g where g.key = 'grants' and coalesce((g.value -> emp_id ->> 'on')::boolean, false)));
end $$;

-- Pekerja yang datanya boleh dilihat penuh
create or replace function public.krew_vis() returns text[]
language plpgsql stable security definer set search_path = public as $$
declare c record; ids text[];
begin
  select * into c from public.krew_ctx();
  if c.emp_id is null then return array[]::text[]; end if;
  if c.mgmt then
    select coalesce(array_agg(x->>'id'), array[]::text[]) into ids from public.krew_state s, jsonb_array_elements(s.value) x where s.key = 'employees';
  elsif c.team then
    select coalesce(array_agg(x->>'id'), array[]::text[]) into ids from public.krew_state s, jsonb_array_elements(s.value) x
     where s.key = 'employees' and x->>'outlet' = c.outlet and (x->>'role' in ('staff','supervisor') or x->>'id' = c.emp_id);
  end if;
  return array(select distinct unnest(coalesce(ids, array[]::text[]) || c.emp_id));
end $$;

-- 4. Baca data (ditapis ikut peranan)
create or replace function public.krew_get_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c record; vis text[]; out jsonb := '{}'; r record; v jsonb;
begin
  select * into c from public.krew_ctx();
  if c.emp_id is null then raise exception 'Bukan ahli Artisan Krew'; end if;
  if c.mgmt then
    select coalesce(jsonb_object_agg(key, value), '{}') into out from public.krew_state; return out;
  end if;
  vis := public.krew_vis();
  for r in select key, value from public.krew_state loop
    v := r.value;
    if r.key = 'fin' then continue;
    elsif r.key = 'employees' then
      select coalesce(jsonb_agg(case when x->>'id' = any(vis) then x
               else jsonb_strip_nulls(jsonb_build_object('id',x->'id','name',x->'name','pos',x->'pos','role',x->'role','outlet',x->'outlet','rest',x->'rest','shift',x->'shift','username',x->'username')) end), '[]')
        into v from jsonb_array_elements(r.value) x;
    elsif r.key in ('leaves','claims','corrections','breaks','disc') then
      select coalesce(jsonb_agg(x), '[]') into v from jsonb_array_elements(r.value) x where x->>'emp' = any(vis);
    elsif r.key = 'notifs' then
      select coalesce(jsonb_agg(x), '[]') into v from jsonb_array_elements(r.value) x where x->>'to' = c.emp_id;
    elsif r.key in ('att','roster','bal') then
      select coalesce(jsonb_object_agg(k, val), '{}') into v from jsonb_each(r.value) t(k, val) where split_part(k, '|', 1) = any(vis);
    elsif r.key = 'runs' then
      select coalesce(jsonb_agg(case when c.team and x->>'outlet' = c.outlet then x
               else jsonb_set(x, '{items}', (select coalesce(jsonb_agg(i), '[]') from jsonb_array_elements(x->'items') i where i->>'emp' = c.emp_id)) end), '[]')
        into v from jsonb_array_elements(r.value) x
       where (c.team and x->>'outlet' = c.outlet) or exists (select 1 from jsonb_array_elements(x->'items') i where i->>'emp' = c.emp_id);
    end if;
    out := out || jsonb_build_object(r.key, v);
  end loop;
  return out;
end $$;

-- 5. Tulis data (digabung: hanya bahagian dalam skop pemanggil diubah)
create or replace function public.krew_put(p_key text, p_val jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c record; vis text[]; cur jsonb; res jsonb; fld text;
begin
  select * into c from public.krew_ctx();
  if c.emp_id is null then raise exception 'Bukan ahli Artisan Krew'; end if;
  if c.mgmt then
    insert into public.krew_state(key, value, updated_at) values (p_key, p_val, now())
      on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
    return;
  end if;
  vis := public.krew_vis();
  select value into cur from public.krew_state where key = p_key;

  if p_key in ('leaves','claims','corrections','breaks','disc','notifs','memos','employees','runs') then
    cur := coalesce(cur, '[]'); fld := case p_key when 'notifs' then 'to' when 'memos' then 'by' else 'emp' end;
    if p_key = 'employees' then
      if c.role <> 'oic' then return; end if;
      -- SV: hanya staf / Assistant SV outlet sendiri (bukan rekod sendiri)
      with keep as (select x as kx from jsonb_array_elements(cur) x
                     where not (x->>'outlet' = c.outlet and x->>'role' in ('staff','supervisor') and x->>'id' <> c.emp_id)),
           add as (select x from jsonb_array_elements(p_val) x
                     where x->>'outlet' = c.outlet and x->>'role' in ('staff','supervisor') and x->>'id' <> c.emp_id
                       and not exists (select 1 from keep where kx->>'id' = x->>'id'))
      select coalesce(jsonb_agg(x), '[]') into res from (select kx as x from keep union all select x from add) u;
    elsif p_key = 'runs' then
      if not c.team then return; end if;
      with keep as (select x as kx from jsonb_array_elements(cur) x where x->>'outlet' is distinct from c.outlet),
           add as (select x from jsonb_array_elements(p_val) x where x->>'outlet' = c.outlet)
      select coalesce(jsonb_agg(x), '[]') into res from (select kx as x from keep union all select x from add) u;
    elsif p_key = 'notifs' then
      -- notifikasi sendiri boleh diubah (tanda dibaca); notifikasi baru kepada sesiapa boleh ditambah
      with keep as (select x as kx from jsonb_array_elements(cur) x where x->>'to' is distinct from c.emp_id),
           add as (select x from jsonb_array_elements(p_val) x
                    where (x->>'to' = c.emp_id or not exists (select 1 from jsonb_array_elements(cur) y where y->>'id' = x->>'id'))
                      and not exists (select 1 from keep where kx->>'id' = x->>'id'))
      select coalesce(jsonb_agg(x), '[]') into res from (select kx as x from keep union all select x from add) u;
    elsif p_key = 'memos' then
      if c.role not in ('oic','supervisor') then return; end if;
      with keep as (select x as kx from jsonb_array_elements(cur) x where x->>'by' is distinct from c.emp_id),
           add as (select x from jsonb_array_elements(p_val) x where x->>'by' = c.emp_id and not exists (select 1 from keep where kx->>'id' = x->>'id'))
      select coalesce(jsonb_agg(x), '[]') into res from (select kx as x from keep union all select x from add) u;
    else
      with keep as (select x as kx from jsonb_array_elements(cur) x where not (x->>fld = any(vis))),
           add as (select x from jsonb_array_elements(p_val) x where x->>fld = any(vis) and not exists (select 1 from keep where kx->>'id' = x->>'id'))
      select coalesce(jsonb_agg(x), '[]') into res from (select kx as x from keep union all select x from add) u;
    end if;
  elsif p_key in ('att','roster','bal') then
    cur := coalesce(cur, '{}');
    select coalesce(jsonb_object_agg(k, v), '{}') into res from (
      select k, v from jsonb_each(cur) t(k, v) where not (split_part(k, '|', 1) = any(vis))
      union all
      select k, v from jsonb_each(p_val) t(k, v) where split_part(k, '|', 1) = any(vis)) u;
  elsif p_key = 'grants' then
    if c.role <> 'oic' then return; end if;
    cur := coalesce(cur, '{}');
    select coalesce(jsonb_object_agg(k, v), '{}') into res from (
      select k, v from jsonb_each(cur) t(k, v) where not (k = any(vis) and k <> c.emp_id)
      union all
      select k, v from jsonb_each(p_val) t(k, v) where k = any(vis) and k <> c.emp_id) u;
  else
    return; -- kunci lain (outlet, kewangan, tetapan) hanya pengurusan
  end if;
  if res is distinct from cur then
    insert into public.krew_state(key, value, updated_at, updated_by) values (p_key, res, now(), auth.uid())
      on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  end if;
end $$;

-- 6. Gambar bukti: hanya yang berkaitan dengan data yang boleh dilihat
create or replace function public.krew_get_imgs() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c record; st jsonb; keys text[];
begin
  select * into c from public.krew_ctx();
  if c.emp_id is null then raise exception 'Bukan ahli Artisan Krew'; end if;
  if c.mgmt then return (select coalesce(jsonb_object_agg(key, data), '{}') from public.krew_imgs); end if;
  st := public.krew_get_state();
  select array_agg(k) into keys from (
    select x->>'img' k from jsonb_array_elements(coalesce(st->'leaves','[]')) x
    union select x->>'proof' from jsonb_array_elements(coalesce(st->'claims','[]')) x
    union select x->>'receipt' from jsonb_array_elements(coalesce(st->'claims','[]')) x) u where k is not null;
  return (select coalesce(jsonb_object_agg(key, data), '{}') from public.krew_imgs where key = any(coalesce(keys, array[]::text[])));
end $$;

create or replace function public.krew_put_img(p_key text, p_data text) returns void
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  select * into c from public.krew_ctx();
  if c.emp_id is null then raise exception 'Bukan ahli Artisan Krew'; end if;
  if c.mgmt then
    insert into public.krew_imgs(key, data) values (p_key, p_data) on conflict (key) do update set data = excluded.data;
  else
    insert into public.krew_imgs(key, data) values (p_key, p_data) on conflict (key) do nothing;  -- bukan pengurusan: tambah sahaja
  end if;
end $$;

-- 7. Kebenaran fungsi
revoke execute on function public.krew_ctx, public.krew_vis, public.krew_get_state, public.krew_put, public.krew_get_imgs, public.krew_put_img from public, anon;
grant execute on function public.krew_get_state, public.krew_put, public.krew_get_imgs, public.krew_put_img to authenticated;
-- krew_ctx & krew_vis digunakan dalaman sahaja
revoke execute on function public.krew_ctx, public.krew_vis from authenticated;

-- 8. Set semula log masuk: pengurusan untuk semua; SV untuk staf outlet sendiri
create or replace function public.krew_reset_member(p_username text) returns void
language plpgsql security definer set search_path = public as $$
declare c record; t jsonb;
begin
  select * into c from public.krew_ctx();
  select x into t from public.krew_members m, public.krew_state s, jsonb_array_elements(s.value) x
   where m.username = lower(p_username) and s.key = 'employees' and x->>'id' = m.emp_id;
  if not (c.mgmt or (c.role = 'oic' and t->>'outlet' = c.outlet and t->>'role' in ('staff','supervisor'))) then raise exception 'Tiada kebenaran'; end if;
  delete from auth.users where id = (select user_id from public.krew_members where username = lower(p_username));
  delete from public.krew_members where username = lower(p_username);
end $$;
