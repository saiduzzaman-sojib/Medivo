-- MEDIVO Task 3 / 026: tests for the import tools. Rolled back at the end.
begin;

create or replace function public._i_act(p uuid) returns void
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

create or replace function public._i_owner() returns void
language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $f$;
grant execute on function public._i_act(uuid), public._i_owner() to public;

do $$
declare
  v_t uuid := '11111111-1111-1111-1111-111111111111';
  v_ph uuid; v_pu uuid; v_mg uuid; v_med uuid; v_mir uuid;
  r jsonb; n int; n2 int;
begin
  select id into v_ph from auth.users where email = 'pharmacist@medivo.test';
  select id into v_pu from auth.users where email = 'purchaser@medivo.test';
  select id into v_mg from auth.users where email = 'manager@medivo.test';
  if v_ph is null or v_pu is null or v_mg is null then raise exception 'Create the three demo users first.'; end if;
  select id into v_med from public.medicines where tenant_id = v_t and product_code = 'NAPA500';
  select id into v_mir from public.branches where tenant_id = v_t and name = 'Mirpur';

  update public.profiles set all_branches = true, active = true where id in (v_ph, v_pu, v_mg);
  delete from public.user_branches where user_id in (v_ph, v_pu, v_mg);

  -- A: opening stock, good rows in and bad rows refused one by one
  perform public._i_act(v_ph);
  r := public.import_batches(jsonb_build_array(
    jsonb_build_object('product_code', 'NAPA500', 'branch', 'Uttara', 'batch_code', 'IMP-1', 'quantity', '100',
                       'expires', to_char(current_date + 90, 'YYYY-MM-DD')),
    jsonb_build_object('product_code', 'napa500', 'branch', 'mirpur', 'batch_code', 'IMP-2', 'quantity', '50',
                       'expires', to_char(current_date + 120, 'YYYY-MM-DD')),
    jsonb_build_object('product_code', 'NAPA500', 'branch', 'Uttara', 'batch_code', 'IMP-3', 'quantity', '10',
                       'expires', to_char(current_date - 5, 'YYYY-MM-DD')),
    jsonb_build_object('product_code', 'NOPE', 'branch', 'Uttara', 'batch_code', 'IMP-4', 'quantity', '10',
                       'expires', to_char(current_date + 50, 'YYYY-MM-DD')),
    jsonb_build_object('product_code', 'NAPA500', 'branch', 'Nowhere', 'batch_code', 'IMP-5', 'quantity', '10',
                       'expires', to_char(current_date + 50, 'YYYY-MM-DD')),
    jsonb_build_object('product_code', 'NAPA500', 'branch', 'Uttara', 'batch_code', 'IMP-1', 'quantity', '100',
                       'expires', to_char(current_date + 90, 'YYYY-MM-DD'))));
  if (r ->> 'added')::int <> 2 or (r ->> 'rejected')::int <> 4 or jsonb_array_length(r -> 'errors') <> 4 then
    raise exception 'FAIL A1: %', r;
  end if;
  select count(*) into n from public.batches where batch_code in ('IMP-1', 'IMP-2');
  if n <> 2 then raise exception 'FAIL A2: % batches exist', n; end if;
  select count(*) into n from public.batches where batch_code in ('IMP-3', 'IMP-4', 'IMP-5');
  if n <> 0 then raise exception 'FAIL A3: a bad row was saved'; end if;
  raise notice 'PASS A: good stock rows go in, expired, unknown and duplicate rows are refused one by one';

  -- B: a role that cannot add batches is refused
  perform public._i_act(v_pu);
  r := public.import_batches(jsonb_build_array(
    jsonb_build_object('product_code', 'NAPA500', 'branch', 'Uttara', 'batch_code', 'IMP-9', 'quantity', '5',
                       'expires', to_char(current_date + 60, 'YYYY-MM-DD'))));
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL B: %', r; end if;
  raise notice 'PASS B: a purchaser cannot import stock (403)';

  -- C: the medicine list: add, update, refuse
  perform public._i_owner();
  update public.profiles set role = 'admin' where id = v_mg;   -- inside this test only
  perform public._i_act(v_mg);
  r := public.import_medicines(jsonb_build_array(
    jsonb_build_object('code', 'IMPM1', 'name', 'Alpha 10mg', 'pack', '30', 'price', '5', 'lead', '4'),
    jsonb_build_object('code', 'impm2', 'name', 'Beta 20mg', 'pack', '10', 'price', '2.5', 'lead', ''),
    jsonb_build_object('code', 'NAPA500', 'name', 'Napa Changed', 'pack', '10', 'price', '1.5', 'lead', '2'),
    jsonb_build_object('code', 'IMPM1', 'name', 'Duplicate', 'pack', '1', 'price', '1', 'lead', '1'),
    jsonb_build_object('code', 'IMPX', 'name', 'Bad pack', 'pack', '0', 'price', '1', 'lead', '1')));
  if (r ->> 'added')::int <> 2 or (r ->> 'updated')::int <> 1 or (r ->> 'rejected')::int <> 2
     or jsonb_array_length(r -> 'errors') <> 2 then
    raise exception 'FAIL C1: %', r;
  end if;
  if (select lead_time_days from public.medicines where tenant_id = v_t and product_code = 'IMPM2') <> 3 then
    raise exception 'FAIL C2: the default lead time was not applied';
  end if;
  if (select name from public.medicines where tenant_id = v_t and product_code = 'NAPA500') <> 'Napa Changed' then
    raise exception 'FAIL C3: the existing medicine was not updated';
  end if;
  raise notice 'PASS C: new medicines are added (code in capitals, default lead time), changed ones updated, bad and repeated rows refused';

  r := public.import_medicines(jsonb_build_array(
    jsonb_build_object('code', 'IMPM1', 'name', 'Alpha 10mg', 'pack', '30', 'price', '5', 'lead', '4')));
  if (r ->> 'unchanged')::int <> 1 or (r ->> 'added')::int <> 0 or (r ->> 'updated')::int <> 0 then
    raise exception 'FAIL C4: %', r;
  end if;
  raise notice 'PASS C2: the same list again changes nothing';

  -- D: other roles cannot import medicines
  perform public._i_act(v_ph);
  r := public.import_medicines(jsonb_build_array(
    jsonb_build_object('code', 'SNK1', 'name', 'Sneaky', 'pack', '1', 'price', '1', 'lead', '1')));
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL D: %', r; end if;
  raise notice 'PASS D: a pharmacist cannot import the medicine list (403)';

  -- E: sales rows through the table import, and the same data again adds nothing
  r := public.import_sales_table(jsonb_build_array(
    jsonb_build_object('date', to_char(current_date - 1, 'YYYY-MM-DD'), 'branch', 'Mirpur',
                       'product_code', 'NAPA500', 'quantity', '7'),
    jsonb_build_object('date', to_char(current_date - 2, 'YYYY-MM-DD'), 'branch', 'Mirpur',
                       'product_code', 'NAPA500', 'quantity', '9')), 'fp-' || md5('task3-test'));
  if (r ->> 'accepted')::int <> 2 then raise exception 'FAIL E1: %', r; end if;
  select count(*) into n from public.medicine_sales
   where tenant_id = v_t and medicine_id = v_med and branch_id = v_mir
     and day in (current_date - 1, current_date - 2);
  r := public.import_sales_table(jsonb_build_array(
    jsonb_build_object('date', to_char(current_date - 1, 'YYYY-MM-DD'), 'branch', 'Mirpur',
                       'product_code', 'NAPA500', 'quantity', '7'),
    jsonb_build_object('date', to_char(current_date - 2, 'YYYY-MM-DD'), 'branch', 'Mirpur',
                       'product_code', 'NAPA500', 'quantity', '9')), 'fp-' || md5('task3-test'));
  select count(*) into n2 from public.medicine_sales
   where tenant_id = v_t and medicine_id = v_med and branch_id = v_mir
     and day in (current_date - 1, current_date - 2);
  if n <> 2 or n2 <> n then raise exception 'FAIL E2: % rows, then % rows', n, n2; end if;
  raise notice 'PASS E: sales rows go in, the same data again does not add rows';

  -- F: every import is in an intact audit chain
  perform public._i_owner();
  select count(*) into n from public.audit_log where action in ('batches imported', 'medicines imported');
  if n < 3 then raise exception 'FAIL F1: only % import entries', n; end if;
  r := public.admin_verify_audit_chain(v_t);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL F2: %', r; end if;
  raise notice 'PASS F: imports are in an intact audit chain';

  raise notice 'ALL IMPORT TOOL TESTS PASSED';
end $$;

rollback;