-- ============ Kontrak & borang digital (edocs) ============
create or replace function public.ap_emp_lvl(p_emp text) returns integer language sql stable security definer set search_path to 'public' as $$
  select coalesce((select public.ap_role_lvl(x->>'role') from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'users' and x->>'emp' = p_emp limit 1),
    (select case when upper(coalesce(x->>'pos','')) like '%MANAGER%' then 3 when upper(coalesce(x->>'pos','')) like 'SUPERVISOR%' then 2 else 1 end from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'employees' and x->>'id' = p_emp limit 1), 1);
$$;
create or replace function public.ap_ed_list(p_docs jsonb, p_emp text, p_lvl integer) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(x order by n), '[]') from jsonb_array_elements(p_docs) with ordinality t(x, n)
   where (x->>'emp' = p_emp and x->>'st' <> 'batal') or p_lvl >= 5 or (p_lvl >= 3 and public.ap_emp_lvl(x->>'emp') < p_lvl);
$$;
create or replace function public.ap_ed_img_ok(p_key text, p_owner text, p_emp text, p_app text, p_lvl integer) returns boolean language sql stable security definer set search_path to 'public' as $$
  select p_owner = p_emp or (p_app = 'office' and p_lvl >= 5)
    or exists (select 1 from public.ap_state s, jsonb_array_elements(public.ap_ed_list(s.value, p_emp, case when p_app = 'office' then p_lvl else 1 end)) x
                where s.key = 'edocs' and (coalesce(x->'sigs','{}') || jsonb_build_object('p', coalesce(x->'pics','{}')))::text like '%"' || p_key || '"%');
$$;
create or replace function public.ap_ed_time(p text) returns text language plpgsql stable as $$
begin   -- terima masa peranti jika dekat dengan masa pelayan; jika tidak guna masa pelayan
  if abs(extract(epoch from (p::timestamptz - now()))) < 900 then return p; end if;
  return to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
exception when others then return to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
end $$;
create or replace function public.ap_ed_miss(p_tpl text, p_vals jsonb, p_e jsonb, p_pic text) returns text language sql stable security definer set search_path to 'public' as $$
  -- maklumat wajib yang belum lengkap sebelum kontrak boleh diterima & ditandatangani
  select string_agg(l, ', ' order by n) from (
    select n, l, k, coalesce(nullif(trim(p_vals->>k), ''), trim(p_e->>k), '') v from unnest(
      array['full','ic','gender','marital','phone','addr','kin','kinRel','kinPhone','bank','acc','bankHolder'],
      array['nama penuh','No. IC','jantina','status perkahwinan','No. telefon','alamat','nama waris','hubungan waris','telefon waris','bank','No. akaun','nama pemegang akaun']) with ordinality u(k, l, n)
    union all select 99, 'gambar MyKad', 'img', case when exists (select 1 from public.ap_imgs where key = p_pic) then 'ada' else '' end) q
  where v = '' or (k in ('phone','kinPhone') and length(regexp_replace(v, '\D', '', 'g')) < 9) or (k = 'ic' and p_tpl in ('sv1','asv1','crew1') and length(regexp_replace(v, '\D', '', 'g')) <> 12);
$$;
create or replace function public.ap_ed_save(p_item jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
declare c record; v jsonb; cur jsonb; it jsonb; e jsonb; nm text; rn text; own boolean; st0 text; st1 text := p_item->>'st'; need int; vals jsonb; oname text; t text;
  offk text[] := array['dt','start','brn','pos','b1','b2','b3','att','trv','tel','kpi','ins','np','nc','prev','svc','cdt','own','ownPos'];
  ktr text[] := array['am1','sv1','asv1','crew1'];
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if coalesce(p_item->>'id','') = '' or length(p_item::text) > 200000 then raise exception 'Dokumen tidak sah'; end if;
  insert into public.ap_state(key, value) values ('edocs', '[]') on conflict (key) do nothing;
  select value into v from public.ap_state where key = 'edocs' for update;
  select x into cur from jsonb_array_elements(v) x where x->>'id' = p_item->>'id' limit 1;
  select x->>'name' into nm from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'users' and x->>'id' = c.uid;
  select s.value->(select x->>'role' from public.ap_state u, jsonb_array_elements(u.value) x where u.key = 'users' and x->>'id' = c.uid)->>'name' into rn from public.ap_state s where s.key = 'roles';
  own := c.emp is not null and coalesce(cur->>'emp', p_item->>'emp') = c.emp;
  st0 := cur->>'st';
  select x into e from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'employees' and x->>'id' = coalesce(cur->>'emp', p_item->>'emp');

  if cur is null then   -- hantar dokumen baharu
    if own or c.app is distinct from 'office' or c.lvl < 3 then raise exception 'Tiada kebenaran menghantar dokumen'; end if;
    if e is null then raise exception 'Rekod pekerja tiada'; end if;
    if c.lvl < 5 and public.ap_emp_lvl(p_item->>'emp') >= c.lvl then raise exception 'Tiada kebenaran untuk pekerja ini'; end if;
    if p_item->>'tpl' = 'am1' and c.lvl < 4 then raise exception 'Kontrak Area Manager: Pemilik atau Akauntan sahaja'; end if;
    if not (st1 = 'staf' or (st1 = 'semak' and p_item ? 'auto')) then raise exception 'Status dokumen tidak sah'; end if;
    it := (p_item - 'seal' - 'okAt' - 'okBy' - 'okPos' - 'pics' - 'accAt' - 'readAt' - 'seenOk') || jsonb_build_object('sigs', '{}'::jsonb, 'sentBy', nm, 'sentAt', public.ap_ed_time(p_item->>'sentAt'));
    if st1 = 'semak' then it := it || jsonb_build_object('subBy', nm, 'subAt', it->'sentAt'); end if;
  elsif own then
    if st0 = 'lulus' then
      if p_item ? 'seenOk' and not cur ? 'seenOk' then it := cur || '{"seenOk":1}'; else return; end if;
    elsif st0 in ('staf','pulang') then
      vals := coalesce(cur->'vals','{}') || (coalesce(p_item->'vals','{}') - offk);
      if cur->>'tpl' in ('sv1','asv1','crew1') then   -- jawatan, cawangan & tarikh mula sentiasa ikut profil
        select o->>'name' into oname from public.ap_state s, jsonb_array_elements(s.value) o where s.key = 'outlets' and o->>'id' =
          (select h->>'outlet' from jsonb_array_elements(coalesce(e->'hist','[]')) h where coalesce(h->>'from','') <= to_char(now() at time zone 'Asia/Kuala_Lumpur','YYYY-MM-DD') order by coalesce(h->>'from','') desc limit 1);
        vals := vals || jsonb_strip_nulls(jsonb_build_object('start', nullif(e->>'start',''), 'pos', nullif(trim(e->>'pos'),''), 'brn', oname));
      end if;
      it := cur || jsonb_build_object('vals', vals, 'sigs', jsonb_strip_nulls(jsonb_build_object('emp', p_item->'sigs'->'emp', 'empA', p_item->'sigs'->'empA')));
      foreach t in array array['own','openAt','readAt','accAt'] loop if p_item ? t then it := it || jsonb_build_object(t, p_item->t); else it := it - t; end if; end loop;
      if cur->>'tpl' = any(ktr) then
        t := public.ap_ed_miss(cur->>'tpl', vals, e, coalesce(p_item->'pics'->>'ic', e->'docs'->'ic'->>'img'));
        if t is not null then
          if st1 = 'semak' then raise exception 'Maklumat wajib belum lengkap: %', t; end if;
          it := (it - 'readAt' - 'accAt') || '{"sigs":{}}';   -- belum lengkap: kontrak belum boleh dibaca, diterima atau ditandatangani
        end if;
      end if;
      if st1 = 'semak' then
        if cur->>'tpl' = any(ktr) and (coalesce(it->'sigs'->'emp'->>'img','') = '' or not p_item ? 'accAt' or coalesce(p_item->'pics'->>'ic','') = '') then raise exception 'Kontrak belum lengkap'; end if;
        it := (it - 'note') || jsonb_build_object('st', 'semak', 'subBy', nm, 'subAt', public.ap_ed_time(p_item->>'subAt'));
        if jsonb_typeof(p_item->'pics') = 'object' then it := it || jsonb_build_object('pics', p_item->'pics'); end if;
      end if;
    else return; end if;   -- semak / batal: dikunci
  else
    if c.app is distinct from 'office' or c.lvl < 3 or (c.lvl < 5 and public.ap_emp_lvl(cur->>'emp') >= c.lvl) then raise exception 'Tiada kebenaran mengubah dokumen'; end if;
    need := case when cur->>'tpl' = any(ktr || array['cfm1']) then 5 else 3 end;   -- kontrak & surat pengesahan: Pemilik sahaja
    if st1 = st0 then return;
    elsif st0 = 'semak' and st1 in ('lulus','pulang') then
      if c.lvl < need then raise exception 'Hanya Pemilik boleh meluluskan kontrak'; end if;
      if st1 = 'lulus' then
        it := cur || jsonb_build_object('st','lulus','okBy', nm, 'okPos', coalesce(rn,'Pemilik'), 'okAt', public.ap_ed_time(p_item->>'okAt'), 'seal', left(coalesce(p_item->>'seal',''), 40));
        if p_item->'sigs' ? 'own' then it := it || jsonb_build_object('sigs', cur->'sigs' || jsonb_build_object('own', p_item->'sigs'->'own'), 'vals', cur->'vals' || jsonb_strip_nulls(jsonb_build_object('own', p_item->'vals'->'own', 'ownPos', p_item->'vals'->'ownPos'))); end if;
      else
        it := (cur - 'accAt' - 'readAt' - 'subAt' - 'pics') || jsonb_build_object('st','pulang','sigs','{}'::jsonb,'note', left(coalesce(p_item->>'note',''), 300), 'backBy', nm, 'backAt', public.ap_ed_time(p_item->>'backAt'));
      end if;
    elsif st1 = 'batal' and (st0 in ('staf','pulang') or (st0 = 'semak' and cur ? 'auto')) then
      it := (cur - 'pics') || jsonb_build_object('st','batal','sigs','{}'::jsonb);
    else raise exception 'Dokumen sudah dikunci'; end if;
  end if;
  if cur is null then v := v || jsonb_build_array(it);
  else select jsonb_agg(case when x->>'id' = it->>'id' then it else x end order by n) into v from jsonb_array_elements(v) with ordinality q(x, n); end if;
  update public.ap_state set value = v, updated_at = now(), updated_by = auth.uid() where key = 'edocs';
end $$;
revoke all on function public.ap_ed_save(jsonb), public.ap_ed_list(jsonb,text,integer), public.ap_ed_img_ok(text,text,text,text,integer), public.ap_emp_lvl(text), public.ap_ed_time(text), public.ap_ed_miss(text,jsonb,jsonb,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.ap_can_write(p_key text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record;
begin
  select * into c from public.ap_ctx();
  if c.uid is null or coalesce(c.app, 'staff') = 'staff' then return false; end if;
  if p_key in ('users','roles','company') then return c.perms ? 'manage_users'; end if;
  if p_key in ('rates','items') then return c.perms ? 'formula'; end if;
  if p_key = 'edocs' then return false; end if;   -- kontrak & borang: hanya melalui ap_ed_save
  if p_key = 'doctpl' or p_key = 'docTpl' then return c.app = 'office' and c.lvl >= 3; end if;
  if p_key = 'acting' then return c.lvl >= 3; end if;
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.ap_upsert(p_key text, p_item jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v jsonb; cur jsonb; it jsonb := p_item; k text;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if p_key = 'edocs' then perform public.ap_ed_save(p_item); return; end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.ap_get_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; o jsonb := '{}'; r record; v jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli Artisan Krew'; end if;
  if c.app in ('office','sv') then select coalesce(jsonb_object_agg(key, case when key = 'edocs' then public.ap_ed_list(value, c.emp, case when c.app = 'office' then c.lvl else 1 end) else value end), '{}') into o from public.ap_state; return o; end if;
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
    elsif r.key = 'edocs' then v := public.ap_ed_list(r.value, c.emp, 1);
    elsif r.key = 'docTpl' then select coalesce(jsonb_agg(x), '[]') into v from jsonb_array_elements(r.value) x where exists (select 1 from public.ap_state s2, jsonb_array_elements(s2.value) y where s2.key = 'edocs' and y->>'emp' = c.emp and y->>'tpl' = x->>'id');
    elsif r.key in ('transfers','log') then v := '[]';
    elsif r.key = 'notes' then v := '{}';
    end if;
    o := o || jsonb_build_object(r.key, v);
  end loop;
  return o;
end $function$;

CREATE OR REPLACE FUNCTION public.ap_get_img(p_key text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; o text;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if p_key ~ '^(sg|ek)' then select data into o from public.ap_imgs where key = p_key and public.ap_ed_img_ok(p_key, owner_emp, c.emp, c.app, c.lvl); return o; end if;
  if c.app in ('office','sv') then select data into o from public.ap_imgs where key = p_key; return o; end if;
  select data into o from public.ap_imgs where key = p_key and (owner_emp = c.emp or key like 'doc\_emp\_' || c.emp || '\_%'
      or key in (select x->>'img' from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'leaves' and x->>'emp' = c.emp));
  return o;
end $function$;

CREATE OR REPLACE FUNCTION public.ap_get_imgs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; o jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if c.app in ('office','sv') then select coalesce(jsonb_object_agg(key, data), '{}') into o from public.ap_imgs where key !~ '^(sg|ek)' or public.ap_ed_img_ok(key, owner_emp, c.emp, c.app, c.lvl); return o; end if;
  select coalesce(jsonb_object_agg(key, data), '{}') into o from public.ap_imgs
   where owner_emp = c.emp or (key ~ '^(sg|ek)' and public.ap_ed_img_ok(key, owner_emp, c.emp, c.app, c.lvl)) or key like 'doc\_emp\_' || c.emp || '\_%'
      or key in (select x->>'img' from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'leaves' and x->>'emp' = c.emp);
  return o;
end $function$;

CREATE OR REPLACE FUNCTION public.ap_img_keys()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; o jsonb;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if c.app in ('office','sv') then select coalesce(jsonb_agg(key), '[]') into o from public.ap_imgs where key !~ '^(sg|ek)' or public.ap_ed_img_ok(key, owner_emp, c.emp, c.app, c.lvl); return o; end if;
  select coalesce(jsonb_agg(key), '[]') into o from public.ap_imgs
   where owner_emp = c.emp or (key ~ '^(sg|ek)' and public.ap_ed_img_ok(key, owner_emp, c.emp, c.app, c.lvl)) or key like 'doc\_emp\_' || c.emp || '\_%'
      or key in (select x->>'img' from public.ap_state s, jsonb_array_elements(s.value) x where s.key = 'leaves' and x->>'emp' = c.emp);
  return o;
end $function$;

CREATE OR REPLACE FUNCTION public.ap_put_img(p_key text, p_data text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record;
begin
  select * into c from public.ap_ctx();
  if c.uid is null then raise exception 'Bukan ahli'; end if;
  if p_key ~ '^(sg|ek)' then   -- tandatangan & salinan MyKad dalam kontrak: sekali simpan, tidak boleh ditimpa
    if length(p_data) > 3000000 or p_data !~ '^data:image/' then raise exception 'Gambar tidak sah'; end if;
    insert into public.ap_imgs(key, data, owner_emp) values (p_key, p_data, c.emp) on conflict (key) do nothing; return;
  end if;
  if c.app not in ('office','sv') and not (p_key like 'lv%' or p_key like 'doc\_emp\_' || c.emp || '\_%') then raise exception 'Tiada kebenaran'; end if;
  if c.app not in ('office','sv') and exists (select 1 from public.ap_imgs where key = p_key and owner_emp is distinct from c.emp and key not like 'doc\_emp\_' || c.emp || '\_%') then raise exception 'Tiada kebenaran'; end if;
  insert into public.ap_imgs(key, data, owner_emp) values (p_key, p_data, case when c.app in ('office','sv') then null else c.emp end)
    on conflict (key) do update set data = excluded.data;
end $function$;

insert into public.ap_state(key, value) values ('edocs','[]'), ('docTpl','[]') on conflict (key) do nothing;
