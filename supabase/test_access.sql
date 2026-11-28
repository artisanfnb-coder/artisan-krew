-- Ujian kawalan akses Artisan Krew. Semua perubahan dibatalkan (exception di akhir = rollback).
do $$
declare r text := ''; s jsonb;
  uo uuid := '00000000-0000-0000-0000-00000000a001'; usv uuid := '00000000-0000-0000-0000-00000000a002';
  uasv uuid := '00000000-0000-0000-0000-00000000a003'; us1 uuid := '00000000-0000-0000-0000-00000000a004';
  us2 uuid := '00000000-0000-0000-0000-00000000a005';
begin
  delete from public.krew_members; delete from public.krew_state;
  insert into auth.users(id, email, aud, role) values
    (uo,'t.o@krew.test','authenticated','authenticated'), (usv,'t.sv@krew.test','authenticated','authenticated'),
    (uasv,'t.asv@krew.test','authenticated','authenticated'), (us1,'t.s1@krew.test','authenticated','authenticated'),
    (us2,'t.s2@krew.test','authenticated','authenticated');
  insert into public.krew_members(username,user_id,emp_id) values ('to',uo,'O'),('tsv',usv,'SV'),('tasv',uasv,'ASV'),('ts1',us1,'S1'),('ts2',us2,'S2');
  insert into public.krew_state(key,value) values
   ('employees','[{"id":"O","role":"owner","outlet":null,"name":"Owner","salary":9000},
                  {"id":"SV","role":"oic","outlet":"A","name":"Sv","salary":3000},
                  {"id":"ASV","role":"supervisor","outlet":"A","name":"Asv","salary":2500},
                  {"id":"S1","role":"staff","outlet":"A","name":"Staf1","salary":1800,"ic":"111"},
                  {"id":"S2","role":"staff","outlet":"A","name":"Staf2","salary":1900,"ic":"222"},
                  {"id":"S3","role":"staff","outlet":"B","name":"Staf3","salary":1700,"ic":"333"}]'),
   ('leaves','[{"id":"l1","emp":"S1"},{"id":"l2","emp":"S2"},{"id":"l3","emp":"S3"}]'),
   ('notifs','[{"id":"n1","to":"S1"},{"id":"n2","to":"SV"}]'),
   ('roster','{"S1|2026-11-28":{"st":"mc"},"S2|2026-11-28":{"st":"al"}}'),
   ('fin','{"hq":1}'),('grants','{}');

  -- STAF 1
  perform set_config('request.jwt.claims', json_build_object('sub',us1,'role','authenticated')::text, true);
  s := public.krew_get_state();
  r := r || E'\nSTAF1 leaves=' || (s->'leaves')::text || ' roster=' || (s->'roster')::text || ' fin=' || coalesce((s->'fin')::text,'TIADA')
        || ' S2.salary=' || coalesce((select x->>'salary' from jsonb_array_elements(s->'employees') x where x->>'id'='S2'),'TERSEMBUNYI')
        || ' S2.name=' || coalesce((select x->>'name' from jsonb_array_elements(s->'employees') x where x->>'id'='S2'),'-');
  -- cubaan: padam cuti orang lain & naik pangkat sendiri
  perform public.krew_put('leaves','[{"id":"l1","emp":"S1","edited":true}]');
  perform public.krew_put('employees','[{"id":"S1","role":"owner"}]');
  perform public.krew_put('notifs','[{"id":"n1","to":"S1","read":true},{"id":"n9","to":"SV","title":"mohon"}]');
  select value into s from public.krew_state where key='leaves';
  r := r || E'\n  selepas tulis: semua leaves=' || s::text;
  r := r || ' S1.role=' || (select x->>'role' from public.krew_state st, jsonb_array_elements(st.value) x where st.key='employees' and x->>'id'='S1')
        || ' notifs=' || (select value::text from public.krew_state where key='notifs');

  -- ASSISTANT SV tanpa kebenaran
  perform set_config('request.jwt.claims', json_build_object('sub',uasv,'role','authenticated')::text, true);
  s := public.krew_get_state();
  r := r || E'\nASV(tiada izin) leaves=' || (s->'leaves')::text;

  -- SV beri kebenaran kepada ASV
  perform set_config('request.jwt.claims', json_build_object('sub',usv,'role','authenticated')::text, true);
  s := public.krew_get_state();
  r := r || E'\nSV leaves=' || (s->'leaves')::text || ' S2.ic=' || coalesce((select x->>'ic' from jsonb_array_elements(s->'employees') x where x->>'id'='S2'),'-')
        || ' S3.ic=' || coalesce((select x->>'ic' from jsonb_array_elements(s->'employees') x where x->>'id'='S3'),'TERSEMBUNYI');
  perform public.krew_put('grants','{"ASV":{"on":true,"by":"SV"}}');

  perform set_config('request.jwt.claims', json_build_object('sub',uasv,'role','authenticated')::text, true);
  s := public.krew_get_state();
  r := r || E'\nASV(diberi izin) leaves=' || (s->'leaves')::text;
  perform public.krew_put('grants','{"ASV":{"on":true},"SV":{"on":true}}');
  r := r || E'\n  ASV cuba ubah izin sendiri: grants=' || (select value::text from public.krew_state where key='grants');

  -- PEMILIK
  perform set_config('request.jwt.claims', json_build_object('sub',uo,'role','authenticated')::text, true);
  s := public.krew_get_state();
  r := r || E'\nPEMILIK leaves=' || (s->'leaves')::text || ' fin=' || (s->'fin')::text;

  raise exception 'KEPUTUSAN UJIAN (semua dibatalkan):%', r;
end $$;
