-- MEDIVO Task 2 / 024: tests for the admin functions. Rolled back at the end.
begin;

create or replace function public._a_act(p uuid) returns void
language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', p::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', p::text, 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint))
  )::text, true);
  execute 'set local role authenticated';
end $f$;

create or replace function public._a_owner() returns void
language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $f$;
grant execute on function public._a_act(uuid), public._a_owner() to public;

do $$
declare
  v_t uuid := '11111111-1111-1111-1111-111111111111';
  v_ph uuid; v_pu uuid; v_mg uuid;
  v_mir uuid; v_utt uuid; v_br uuid; v_med uuid;
  r jsonb; n int; e jsonb;
begin
  select id into v_ph from auth.users where email = 'pharmacist@medivo.test';
  select id into v_pu from auth.users where email = 'purchaser@medivo.test';
  select id into v_mg from auth.users where email = 'manager@medivo.test';
  if v_ph is null or v_pu is null or v_mg is null then raise exception 'Create the three demo users first.'; end if;
  select id into v_mir from public.branches where tenant_id = v_t and name = 'Mirpur';
  select id into v_utt from public.branches where tenant_id = v_t and name = 'Uttara';

  update public.profiles set all_branches = true, active = true where id in (v_ph, v_pu, v_mg);
  delete from public.user_branches where user_id in (v_ph, v_pu, v_mg);
  update public.profiles set role = 'admin' where id = v_mg;  -- inside this test only

  -- A: an administrator lists the people of their organisation
  perform public._a_act(v_mg);
  r := public.list_people();
  if jsonb_array_length(r) < 3
     or not exists (select 1 from jsonb_array_elements(r) x where x ->> 'email' = 'purchaser@medivo.test')
     or not exists (select 1 from jsonb_array_elements(r) x where (x ->> 'is_me')::boolean) then
    raise exception 'FAIL A: %', r;
  end if;
  raise notice 'PASS A: an administrator lists the people of their organisation';

  -- B: other roles cannot
  perform public._a_act(v_ph);
  if jsonb_array_length(public.list_people()) <> 0 then raise exception 'FAIL B1: a pharmacist can list people'; end if;
  r := public.link_person('x@example.com', 'X', 'pharmacist', true, '{}');
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL B2: %', r; end if;
  r := public.save_branch('Sneaky');
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL B3: %', r; end if;
  r := public.save_medicine('SNK1', 'Sneaky', 10, 1, 1);
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL B4: %', r; end if;
  raise notice 'PASS B: other roles cannot manage people, branches or medicines (403)';

  -- C: an unknown account and an already-added person
  perform public._a_act(v_mg);
  r := public.link_person('nobody-here@example.com', 'Nobody', 'pharmacist', true, '{}');
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL C1: %', r; end if;
  r := public.link_person('purchaser@medivo.test', 'Imran', 'purchaser', true, '{}');
  if (r ->> 'status')::int is distinct from 409 then raise exception 'FAIL C2: %', r; end if;
  raise notice 'PASS C: an unknown account (422) and an already-added person (409) are refused';

  -- D: change a person's branches
  r := public.update_person(v_pu, 'Imran Hossain', 'purchaser', true, false, array[v_mir]);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL D1: %', r; end if;
  select x into e from jsonb_array_elements(public.list_people()) x where x ->> 'email' = 'purchaser@medivo.test';
  if (e ->> 'all_branches')::boolean or jsonb_array_length(e -> 'branch_ids') <> 1 then raise exception 'FAIL D2: %', e; end if;
  perform public._a_act(v_pu);
  if (public.my_access() ->> 'all_branches')::boolean then raise exception 'FAIL D3: the person still sees every branch'; end if;
  raise notice 'PASS D: a person is limited to chosen branches, and the person sees the change';

  -- E: bad branch lists are refused
  perform public._a_act(v_mg);
  r := public.update_person(v_pu, 'Imran Hossain', 'purchaser', true, false, '{}');
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL E1: %', r; end if;
  r := public.update_person(v_pu, 'Imran Hossain', 'purchaser', true, false,
         array['00000000-0000-0000-0000-000000000000'::uuid]);
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL E2: %', r; end if;
  raise notice 'PASS E: an empty or unknown branch list is refused (422)';

  -- F: nobody locks themselves out
  r := public.update_person(v_mg, 'Rahim Uddin', 'pharmacist', true, true, '{}');
  if (r ->> 'status')::int is distinct from 409 then raise exception 'FAIL F1: %', r; end if;
  r := public.update_person(v_mg, 'Rahim Uddin', 'admin', false, true, '{}');
  if (r ->> 'status')::int is distinct from 409 then raise exception 'FAIL F2: %', r; end if;
  raise notice 'PASS F: an administrator cannot change their own role or switch themselves off (409)';

  -- G: a deactivated person is locked out
  r := public.update_person(v_ph, 'Nusrat Jahan', 'pharmacist', false, true, '{}');
  if not (r ->> 'ok')::boolean then raise exception 'FAIL G1: %', r; end if;
  perform public._a_act(v_ph);
  if public.my_access() is not null then raise exception 'FAIL G2: a deactivated person still has access'; end if;
  perform public._a_act(v_mg);
  r := public.update_person(v_ph, 'Nusrat Jahan', 'pharmacist', true, true, '{}');
  if not (r ->> 'ok')::boolean then raise exception 'FAIL G3: %', r; end if;
  raise notice 'PASS G: switching a person off locks them out, switching on restores access';

  -- H: branches
  r := public.save_branch('Banani');
  if not (r ->> 'ok')::boolean then raise exception 'FAIL H1: %', r; end if;
  v_br := (r ->> 'id')::uuid;
  r := public.save_branch('Banani');
  if (r ->> 'status')::int is distinct from 409 then raise exception 'FAIL H2: %', r; end if;
  r := public.save_branch('   ');
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL H3: %', r; end if;
  r := public.save_branch('Banani East', v_br);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL H4: %', r; end if;
  select count(*) into n from public.branches where name = 'Banani East';
  if n <> 1 then raise exception 'FAIL H5: the renamed branch is not visible'; end if;
  raise notice 'PASS H: a branch is added, a duplicate refused (409), a blank name refused (422), a rename works';

  -- I: medicines
  r := public.save_medicine('pan20', 'Pantonix 20mg', 30, 7.5, 4);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL I1: %', r; end if;
  v_med := (r ->> 'id')::uuid;
  r := public.save_medicine('PAN20', 'Other', 10, 1, 1);
  if (r ->> 'status')::int is distinct from 409 then raise exception 'FAIL I2: %', r; end if;
  r := public.save_medicine('PAN21', 'Bad pack', 0, 1, 1);
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL I3: %', r; end if;
  r := public.save_medicine('PAN20', 'Pantonix 20mg', 30, 8, 5, v_med);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL I4: %', r; end if;
  if (select unit_price from public.medicines where id = v_med) <> 8 then raise exception 'FAIL I5: the price did not change'; end if;
  r := public.save_medicine('PAN99', 'Pantonix 20mg', 30, 8, 5, v_med);
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL I6: the code changed: %', r; end if;
  raise notice 'PASS I: a medicine is added (code in capitals), a duplicate (409) and bad values (422) are refused, the price can change, the code cannot';

  -- J: every change is in an intact audit chain
  select count(*) into n from public.audit_log
   where action in ('person updated', 'branch added', 'branch renamed', 'medicine added', 'medicine updated');
  if n < 5 then raise exception 'FAIL J1: only % admin entries', n; end if;
  perform public._a_owner();
  r := public.admin_verify_audit_chain(v_t);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL J2: %', r; end if;
  raise notice 'PASS J: admin changes are in an intact audit chain';

  raise notice 'ALL ADMIN SCREEN TESTS PASSED';
end $$;

rollback;