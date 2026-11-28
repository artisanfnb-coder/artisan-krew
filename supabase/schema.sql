-- Artisan Krew · jadual dalam pangkalan data bersama (projek Supabase "order-hub").
-- Semua jadual Krew berawalan krew_ supaya terasing daripada jadual Order Hub & KPI.
-- Jalankan sekali dalam Supabase → SQL Editor. Selamat dijalankan semula.

-- Keadaan aplikasi: satu baris untuk setiap bahagian data (employees, outlets, leaves, claims, runs, att, ...)
create table if not exists public.krew_state (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid()
);

-- Gambar bukti (MC, surat, resit, bukti bayaran)
create table if not exists public.krew_imgs (
  key        text primary key,
  data       text not null,
  created_at timestamptz not null default now()
);

-- Akaun log masuk: nama pengguna ↔ akaun Supabase Auth ↔ rekod pekerja
create table if not exists public.krew_members (
  username   text primary key,
  user_id    uuid unique references auth.users(id) on delete cascade,
  emp_id     text not null,
  created_at timestamptz not null default now()
);

create or replace function public.krew_is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.krew_members where user_id = auth.uid());
$$;

-- Adakah sistem masih kosong (belum ada pemilik)? Boleh disemak sebelum log masuk.
create or replace function public.krew_is_empty() returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.krew_members);
$$;

-- Pemilik pertama: hanya bila sistem masih kosong
create or replace function public.krew_claim_owner(p_username text, p_emp_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Belum log masuk'; end if;
  if exists (select 1 from public.krew_members) then raise exception 'Sistem sudah ada pemilik'; end if;
  insert into public.krew_members(username, user_id, emp_id) values (lower(p_username), auth.uid(), p_emp_id);
end $$;

-- Pekerja log masuk kali pertama: hanya jika nama pengguna ada dalam senarai pekerja yang dikunci masuk oleh pengurusan
create or replace function public.krew_claim_member(p_username text) returns text
language plpgsql security definer set search_path = public as $$
declare e jsonb;
begin
  if auth.uid() is null then raise exception 'Belum log masuk'; end if;
  select x into e from public.krew_state s, jsonb_array_elements(s.value) x
   where s.key = 'employees' and lower(x->>'username') = lower(p_username) limit 1;
  if e is null then raise exception 'Nama pengguna tiada dalam senarai pekerja'; end if;
  insert into public.krew_members(username, user_id, emp_id) values (lower(p_username), auth.uid(), e->>'id')
    on conflict (username) do nothing;
  if not exists (select 1 from public.krew_members where username = lower(p_username) and user_id = auth.uid())
    then raise exception 'Nama pengguna ini sudah didaftarkan'; end if;
  return e->>'id';
end $$;

-- Pengurusan set semula akaun log masuk staf (cth: lupa kata laluan) — staf daftar semula kali seterusnya
create or replace function public.krew_reset_member(p_username text) returns void
language plpgsql security definer set search_path = public as $$
declare r text;
begin
  select x->>'role' into r from public.krew_members m, public.krew_state s, jsonb_array_elements(s.value) x
   where m.user_id = auth.uid() and s.key = 'employees' and x->>'id' = m.emp_id;
  if r is null or r not in ('owner','manager','accountant') then raise exception 'Tiada kebenaran'; end if;
  delete from auth.users where id = (select user_id from public.krew_members where username = lower(p_username));
  delete from public.krew_members where username = lower(p_username);
end $$;

alter table public.krew_state   enable row level security;
alter table public.krew_imgs    enable row level security;
alter table public.krew_members enable row level security;

drop policy if exists krew_state_rw  on public.krew_state;
drop policy if exists krew_imgs_rw   on public.krew_imgs;
drop policy if exists krew_members_r on public.krew_members;
create policy krew_state_rw  on public.krew_state   for all to authenticated using (public.krew_is_member()) with check (public.krew_is_member());
create policy krew_imgs_rw   on public.krew_imgs    for all to authenticated using (public.krew_is_member()) with check (public.krew_is_member());
create policy krew_members_r on public.krew_members for select to authenticated using (public.krew_is_member());

revoke all on public.krew_state, public.krew_imgs, public.krew_members from anon;
grant select, insert, update, delete on public.krew_state, public.krew_imgs to authenticated;
grant select on public.krew_members to authenticated;
revoke execute on function public.krew_is_member, public.krew_claim_owner, public.krew_claim_member, public.krew_reset_member from public, anon;
grant execute on function public.krew_is_member, public.krew_claim_owner, public.krew_claim_member, public.krew_reset_member to authenticated;
grant execute on function public.krew_is_empty to anon, authenticated;

-- Kemas kini masa nyata
do $$ begin
  begin alter publication supabase_realtime add table public.krew_state; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.krew_imgs;  exception when duplicate_object then null; end;
end $$;

-- Cari nama pengguna daripada nama pengguna atau e-mel (untuk skrin log masuk, sebelum log masuk)
create or replace function public.krew_lookup(p text) returns text
language sql stable security definer set search_path = public as $$
  select lower(x->>'username') from public.krew_state s, jsonb_array_elements(s.value) x
   where s.key = 'employees' and coalesce(x->>'username','') <> ''
     and (lower(x->>'username') = lower(trim(p)) or lower(coalesce(x->>'email','')) = lower(trim(p)))
   limit 1;
$$;
grant execute on function public.krew_lookup to anon, authenticated;
