-- Artisan People (AP) v2.0 · jadual dalam projek Supabase bersama ("order-hub").
-- Semua jadual berawalan ap_ — terasing daripada Order Hub, KPI Hub dan Artisan Krew lama (krew_*).
-- Jalankan SEKALI dalam Supabase → SQL Editor. Selamat dijalankan semula.
--
-- Akses (dikuatkuasakan di pangkalan data):
--   App Pejabat & Supervisor : baca semua data; tulis ikut kebenaran peranan
--     (pengguna & peranan = 'manage_users', kadar gaji = 'formula', pemangku = tahap 3 ke atas)
--   App Staf                 : data sendiri sahaja (profil, kehadiran, cuti, gaji); rakan sekerja hanya nama, jawatan, outlet & roster.
--                              Tulis: mohon cuti (status menunggu sahaja), sijil MC, maklumat hubungan & dokumen sendiri.

create table if not exists public.ap_state (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid()
);
create table if not exists public.ap_imgs (
  key        text primary key,
  data       text not null,
  owner_emp  text,
  created_at timestamptz not null default now()
);
create table if not exists public.ap_members (
  username   text primary key,
  user_id    uuid unique references auth.users(id) on delete cascade,
  uid        text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.ap_ping (key text primary key, at timestamptz not null default now());

alter table public.ap_state   enable row level security;
alter table public.ap_imgs    enable row level security;
alter table public.ap_members enable row level security;
alter table public.ap_ping    enable row level security;
revoke all on public.ap_state, public.ap_imgs, public.ap_members, public.ap_ping from anon, authenticated;

drop policy if exists ap_members_self on public.ap_members;
create policy ap_members_self on public.ap_members for select to authenticated using (user_id = auth.uid());
grant select on public.ap_members to authenticated;

create or replace function public.ap_is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ap_members where user_id = auth.uid());
$$;
drop policy if exists ap_ping_r on public.ap_ping;
create policy ap_ping_r on public.ap_ping for select to authenticated using (public.ap_is_member());
grant select on public.ap_ping to authenticated;
do $$ begin begin alter publication supabase_realtime add table public.ap_ping; exception when duplicate_object then null; end; end $$;

create or replace function public.ap_ping_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.ap_ping(key, at) values (case when tg_table_name = 'ap_imgs' then 'imgs' else coalesce(new.key, old.key) end, now())
    on conflict (key) do update set at = excluded.at;
  return null;
end $$;
drop trigger if exists ap_state_ping on public.ap_state;
drop trigger if exists ap_imgs_ping  on public.ap_imgs;
create trigger ap_state_ping after insert or update on public.ap_state for each row execute function public.ap_ping_trg();
create trigger ap_imgs_ping  after insert or update on public.ap_imgs  for each row execute function public.ap_ping_trg();

-- Siapa yang sedang log masuk (ikut senarai pengguna, peranan & pemangku dalam ap_state)
create or replace function public.ap_ctx(out uid text, out emp text, out app text, out lvl int, out perms jsonb)
language plpgsql stable security definer set search_path = public as $$
declare u jsonb; rk text; r jsonb; ak text;
begin
  select m.uid into uid from public.ap_members m where m.user_id = auth.uid();
  if uid is null then return; end if;
  select x into u from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'users' and x->>'id' = uid limit 1;
  if u is null then
    -- persediaan pertama: pemilik sudah berdaftar tetapi senarai pengguna belum disimpan
    if (select count(*) from public.ap_members) = 1 then app := 'office'; lvl := 5; perms := '["manage_users","formula","view_all"]'; end if;
    return;
  end if;
  rk := u->>'role'; emp := u->>'emp';
  select a->>'role' into ak from public.ap_state s, jsonb_array_elements(s.value) a
   where s.key = 'acting' and a->>'user' = uid and a->>'from' <= to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD')
     and a->>'to' >= to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD') limit 1;
  if ak is not null then rk := ak; end if;
  select value -> rk into r from public.ap_state where key = 'roles';
  if r is null and (select count(*) from public.ap_members) = 1 then app := 'office'; lvl := 5; perms := '["manage_users","formula","view_all"]'; return; end if;
  app := coalesce(r->>'app', 'staff'); lvl := coalesce((r->>'lvl')::int, 1); perms := coalesce(r->'p', '[]'::jsonb);
end $$;

create or replace function public.ap_full() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce((select app in ('office','sv') from public.ap_ctx()), false); $$;

create or replace function public.ap_can_write(p_key text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c record;
begin
  select * into c from public.ap_ctx();
  if c.uid is null or coalesce(c.app, 'staff') = 'staff' then return false; end if;
  if p_key in ('users','roles','company') then return c.perms ? 'manage_users'; end if;
  if p_key in ('rates','items') then return c.perms ? 'formula'; end if;
  if p_key = 'acting' then return c.lvl >= 3; end if;
  return true;
end $$;

create or replace function public.ap_is_empty() returns boolean
language sql stable security definer set search_path = public as $$ select not exists (select 1 from public.ap_members); $$;

create or replace function public.ap_lookup(p text) returns text
language sql stable security definer set search_path = public as $$
  select lower(x->>'user') from public.ap_state s, jsonb_array_elements(s.value) x
   where s.key = 'users' and lower(x->>'user') = lower(split_part(trim(p), '@', 1)) limit 1;
$$;

create or replace function public.ap_claim_owner(p_username text, p_uid text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Belum log masuk'; end if;
  if exists (select 1 from public.ap_members) then raise exception 'Sistem sudah ada pemilik'; end if;
  insert into public.ap_members(username, user_id, uid) values (lower(p_username), auth.uid(), p_uid);
end $$;

create or replace function public.ap_claim_member(p_username text) returns text
language plpgsql security definer set search_path = public as $$
declare u jsonb;
begin
  if auth.uid() is null then raise exception 'Belum log masuk'; end if;
  select x into u from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'users' and lower(x->>'user') = lower(p_username) limit 1;
  if u is null then raise exception 'Nama pengguna tiada dalam senarai pengguna'; end if;
  insert into public.ap_members(username, user_id, uid) values (lower(p_username), auth.uid(), u->>'id') on conflict (username) do nothing;
  if not exists (select 1 from public.ap_members where username = lower(p_username) and user_id = auth.uid()) then raise exception 'Nama pengguna ini sudah didaftarkan'; end if;
  return u->>'id';
end $$;

create or replace function public.ap_reset_member(p_username text) returns void
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  select * into c from public.ap_ctx();
  if not coalesce(c.perms ? 'manage_users', false) then raise exception 'Tiada kebenaran'; end if;
  delete from auth.users where id = (select user_id from public.ap_members where username = lower(p_username) and user_id <> auth.uid());
  delete from public.ap_members where username = lower(p_username) and user_id <> auth.uid();
end $$;

-- Baca data (staf: ditapis)
create or replace function public.ap_get_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c record; o jsonb := '{}'; r record; v jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli Artisan People'; end if;
  if c.app in ('office','sv') then select coalesce(jsonb_object_agg(key, value), '{}') into o from public.ap_state; return o; end if;
  for r in select key, value from public.ap_state loop
    v := r.value;
    if r.key = 'employees' then
      select coalesce(jsonb_agg(case when x->>'id' = c.emp then x else jsonb_build_object('id', x->'id', 'sys', x->'sys', 'pos', x->'pos', 'hist', x->'hist', 'start', x->'start', 'active', x->'active', 'no', x->'no', 'gender', x->'gender') end), '[]') into v from jsonb_array_elements(r.value) x;
    elsif r.key in ('att','pay') then
      select coalesce(jsonb_object_agg(p.key, case when p.value ? coalesce(c.emp, '') then jsonb_build_object(c.emp, p.value -> c.emp) else '{}'::jsonb end), '{}') into v from jsonb_each(r.value) p;
    elsif r.key = 'leaves' then
      select coalesce(jsonb_agg(x), '[]') into v from jsonb_array_elements(r.value) x where x->>'emp' = c.emp;
    elsif r.key = 'users' then
      select coalesce(jsonb_agg(jsonb_build_object('id', x->'id', 'name', x->'name', 'user', case when x->>'id' = c.uid then x->'user' else null end, 'role', x->'role', 'emp', x->'emp', 'outlets', x->'outlets')), '[]') into v from jsonb_array_elements(r.value) x;
    elsif r.key in ('transfers','log') then v := '[]';
    elsif r.key = 'notes' then v := '{}';
    end if;
    o := o || jsonb_build_object(r.key, v);
  end loop;
  return o;
end $$;

-- Tulis (pejabat & supervisor)
create or replace function public.ap_put(p_key text, p_val jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.ap_can_write(p_key) then raise exception 'Tiada kebenaran mengubah %', p_key; end if;
  insert into public.ap_state(key, value, updated_at, updated_by) values (p_key, p_val, now(), auth.uid())
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
end $$;

create or replace function public.ap_set(p_key text, p_path text[], p_val jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v jsonb; i int;
begin
  if not public.ap_can_write(p_key) then raise exception 'Tiada kebenaran mengubah %', p_key; end if;
  select value into v from public.ap_state where key = p_key for update;
  v := coalesce(v, '{}'::jsonb);
  if p_val is null then v := v #- p_path;
  else
    for i in 1 .. coalesce(array_length(p_path, 1), 0) - 1 loop
      if jsonb_typeof(v #> p_path[1:i]) is distinct from 'object' then v := jsonb_set(v, p_path[1:i], '{}'::jsonb, true); end if;
    end loop;
    v := jsonb_set(v, p_path, p_val, true);
  end if;
  insert into public.ap_state(key, value, updated_at, updated_by) values (p_key, v, now(), auth.uid())
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
end $$;

-- Tambah / kemas kini satu rekod dalam senarai (ikut id). Staf: cuti & profil sendiri sahaja.
create or replace function public.ap_upsert(p_key text, p_item jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c record; v jsonb; cur jsonb; it jsonb := p_item; k text;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  select value into v from public.ap_state where key = p_key for update;
  v := coalesce(v, '[]'::jsonb);
  select x into cur from jsonb_array_elements(v) x where x->>'id' = p_item->>'id' limit 1;
  if not public.ap_can_write(p_key) then
    if c.emp is null then raise exception 'Tiada kebenaran'; end if;
    if p_key = 'leaves' then
      if p_item->>'emp' is distinct from c.emp then raise exception 'Tiada kebenaran'; end if;
      if cur is null then it := p_item || jsonb_build_object('status', 'pending', 'steps', '[]'::jsonb);
      else it := cur || jsonb_strip_nulls(jsonb_build_object('img', p_item->'img', 'seen', p_item->'seen')); end if;
    elsif p_key = 'employees' then
      if cur is null or p_item->>'id' is distinct from c.emp then raise exception 'Tiada kebenaran'; end if;
      it := cur;
      foreach k in array array['phone','email','addr','kin','kinPhone','kinPhone2','kinRel','kinAddr','docs'] loop
        if p_item ? k then it := it || jsonb_build_object(k, p_item->k); end if;
      end loop;
    else raise exception 'Tiada kebenaran mengubah %', p_key; end if;
  end if;
  select coalesce(jsonb_agg(case when x->>'id' = it->>'id' then it else x end), '[]') into v from jsonb_array_elements(v) x;
  if cur is null then v := v || jsonb_build_array(it); end if;
  insert into public.ap_state(key, value, updated_at, updated_by) values (p_key, v, now(), auth.uid())
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
end $$;

create or replace function public.ap_remove(p_key text, p_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.ap_can_write(p_key) then raise exception 'Tiada kebenaran mengubah %', p_key; end if;
  update public.ap_state set value = coalesce((select jsonb_agg(x) from jsonb_array_elements(value) x where x->>'id' is distinct from p_id), '[]'), updated_at = now(), updated_by = auth.uid() where key = p_key;
end $$;

create or replace function public.ap_log_add(p_items jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.ap_is_member() then raise exception 'Bukan ahli'; end if;
  select value into v from public.ap_state where key = 'log' for update;
  select coalesce(jsonb_agg(x order by n), '[]') into v from (select x, n from jsonb_array_elements(p_items || coalesce(v, '[]'::jsonb)) with ordinality t(x, n) order by n limit 300) q;
  insert into public.ap_state(key, value) values ('log', v) on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
end $$;

-- Gambar (MC, dokumen)
create or replace function public.ap_get_imgs() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c record; o jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if c.app in ('office','sv') then select coalesce(jsonb_object_agg(key, data), '{}') into o from public.ap_imgs; return o; end if;
  select coalesce(jsonb_object_agg(key, data), '{}') into o from public.ap_imgs
   where owner_emp = c.emp or key like 'doc\_emp\_' || c.emp || '\_%'
      or key in (select x->>'img' from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'leaves' and x->>'emp' = c.emp);
  return o;
end $$;

create or replace function public.ap_put_img(p_key text, p_data text) returns void
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if c.app not in ('office','sv') and not (p_key like 'lv%' or p_key like 'doc\_emp\_' || c.emp || '\_%') then raise exception 'Tiada kebenaran'; end if;
  if c.app not in ('office','sv') and exists (select 1 from public.ap_imgs where key = p_key and owner_emp is distinct from c.emp and key not like 'doc\_emp\_' || c.emp || '\_%') then raise exception 'Tiada kebenaran'; end if;
  insert into public.ap_imgs(key, data, owner_emp) values (p_key, p_data, case when c.app in ('office','sv') then null else c.emp end)
    on conflict (key) do update set data = excluded.data;
end $$;

revoke execute on function public.ap_ctx, public.ap_full, public.ap_can_write, public.ap_is_member, public.ap_claim_owner, public.ap_claim_member, public.ap_reset_member,
  public.ap_get_state, public.ap_put, public.ap_set, public.ap_upsert, public.ap_remove, public.ap_log_add, public.ap_get_imgs, public.ap_put_img from public, anon;
grant execute on function public.ap_is_member, public.ap_claim_owner, public.ap_claim_member, public.ap_reset_member,
  public.ap_get_state, public.ap_put, public.ap_set, public.ap_upsert, public.ap_remove, public.ap_log_add, public.ap_get_imgs, public.ap_put_img to authenticated;
grant execute on function public.ap_is_empty, public.ap_lookup to anon, authenticated;
