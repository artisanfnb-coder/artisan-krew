-- Artisan Krew (AK) v2.1 · jadual dalam projek Supabase bersama ("order-hub").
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
  if c.uid is null then raise exception 'Bukan ahli Artisan Krew'; end if;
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
      foreach k in array array['full','ic','gender','nat','dob','marital','homePhone','start','phone','email','addr','kin','kinPhone','kinPhone2','kinRel','kinAddr','docs'] loop
        if p_item ? k then it := it || jsonb_build_object(k, p_item->k); end if;
      end loop;
      -- Akaun bank: isian pertama sahaja terus disimpan; tukar akaun sedia ada melalui bankPending (disahkan manager)
      if coalesce(cur->>'bank', '') = '' and coalesce(cur->>'acc', '') = '' then
        foreach k in array array['bank','acc','bankHolder'] loop
          if p_item ? k then it := it || jsonb_build_object(k, p_item->k); end if;
        end loop;
      end if;
      if jsonb_typeof(p_item->'bankPending') = 'object' then
        it := it || jsonb_build_object('bankPending', jsonb_build_object('bank', p_item->'bankPending'->'bank', 'acc', p_item->'bankPending'->'acc',
          'bankHolder', p_item->'bankPending'->'bankHolder', 'by', p_item->'bankPending'->'by', 'at', p_item->'bankPending'->'at'));
      end if;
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

-- ============ Pendaftaran sendiri + kelulusan ikut tahap atasan (v2.1) ============
create table if not exists public.ap_requests (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid unique references auth.users(id) on delete cascade,
  username   text not null,
  name       text not null,
  phone      text,
  outlet     text,
  role       text not null,
  status     text not null default 'pending',
  note       text,
  by_name    text,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
alter table public.ap_requests enable row level security;
revoke all on public.ap_requests from anon, authenticated;
drop trigger if exists ap_requests_ping on public.ap_requests;
create or replace function public.ap_req_ping() returns trigger language plpgsql security definer set search_path = public as $$
begin insert into public.ap_ping(key, at) values ('requests', now()) on conflict (key) do update set at = excluded.at; return null; end $$;
create trigger ap_requests_ping after insert or update or delete on public.ap_requests for each row execute function public.ap_req_ping();

create or replace function public.ap_role_lvl(p_role text) returns int
language sql stable security definer set search_path = public as $$
  select coalesce((select (value -> p_role ->> 'lvl')::int from public.ap_state where key = 'roles'),
                  case p_role when 'owner' then 5 when 'akaun' then 4 when 'manager' then 3 when 'area' then 3 when 'sv' then 2 else 1 end);
$$;

-- Senarai outlet untuk borang daftar (sebelum log masuk: nama sahaja)
create or replace function public.ap_public_outlets() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_agg(jsonb_build_object('id', x->'id', 'name', x->'name')) from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'outlets'), '[]');
$$;

alter table public.ap_requests add column if not exists ic text;
alter table public.ap_requests add column if not exists emp text;
alter table public.ap_requests add column if not exists emp_name text;
drop function if exists public.ap_register(text, text, text, text, text);
create or replace function public.ap_norm_ic(p text) returns text language sql immutable as $$ select upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g')) $$;
create or replace function public.ap_register(p_username text, p_name text, p_phone text, p_outlet text, p_role text, p_ic text default null) returns void
language plpgsql security definer set search_path = public as $$
declare u text := lower(trim(p_username)); e jsonb; v_outlet text := nullif(p_outlet, ''); v_role text := p_role; v_emp text; v_ename text;
begin
  if auth.uid() is null then raise exception 'Belum log masuk'; end if;
  if exists (select 1 from public.ap_members where user_id = auth.uid()) then raise exception 'Akaun ini sudah aktif'; end if;
  if u !~ '^[a-z0-9._-]{3,30}$' then raise exception 'Nama pengguna: 3–30 huruf kecil / nombor'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'Isi nama penuh'; end if;
  -- Kenal pasti rekod pekerja sedia ada ikut No. IC / pasport → outlet & jawatan ikut rekod
  if length(public.ap_norm_ic(p_ic)) >= 5 then
    select x into e from public.ap_state s, jsonb_array_elements(s.value) x
     where s.key = 'employees' and coalesce((x->>'active')::boolean, true) and public.ap_norm_ic(x->>'ic') = public.ap_norm_ic(p_ic) limit 1;
    if e is not null then
      if exists (select 1 from public.ap_state s, jsonb_array_elements(s.value) y where s.key = 'users' and y->>'emp' = e->>'id') then raise exception 'Rekod pekerja ini sudah ada akaun — log masuk, atau minta set semula log masuk'; end if;
      v_emp := e->>'id'; v_ename := e->>'full';
      v_outlet := coalesce((select h->>'outlet' from jsonb_array_elements(e->'hist') h order by h->>'from' desc limit 1), v_outlet);
      v_role := case when upper(e->>'pos') like 'ASST%' or upper(e->>'pos') like '%PEMBANTU%' then 'asv' when upper(e->>'pos') like '%SUPERVISOR%' then 'sv' when upper(e->>'pos') like '%AREA%' then 'area' when upper(e->>'pos') like '%MANAGER%' then 'manager' when upper(e->>'pos') like '%AKAUN%' then 'akaun' else 'staff' end;
    end if;
  end if;
  if v_role not in ('staff','asv','sv','manager','area','akaun') then raise exception 'Jawatan tidak sah'; end if;
  if v_outlet is null and v_role not in ('manager','area','akaun') then raise exception 'Pejabat: pilih Manager, Area manager atau Akauntan / HR'; end if;
  if v_outlet is not null and v_role not in ('staff','asv','sv') then raise exception 'Cawangan: pilih Staf, Pembantu SV atau Supervisor'; end if;
  if public.ap_lookup(u) is not null or exists (select 1 from public.ap_requests where username = u and user_id <> auth.uid() and status = 'pending') then raise exception 'Nama pengguna sudah digunakan'; end if;
  insert into public.ap_requests(user_id, username, name, phone, outlet, role, ic, emp, emp_name) values (auth.uid(), u, trim(p_name), p_phone, v_outlet, v_role, p_ic, v_emp, v_ename)
    on conflict (user_id) do update set username = excluded.username, name = excluded.name, phone = excluded.phone, outlet = excluded.outlet, role = excluded.role,
      ic = excluded.ic, emp = excluded.emp, emp_name = excluded.emp_name, status = 'pending', note = null, by_name = null, decided_at = null, created_at = now();
end $$;

create or replace function public.ap_my_request() returns jsonb
language sql stable security definer set search_path = public as $$
  select to_jsonb(r) - 'user_id' from public.ap_requests r where r.user_id = auth.uid();
$$;

create or replace function public.ap_can_decide(p_role text, p_outlet text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c record; outs jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null or coalesce(c.app, 'staff') = 'staff' then return false; end if;
  if c.lvl >= 5 then return true; end if;
  if public.ap_role_lvl(p_role) >= c.lvl then return false; end if;
  if c.perms ? 'view_all' then return true; end if;
  select x->'outlets' into outs from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'users' and x->>'id' = c.uid;
  return p_outlet is not null and coalesce(outs, '[]'::jsonb) ? p_outlet;
end $$;

create or replace function public.ap_list_requests() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o jsonb;
begin
  if not public.ap_full() then return '[]'; end if;
  select coalesce(jsonb_agg(to_jsonb(r) - 'user_id' order by r.created_at), '[]') into o from public.ap_requests r
   where r.status = 'pending' and public.ap_can_decide(r.role, r.outlet);
  return o;
end $$;

create or replace function public.ap_decide_request(p_id uuid, p_ok boolean, p_role text, p_emp text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.ap_requests; c record; me_name text; nu text; ne text; today text := to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD'); rl text;
begin
  select * into r from public.ap_requests where id = p_id and status = 'pending' for update;
  if r.id is null then raise exception 'Permohonan tiada / sudah diputuskan'; end if;
  rl := coalesce(nullif(p_role, ''), r.role);
  if not public.ap_can_decide(r.role, r.outlet) or not public.ap_can_decide(rl, r.outlet) then raise exception 'Tiada kebenaran meluluskan jawatan ini'; end if;
  select * into c from public.ap_ctx();
  select x->>'name' into me_name from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'users' and x->>'id' = c.uid;
  if not p_ok then
    update public.ap_requests set status = 'rejected', note = p_note, by_name = me_name, decided_at = now() where id = p_id; return;
  end if;
  if public.ap_lookup(r.username) is not null then raise exception 'Nama pengguna sudah digunakan'; end if;
  nu := 'u' || substr(md5(random()::text), 1, 8);
  ne := coalesce(nullif(p_emp, ''), r.emp);
  if ne = 'new' then
    ne := 'e' || substr(md5(random()::text), 1, 8);
    insert into public.ap_state(key, value) values ('employees', '[]') on conflict (key) do nothing;
    update public.ap_state set value = value || jsonb_build_array(jsonb_build_object(
      'id', ne, 'full', upper(r.name), 'sys', upper(r.name), 'pos', case rl when 'sv' then 'SUPERVISOR' when 'asv' then 'ASST SUPERVISOR' when 'manager' then 'MANAGER' when 'area' then 'AREA MANAGER' when 'akaun' then 'AKAUNTAN' else 'STAFF' end,
      'no', '', 'start', today, 'hist', jsonb_build_array(jsonb_build_object('outlet', r.outlet, 'from', today)), 'active', true, 'foreign', false, 'nat', 'Malaysia',
      'basic', 0, 'allow', 0, 'kpiAllow', 0, 'phone', coalesce(r.phone, ''), 'docs', '{}'::jsonb, 'status', 'Percubaan', 'payType', 'Bulanan', 'empType', 'Tetap')),
      updated_at = now(), updated_by = auth.uid() where key = 'employees';
  end if;
  insert into public.ap_state(key, value) values ('users', '[]') on conflict (key) do nothing;
  update public.ap_state set value = value || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('id', nu, 'name', r.name, 'user', r.username, 'role', rl,
      'outlets', case when r.outlet is null then '[]'::jsonb else jsonb_build_array(r.outlet) end, 'emp', ne))), updated_at = now(), updated_by = auth.uid() where key = 'users';
  insert into public.ap_members(username, user_id, uid) values (r.username, r.user_id, nu);
  update public.ap_requests set status = 'approved', role = rl, by_name = me_name, decided_at = now(), note = p_note where id = p_id;
  insert into public.ap_state(key, value) values ('log', '[]') on conflict (key) do nothing;
  update public.ap_state set value = jsonb_build_array(jsonb_build_object('t', 'lulus pendaftaran ' || r.name || ' (' || rl || ')', 'by', me_name, 'at', to_char(now() at time zone 'Asia/Kuala_Lumpur', 'DD/MM/YYYY, HH24:MI'))) || value where key = 'log';
end $$;

revoke execute on function public.ap_role_lvl, public.ap_can_decide, public.ap_register(text,text,text,text,text,text), public.ap_my_request, public.ap_list_requests, public.ap_decide_request from public, anon;
grant execute on function public.ap_register, public.ap_my_request, public.ap_list_requests, public.ap_decide_request to authenticated;
grant execute on function public.ap_public_outlets to anon, authenticated;
-- Artisan Krew: muat gambar ikut keperluan (bukan semua sekali)
create or replace function public.ap_img_keys() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c record; o jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if c.app in ('office','sv') then select coalesce(jsonb_agg(key), '[]') into o from public.ap_imgs; return o; end if;
  select coalesce(jsonb_agg(key), '[]') into o from public.ap_imgs
   where owner_emp = c.emp or key like 'doc\_emp\_' || c.emp || '\_%'
      or key in (select x->>'img' from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'leaves' and x->>'emp' = c.emp);
  return o;
end $$;

create or replace function public.ap_get_img(p_key text) returns text
language plpgsql stable security definer set search_path = public as $$
declare c record; o text;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if c.app in ('office','sv') then select data into o from public.ap_imgs where key = p_key; return o; end if;
  select data into o from public.ap_imgs
   where key = p_key and (owner_emp = c.emp or key like 'doc\_emp\_' || c.emp || '\_%'
      or key in (select x->>'img' from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'leaves' and x->>'emp' = c.emp));
  return o;
end $$;

revoke all on function public.ap_img_keys(), public.ap_get_img(text) from public, anon;
grant execute on function public.ap_img_keys(), public.ap_get_img(text) to authenticated;

-- Log masuk (sulit) — rekod kata laluan, pemilik sahaja
create table if not exists public.ap_creds(username text primary key, pw text not null, at timestamptz not null default now(), by text);
alter table public.ap_creds enable row level security;
revoke all on public.ap_creds from anon, authenticated;
create or replace function public.ap_cred_note(p_pw text) returns void
language plpgsql security definer set search_path = public as $$
declare u text;
begin
  select username into u from public.ap_members where user_id = auth.uid();
  if u is null or coalesce(length(p_pw), 0) < 6 then return; end if;
  insert into public.ap_creds(username, pw, at, by) values (u, p_pw, now(), 'log masuk')
    on conflict (username) do update set pw = excluded.pw, at = now(), by = 'log masuk' where public.ap_creds.pw is distinct from excluded.pw;
end $$;
create or replace function public.ap_cred_get(p_username text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  select * into c from public.ap_ctx();
  if coalesce(c.lvl, 0) < 5 then raise exception 'Pemilik sahaja'; end if;
  return (select jsonb_build_object('pw', pw, 'at', at, 'by', by) from public.ap_creds where username = lower(p_username));
end $$;
create or replace function public.ap_cred_set(p_username text, p_pw text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare c record; uid uuid; nm text;
begin
  select * into c from public.ap_ctx();
  if coalesce(c.lvl, 0) < 5 then raise exception 'Pemilik sahaja'; end if;
  if coalesce(length(p_pw), 0) < 6 then raise exception 'Kata laluan sekurang-kurangnya 6 aksara'; end if;
  select user_id into uid from public.ap_members where username = lower(p_username);
  if uid is null then raise exception 'Pengguna belum daftar'; end if;
  update auth.users set encrypted_password = crypt(p_pw, gen_salt('bf')), updated_at = now() where id = uid;
  select coalesce(m.username, 'pemilik') into nm from public.ap_members m where m.user_id = auth.uid();
  insert into public.ap_creds(username, pw, at, by) values (lower(p_username), p_pw, now(), nm)
    on conflict (username) do update set pw = excluded.pw, at = now(), by = excluded.by;
end $$;
revoke all on function public.ap_cred_get(text), public.ap_cred_set(text, text), public.ap_cred_note(text) from public, anon;
grant execute on function public.ap_cred_get(text), public.ap_cred_set(text, text), public.ap_cred_note(text) to authenticated;

-- Log keluar semua pengguna (pemilik sahaja)
create or replace function public.ap_kick_all() returns text
language plpgsql security definer set search_path = public as $$
declare c record; t text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  select * into c from public.ap_ctx();
  if coalesce(c.lvl, 0) < 5 then raise exception 'Pemilik sahaja'; end if;
  insert into public.ap_state(key, value) values ('logoutAt', to_jsonb(t)) on conflict (key) do update set value = excluded.value;
  delete from auth.refresh_tokens;
  delete from auth.sessions;
  return t;
end $$;
revoke all on function public.ap_kick_all() from public, anon;
grant execute on function public.ap_kick_all() to authenticated;

-- ===== KPI HUB → Jualan bersih & KPI outlet =====
-- Prasyarat: create extension http with schema extensions; token dalam vault sebagai 'kpi_hub_token' (bukan dalam repo).
create table if not exists public.ap_kpi_meta (id int primary key default 1 check (id = 1), at timestamptz, ok boolean, msg text, changed int);
alter table public.ap_kpi_meta enable row level security;
-- Segerak Jualan bersih & KPI outlet dari KPI HUB (projek kpi-hub, app_state.data->'krewSync').
-- Angka ikut KPI HUB sehingga gaji outlet/bulan itu diluluskan; selepas lulus dibekukan (sales[P][o].frozen).
create or replace function public.ap_kpi_apply(ks jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  outs jsonb; sales jsonb; kpi jsonb; pst jsonb;
  P text; code text; v jsonb; oid text; st text; cur jsonb; curk jsonb; nw jsonb; nk jsonb;
  ch int := 0; sch boolean := false; kch boolean := false; today text := to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD');
  gwo numeric; sc numeric;
begin
  if jsonb_typeof(ks) is distinct from 'object' then return 0; end if;
  select value into outs  from public.ap_state where key = 'outlets';
  select value into sales from public.ap_state where key = 'sales' for update;
  select value into kpi   from public.ap_state where key = 'kpi' for update;
  select value into pst   from public.ap_state where key = 'payStatus';
  sales := coalesce(sales, '{}'); kpi := coalesce(kpi, '{}'); pst := coalesce(pst, '{}');
  if jsonb_typeof(sales) <> 'object' then sales := '{}'; end if;
  if jsonb_typeof(kpi) <> 'object' then kpi := '{}'; end if;

  for P in select k from jsonb_object_keys(ks) k where k ~ '^\d{4}-\d{2}$' loop
    if jsonb_typeof(ks->P->'o') is distinct from 'object' then continue; end if;
    for code, v in select * from jsonb_each(ks->P->'o') loop
      oid := null;
      select o->>'id' into oid from jsonb_array_elements(coalesce(outs, '[]')) o
        where not coalesce((o->>'office')::boolean, false)
          and (upper(coalesce(o->>'code', '')) = upper(code)
               or (upper(code) = 'NB' and (upper(coalesce(o->>'code', '')) = 'GD' or o->>'name' ilike '%gadong%')))
        limit 1;
      if oid is null then continue; end if;
      st := pst->P->oid->>'st';
      cur := coalesce(sales->P->oid, '{}');
      if coalesce((cur->>'frozen')::boolean, false) then continue; end if;
      if st in ('lulus', 'bayar') then
        sales := jsonb_set(jsonb_set(sales, array[P], coalesce(sales->P, '{}'), true), array[P, oid], cur || jsonb_build_object('frozen', true), true);
        sch := true; ch := ch + 1; continue;
      end if;
      gwo := case when jsonb_typeof(v->'gwo') = 'number' then round((v->>'gwo')::numeric, 2) end;
      sc  := case when jsonb_typeof(v->'kpi') = 'number' then round((v->>'kpi')::numeric, 2) end;
      if gwo is not null and (cur->>'src' is distinct from 'kpihub' or (cur->>'amount')::numeric is distinct from gwo
                              or cur->>'from' is distinct from v->>'from' or cur->>'to' is distinct from v->>'to') then
        nw := cur || jsonb_build_object('amount', gwo, 'src', 'kpihub', 'by', 'KPI HUB', 'at', today)
                  || jsonb_strip_nulls(jsonb_build_object('from', v->'from', 'to', v->'to'));
        sales := jsonb_set(jsonb_set(sales, array[P], coalesce(sales->P, '{}'), true), array[P, oid], nw, true);
        sch := true; ch := ch + 1;
      end if;
      curk := coalesce(kpi->P->oid, '{}');
      if sc is not null and (curk->>'src' is distinct from 'kpihub' or (curk->>'score')::numeric is distinct from sc) then
        nk := curk || jsonb_build_object('score', sc, 'src', 'kpihub', 'by', 'KPI HUB', 'synced', today);
        kpi := jsonb_set(jsonb_set(kpi, array[P], coalesce(kpi->P, '{}'), true), array[P, oid], nk, true);
        kch := true; ch := ch + 1;
      end if;
    end loop;
  end loop;

  if sch then
    insert into public.ap_state(key, value, updated_at, updated_by) values ('sales', sales, now(), null)
      on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = null;
  end if;
  if kch then
    insert into public.ap_state(key, value, updated_at, updated_by) values ('kpi', kpi, now(), null)
      on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = null;
  end if;
  return ch;
end $$;
revoke all on function public.ap_kpi_apply(jsonb) from public, anon, authenticated;

create or replace function public.ap_kpi_pull(p_force boolean default false) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  tok text; r record; ks jsonb; ch int := 0;
begin
  if not (public.ap_is_member() or session_user in ('postgres', 'supabase_admin')) then raise exception 'Bukan ahli Artisan Krew'; end if;
  if not p_force and exists (select 1 from public.ap_kpi_meta where id = 1 and at > now() - interval '45 seconds') then
    return jsonb_build_object('skip', true);
  end if;
  insert into public.ap_kpi_meta(id, at) values (1, now()) on conflict (id) do update set at = now();

  select decrypted_secret into tok from vault.decrypted_secrets where name = 'kpi_hub_token';
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '8000');
  begin
    select status, content into r from extensions.http((
      'POST', 'https://agmsebuxmlpfdyurrgow.supabase.co/rest/v1/rpc/krew_sync_get',
      array[extensions.http_header('apikey', 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFnbXNlYnV4bWxwZmR5dXJyZ293Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwNjY5MDgsImV4cCI6MjExMTY0MjkwOH0.iUhDtXw8tKgzRAnQDssYxCpnGZdbOkE4uPJSSR0UVhY'),
            extensions.http_header('Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFnbXNlYnV4bWxwZmR5dXJyZ293Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwNjY5MDgsImV4cCI6MjExMTY0MjkwOH0.iUhDtXw8tKgzRAnQDssYxCpnGZdbOkE4uPJSSR0UVhY')],
      'application/json', jsonb_build_object('p_token', tok)::text)::extensions.http_request);
  exception when others then
    update public.ap_kpi_meta set ok = false, msg = left(sqlerrm, 300), changed = 0 where id = 1;
    return jsonb_build_object('ok', false, 'msg', sqlerrm);
  end;
  if r.status <> 200 then
    update public.ap_kpi_meta set ok = false, msg = 'HTTP ' || r.status || ' ' || left(r.content, 200), changed = 0 where id = 1;
    return jsonb_build_object('ok', false, 'status', r.status);
  end if;
  ks := coalesce(nullif(r.content, '')::jsonb, '{}'::jsonb);
  if jsonb_typeof(ks) <> 'object' then ks := '{}'::jsonb; end if;

  ch := public.ap_kpi_apply(ks);
  update public.ap_kpi_meta set ok = true, msg = null, changed = ch where id = 1;
  return jsonb_build_object('ok', true, 'changed', ch, 'months', (select count(*) from jsonb_object_keys(ks)));
end $$;
revoke all on function public.ap_kpi_pull(boolean) from public, anon;
grant execute on function public.ap_kpi_pull(boolean) to authenticated;

-- Status segerak terakhir (untuk paparan)
create or replace function public.ap_kpi_status() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when public.ap_is_member() then (select to_jsonb(m) - 'id' from public.ap_kpi_meta m where id = 1) end;
$$;
revoke all on function public.ap_kpi_status() from public, anon;
grant execute on function public.ap_kpi_status() to authenticated;

select cron.unschedule(jobid) from cron.job where jobname = 'ap_kpi_pull';
select cron.schedule('ap_kpi_pull', '*/10 * * * *', $c$select public.ap_kpi_pull(true)$c$);

-- ===== KPI HUB sumber tunggal + hook masa nyata (28 Dis 2026) =====
-- KPI HUB ialah sumber tunggal Jualan bersih & KPI outlet. Untuk setiap outlet/bulan yang belum diluluskan (tidak dibekukan):
-- ada rekod KPI HUB → isi; tiada rekod (atau nilai null) → dikosongkan.
create or replace function public.ap_kpi_apply(ks jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  outs jsonb; sales jsonb; kpi jsonb; pst jsonb; o jsonb; rec jsonb;
  P text; oid text; ocode text; st text; cur jsonb; curk jsonb; nw jsonb; nk jsonb;
  ch int := 0; sch boolean := false; kch boolean := false; today text := to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD');
  gwo numeric; sc numeric;
begin
  if jsonb_typeof(ks) is distinct from 'object' or not exists (select 1 from jsonb_object_keys(ks) k where k ~ '^\d{4}-\d{2}$') then return 0; end if;
  select value into outs  from public.ap_state where key = 'outlets';
  select value into sales from public.ap_state where key = 'sales' for update;
  select value into kpi   from public.ap_state where key = 'kpi' for update;
  select value into pst   from public.ap_state where key = 'payStatus';
  sales := coalesce(sales, '{}'); kpi := coalesce(kpi, '{}'); pst := coalesce(pst, '{}');
  if jsonb_typeof(sales) <> 'object' then sales := '{}'; end if;
  if jsonb_typeof(kpi) <> 'object' then kpi := '{}'; end if;

  for P in select k from jsonb_object_keys(ks) k where k ~ '^\d{4}-\d{2}$'
           union select k from jsonb_object_keys(sales) k where k ~ '^\d{4}-\d{2}$'
           union select k from jsonb_object_keys(kpi) k where k ~ '^\d{4}-\d{2}$' loop
    for o in select x from jsonb_array_elements(coalesce(outs, '[]')) x where not coalesce((x->>'office')::boolean, false) and x->>'id' <> 'pejabat' loop
      oid := o->>'id'; ocode := upper(coalesce(o->>'code', ''));
      rec := null;
      if jsonb_typeof(ks->P->'o') = 'object' then
        select v into rec from jsonb_each(ks->P->'o') e(c, v)
          where (ocode <> '' and upper(c) = ocode) or (upper(c) = 'NB' and (ocode = 'GD' or o->>'name' ilike '%gadong%')) limit 1;
      end if;
      st := pst->P->oid->>'st';
      cur := sales->P->oid; curk := kpi->P->oid;
      if coalesce((cur->>'frozen')::boolean, false) then continue; end if;
      if st in ('lulus', 'bayar') then
        sales := jsonb_set(jsonb_set(sales, array[P], coalesce(sales->P, '{}'), true), array[P, oid], coalesce(cur, '{}') || jsonb_build_object('frozen', true), true);
        sch := true; ch := ch + 1; continue;
      end if;
      gwo := case when jsonb_typeof(rec->'gwo') = 'number' then round((rec->>'gwo')::numeric, 2) end;
      sc  := case when jsonb_typeof(rec->'kpi') = 'number' then round((rec->>'kpi')::numeric, 2) end;
      -- jualan
      if gwo is null then
        if cur is not null then sales := sales #- array[P, oid]; sch := true; ch := ch + 1; end if;
      elsif cur is null or cur->>'src' is distinct from 'kpihub' or (cur->>'amount')::numeric is distinct from gwo
            or cur->>'from' is distinct from rec->>'from' or cur->>'to' is distinct from rec->>'to' then
        nw := jsonb_build_object('amount', gwo, 'src', 'kpihub', 'by', 'KPI HUB', 'at', today)
              || jsonb_strip_nulls(jsonb_build_object('from', rec->'from', 'to', rec->'to', 'locked', cur->'locked'));
        sales := jsonb_set(jsonb_set(sales, array[P], coalesce(sales->P, '{}'), true), array[P, oid], nw, true);
        sch := true; ch := ch + 1;
      end if;
      -- KPI
      if sc is null then
        if curk is not null then kpi := kpi #- array[P, oid]; kch := true; ch := ch + 1; end if;
      elsif curk is null or curk->>'src' is distinct from 'kpihub' or (curk->>'score')::numeric is distinct from sc then
        nk := jsonb_build_object('score', sc, 'src', 'kpihub', 'by', 'KPI HUB', 'synced', today) || jsonb_strip_nulls(jsonb_build_object('items', curk->'items'));
        kpi := jsonb_set(jsonb_set(kpi, array[P], coalesce(kpi->P, '{}'), true), array[P, oid], nk, true);
        kch := true; ch := ch + 1;
      end if;
    end loop;
    if sales->P = '{}'::jsonb then sales := sales - P; end if;
    if kpi->P = '{}'::jsonb then kpi := kpi - P; end if;
  end loop;

  if sch then
    insert into public.ap_state(key, value, updated_at, updated_by) values ('sales', sales, now(), null)
      on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = null;
  end if;
  if kch then
    insert into public.ap_state(key, value, updated_at, updated_by) values ('kpi', kpi, now(), null)
      on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = null;
  end if;
  return ch;
end $$;
revoke all on function public.ap_kpi_apply(jsonb) from public, anon, authenticated;

-- Ambil krewSync dari KPI HUB dan guna (dalaman)
create or replace function public.ap_kpi_fetch() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare tok text; r record; ks jsonb; ch int;
begin
  insert into public.ap_kpi_meta(id, at) values (1, now()) on conflict (id) do update set at = now();
  select decrypted_secret into tok from vault.decrypted_secrets where name = 'kpi_hub_token';
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '8000');
  begin
    select status, content into r from extensions.http((
      'POST', 'https://agmsebuxmlpfdyurrgow.supabase.co/rest/v1/rpc/krew_sync_get',
      array[extensions.http_header('apikey', 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFnbXNlYnV4bWxwZmR5dXJyZ293Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwNjY5MDgsImV4cCI6MjExMTY0MjkwOH0.iUhDtXw8tKgzRAnQDssYxCpnGZdbOkE4uPJSSR0UVhY'),
            extensions.http_header('Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFnbXNlYnV4bWxwZmR5dXJyZ293Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwNjY5MDgsImV4cCI6MjExMTY0MjkwOH0.iUhDtXw8tKgzRAnQDssYxCpnGZdbOkE4uPJSSR0UVhY')],
      'application/json', jsonb_build_object('p_token', tok)::text)::extensions.http_request);
  exception when others then
    update public.ap_kpi_meta set ok = false, msg = left(sqlerrm, 300), changed = 0 where id = 1;
    return jsonb_build_object('ok', false, 'msg', sqlerrm);
  end;
  if r.status <> 200 then
    update public.ap_kpi_meta set ok = false, msg = 'HTTP ' || r.status || ' ' || left(r.content, 200), changed = 0 where id = 1;
    return jsonb_build_object('ok', false, 'status', r.status);
  end if;
  ks := coalesce(nullif(r.content, '')::jsonb, '{}'::jsonb);
  if jsonb_typeof(ks) <> 'object' then ks := '{}'::jsonb; end if;
  ch := public.ap_kpi_apply(ks);
  update public.ap_kpi_meta set ok = true, msg = null, changed = ch where id = 1;
  return jsonb_build_object('ok', true, 'changed', ch, 'months', (select count(*) from jsonb_object_keys(ks)));
end $$;
revoke all on function public.ap_kpi_fetch() from public, anon, authenticated;

create or replace function public.ap_kpi_pull(p_force boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not (public.ap_is_member() or session_user in ('postgres', 'supabase_admin')) then raise exception 'Bukan ahli Artisan Krew'; end if;
  if not p_force and exists (select 1 from public.ap_kpi_meta where id = 1 and at > now() - interval '45 seconds') then
    return jsonb_build_object('skip', true);
  end if;
  return public.ap_kpi_fetch();
end $$;
revoke all on function public.ap_kpi_pull(boolean) from public, anon;
grant execute on function public.ap_kpi_pull(boolean) to authenticated;

-- Dipanggil oleh KPI HUB (trigger pg_net) sebaik krewSync berubah → kemas kini masa nyata
create or replace function public.ap_kpi_hook(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare tok text;
begin
  select decrypted_secret into tok from vault.decrypted_secrets where name = 'kpi_hub_token';
  if tok is null or p_token is distinct from tok then raise exception 'tidak dibenarkan' using errcode = '42501'; end if;
  return public.ap_kpi_fetch();
end $$;
revoke all on function public.ap_kpi_hook(text) from public;
grant execute on function public.ap_kpi_hook(text) to anon, authenticated;

-- ===== Kos gaji → P&L KPI HUB (28 Dis 2026) =====
-- ap_pay_push(p_data): pejabat (lvl ≥ 3) hantar ringkasan kos gaji outlet ke kpi-hub krew_pay_put (token vault 'kpi_hub_token').
-- Lihat definisi penuh dalam migrasi pelayan 'ap_pay_push'.
