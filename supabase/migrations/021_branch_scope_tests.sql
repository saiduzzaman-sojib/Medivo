-- MEDIVO Task 1 / 021: tests for branch-wise access. Rolled back at the end.
begin;

create or replace function public._s_act(p uuid) returns void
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

-- Back to the database owner, with no signed-in user left over.
create or replace function public._s_owner() returns void
language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $f$;
grant execute on function public._s_act(uuid), public._s_owner() to public;

do $$
declare
  v_t uuid := '11111111-1111-1111-1111-111111111111';
  v_ph uuid; v_pu uuid; v_mg uuid;
  v_utt uuid; v_mir uuid; v_dha uuid;
  v_med uuid; v_batch uuid; v_plan uuid; v_tr uuid; v_ver int;
  r jsonb; n int;
begin
  select id into v_ph from auth.users where email = 'pharmacist@medivo.test';
  select id into v_pu from auth.users where email = 'purchaser@medivo.test';
  select id into v_mg from auth.users where email = 'manager@medivo.test';
  if v_ph is null or v_pu is null or v_mg is null then
    raise exception 'Create the three demo users first.';
  end if;
  select id into v_utt from public.branches where tenant_id = v_t and name = 'Uttara';
  select id into v_mir from public.branches where tenant_id = v_t and name = 'Mirpur';
  select id into v_dha from public.branches where tenant_id = v_t and name = 'Dhanmondi';
  select id into v_med from public.medicines where tenant_id = v_t and product_code = 'NAPA500';

  -- Start from a known state, with test rows of our own.
  update public.profiles set all_branches = true where id in (v_ph, v_pu, v_mg);
  delete from public.user_branches where user_id in (v_ph, v_pu, v_mg);
  insert into public.batches (tenant_id, medicine_id, branch_id, batch_code, quantity, expires_on)
  values (v_t, v_med, v_utt, 'SCOPE-T1', 500, current_date + 60) returning id into v_batch;
  insert into public.stock_plans (tenant_id) values (v_t) returning id into v_plan;
  insert into public.transfers (tenant_id, plan_id, medicine_id, batch_id, from_branch_id, to_branch_id, quantity)
  values (v_t, v_plan, v_med, v_batch, v_utt, v_mir, 100) returning id into v_tr;
  select version into v_ver from public.stock_plans where id = v_plan;

  -- A: a manager limited to Uttara sees only Uttara
  perform public.admin_set_user_branches('manager@medivo.test', false, array['Uttara']);
  perform public._s_act(v_mg);
  select count(*) into n from public.branches;
  if n <> 1 then raise exception 'FAIL A1: % branches visible', n; end if;
  select count(*) into n from public.batches where branch_id <> v_utt;
  if n <> 0 then raise exception 'FAIL A2: batches of other branches are visible'; end if;
  select count(*) into n from public.stock_plans;
  if n <> 0 then raise exception 'FAIL A3: plans are visible to a branch-limited person'; end if;
  select count(*) into n from public.transfers where from_branch_id <> v_utt and to_branch_id <> v_utt;
  if n <> 0 then raise exception 'FAIL A4: transfers of other branches are visible'; end if;
  select count(*) into n from public.transfers where id = v_tr;
  if n <> 1 then raise exception 'FAIL A5: the manager cannot see a transfer that leaves Uttara'; end if;
  raise notice 'PASS A: a branch-limited manager sees only their branch and its transfers';

  -- K: the app is told the branch access
  r := public.my_access();
  if (r ->> 'all_branches')::boolean or jsonb_array_length(r -> 'branches') <> 1
     or r -> 'branches' -> 0 ->> 'name' <> 'Uttara' then
    raise exception 'FAIL K: %', r;
  end if;
  raise notice 'PASS K: my_access reports the branch access';

  -- B: a manager of the receiving branch cannot decide a transfer
  perform public._s_owner();
  perform public.admin_set_user_branches('manager@medivo.test', false, array['Mirpur']);
  perform public._s_act(v_mg);
  select count(*) into n from public.transfers where id = v_tr;
  if n <> 1 then raise exception 'FAIL B1: the receiving branch should see the transfer'; end if;
  begin
    r := public.decide_transfer(v_tr, false);
    raise exception 'FAIL B2: a transfer was decided from the receiving branch: %', r;
  exception when sqlstate 'PT403' then
    raise notice 'PASS B: only the sending branch decides a transfer';
  end;

  -- C: the manager of the sending branch can
  perform public._s_owner();
  perform public.admin_set_user_branches('manager@medivo.test', false, array['Uttara']);
  perform public._s_act(v_mg);
  r := public.decide_transfer(v_tr, false);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL C: %', r; end if;
  raise notice 'PASS C: the sending branch manager decides the transfer';

  -- D: a pharmacist limited to Mirpur cannot add stock to another branch
  perform public._s_owner();
  perform public.admin_set_user_branches('pharmacist@medivo.test', false, array['Mirpur']);
  perform public._s_act(v_ph);
  begin
    r := public.add_batch(v_med, v_dha, 'SCOPE-D1', 10, current_date + 30);
    raise exception 'FAIL D1: a batch was added to another branch: %', r;
  exception when sqlstate 'PT403' then
    null;
  end;
  r := public.add_batch(v_med, v_mir, 'SCOPE-D2', 10, current_date + 30);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL D2: %', r; end if;
  raise notice 'PASS D: stock can only be added to the person''s own branches';

  -- E: an import keeps the own branch and rejects the other
  r := public.import_sales(jsonb_build_array(
         jsonb_build_object('date', to_char(current_date - 1, 'YYYY-MM-DD'), 'branch', 'Mirpur',
                            'product_code', 'ORS', 'quantity', '5'),
         jsonb_build_object('date', to_char(current_date - 1, 'YYYY-MM-DD'), 'branch', 'Uttara',
                            'product_code', 'NAPA500', 'quantity', '5')), md5(random()::text));
  if (r ->> 'accepted')::int <> 1 or (r ->> 'rejected')::int <> 1 then raise exception 'FAIL E: %', r; end if;
  raise notice 'PASS E: an import keeps own-branch rows and rejects the rest';

  -- F: a branch-limited person cannot generate a plan
  r := public.create_plan(14, 'model', md5(random()::text), '[]'::jsonb, '[]'::jsonb, 0, 0, '[]'::jsonb);
  if (r ->> 'ok')::boolean then raise exception 'FAIL F: a plan was created: %', r; end if;
  raise notice 'PASS F: plans need head-office access';

  -- H: the data freshness list shows only their branch
  if jsonb_array_length(public.sales_freshness()) <> 1 then
    raise exception 'FAIL H: %', public.sales_freshness();
  end if;
  raise notice 'PASS H: data freshness lists only the person''s branch';

  -- I: forecast runs are limited to their branch
  begin
    r := public.start_forecast_run(v_med, v_utt, 7, 'model', md5(random()::text));
    raise exception 'FAIL I1: a forecast run was created for another branch: %', r;
  exception when sqlstate 'PT403' then
    null;
  end;
  r := public.start_forecast_run(v_med, v_mir, 7, 'model', md5(random()::text));
  if not (r ->> 'ok')::boolean then raise exception 'FAIL I2: %', r; end if;
  raise notice 'PASS I: forecast runs are limited to the person''s branches';

  -- G: a branch-limited purchaser cannot review a plan
  perform public._s_owner();
  perform public.admin_set_user_branches('purchaser@medivo.test', false, array['Mirpur']);
  perform public._s_act(v_pu);
  begin
    r := public.review_plan(v_plan, v_ver);
    raise exception 'FAIL G: a plan was reviewed by a branch-limited person: %', r;
  exception when sqlstate 'PT403' then
    raise notice 'PASS G: reviewing a plan needs head-office access';
  end;

  -- J: a branch-limited person sees only their own audit entries
  perform public._s_owner();
  perform public.admin_set_user_branches('purchaser@medivo.test', true, '{}');
  perform public._s_act(v_pu);
  r := public.add_batch(v_med, v_dha, 'SCOPE-J1', 5, current_date + 30);  -- refused, and audited
  if (r ->> 'ok')::boolean then raise exception 'FAIL J1: %', r; end if;
  select count(*) into n from public.audit_log where actor_id = v_pu;
  if n < 1 then raise exception 'FAIL J2: an all-branches person should see their own entries'; end if;
  perform public._s_act(v_ph);
  select count(*) into n from public.audit_log where actor_id is distinct from v_ph;
  if n <> 0 then raise exception 'FAIL J3: % entries of other people are visible', n; end if;
  raise notice 'PASS J: a branch-limited person sees only their own audit entries';

  -- L: the database owner is not limited
  perform public._s_owner();
  update public.batches set quantity = quantity where id = v_batch;
  update public.stock_plans set moves = moves where id = v_plan;
  raise notice 'PASS L: owner statements are not limited';

  -- M: the owner tool refuses bad input
  begin
    perform public.admin_set_user_branches('manager@medivo.test', false, '{}');
    raise exception 'FAIL M1: an empty branch list was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    perform public.admin_set_user_branches('manager@medivo.test', false, array['Nowhere']);
    raise exception 'FAIL M2: an unknown branch was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  raise notice 'PASS M: the owner tool refuses an empty or unknown branch list';

  raise notice 'ALL BRANCH SCOPE TESTS PASSED';
end $$;

rollback;