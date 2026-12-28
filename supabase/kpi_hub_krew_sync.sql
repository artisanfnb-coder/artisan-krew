-- Jalankan dalam projek kpi-hub. Gantikan <TOKEN> dengan token yang sama seperti vault 'kpi_hub_token' di projek Artisan Krew.
create schema if not exists krew_priv;
revoke all on schema krew_priv from public, anon, authenticated;
create table if not exists krew_priv.token (id int primary key default 1 check (id = 1), token_hash text not null);
insert into krew_priv.token(id, token_hash) values (1, encode(extensions.digest('<TOKEN>', 'sha256'), 'hex'))
  on conflict (id) do update set token_hash = excluded.token_hash;
create or replace function public.krew_sync_get(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare h text;
begin
  select token_hash into h from krew_priv.token where id = 1;
  if h is null or p_token is null or encode(extensions.digest(p_token, 'sha256'), 'hex') <> h then
    raise exception 'tidak dibenarkan' using errcode = '42501';
  end if;
  return coalesce((select data->'krewSync' from public.app_state where id = 1), '{}'::jsonb);
end $$;
revoke all on function public.krew_sync_get(text) from public;
grant execute on function public.krew_sync_get(text) to anon, authenticated;

-- Kos gaji outlet dari Artisan Krew → P&L KPI HUB
create table if not exists public.krew_pay (ym text not null, outlet text not null, pfrom date, pto date, cost numeric not null default 0, gross numeric not null default 0, net numeric not null default 0, er numeric not null default 0, n int not null default 0, st text, at timestamptz not null default now(), primary key (ym, outlet));
alter table public.krew_pay enable row level security;
-- krew_pay_put(p_token, p_data) (token) & krew_pay_get() (ahli) — lihat migrasi 'krew_pay_table'.
