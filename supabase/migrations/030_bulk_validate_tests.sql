-- MEDIVO Task 5 / 030: tests for bulk validation. Rolled back at the end.
begin;

create or replace function public._b_act(p uuid) returns void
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

create or replace function public._b_owner() returns void
language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $f$;
grant execute on function public._b_act(uuid), public._b_owner() to public;

do $$
declare
  v_t uuid := '11111111-1111-1111-1111-111111111111';
  v_ph uuid; v_pu uuid; v_med uuid; v_utt uuid; v_mir uuid;
  b1 uuid; b2 uuid; b3 uuid; bu uuid; bm uuid; bexp uuid; brec uuid;
  r jsonb; n int;
begin
  select id into v_ph from auth.users where email = 'pharmacist@medivo.test';
  select id into v_pu from auth.users where email = 'purchaser@medivo.test';
  if v_ph is null or v_pu is null then raise exception 'Create the demo users first.'; end if;
  select id into v_med from public.medicines where tenant_id = v_t and product_code = 'NAPA500';
  select id into v_utt from public.branches where tenant_id = v_t and name = 'Uttara';
  select id into v_mir from public.branches where tenant_id = v_t and name = 'Mirpur';

  update public.profiles set all_branches = true, active = true where id in (v_ph, v_pu);
  delete from public.user_branches where user_id in (v_ph, v_pu);

  -- our own batches: three plain ones, one in Uttara and one in Mirpur, plus an expired and a recalled one
  perform public._b_act(v_ph);
  perform public.add_batch(v_med, v_utt, 'BV-1', 10, current_date + 60);
  perform public.add_batch(v_med, v_utt, 'BV-2', 10, current_date + 60);
  perform public.add_batch(v_med, v_utt, 'BV-3', 10, current_date + 60);
  perform public.add_batch(v_med, v_utt, 'BV-U', 10, current_date + 60);
  perform public.add_batch(v_med, v_mir, 'BV-M', 10, current_date + 60);
  perform public._b_owner();
  select id into b1 from public.batches where tenant_id = v_t and batch_code = 'BV-1';
  select id into b2 from public.batches where tenant_id = v_t and batch_code = 'BV-2';
  select id into b3 from public.batches where tenant_id = v_t and batch_code = 'BV-3';
  select id into bu from public.batches where tenant_id = v_t and batch_code = 'BV-U';
  select id into bm from public.batches where tenant_id = v_t and batch_code = 'BV-M';
  if b1 is null or b2 is null or b3 is null or bu is null or bm is null then
    raise exception 'The test batches were not created.';
  end if;
  perform set_config('medivo.restore', 'on', true);
  insert into public.batches (tenant_id, medicine_id, branch_id, batch_code, quantity, expires_on)
  values (v_t, v_med, v_utt, 'BV-EXP', 5, current_date - 2) returning id into bexp;
  insert into public.batches (tenant_id, medicine_id, branch_id, batch_code, quantity, expires_on, recalled)
  values (v_t, v_med, v_utt, 'BV-REC', 5, current_date + 40, true) returning id into brec;
  perform set_config('medivo.restore', 'off', true);

  -- A: good batches are validated, the others are skipped and counted
  perform public._b_act(v_ph);
  r := public.validate_batches(array[b1, b2, b3, bexp, brec, '00000000-0000-0000-0000-000000000000'::uuid]);
  if not (r ->> 'ok')::boolean or (r ->> 'validated')::int <> 3 or (r ->> 'skipped')::int <> 3 then
    raise exception 'FAIL A1: %', r;
  end if;
  select count(*) into n from public.batches where id in (b1, b2, b3) and validated;
  if n <> 3 then raise exception 'FAIL A2: % of 3 are validated', n; end if;
  select count(*) into n from public.batches where id in (bexp, brec) and validated;
  if n <> 0 then raise exception 'FAIL A3: an expired or recalled batch was validated'; end if;
  raise notice 'PASS A: three good batches validated, the expired, the recalled and the unknown one skipped';

  -- A2: the same call again has nothing left to do
  r := public.validate_batches(array[b1, b2, b3]);
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL A4: %', r; end if;
  raise notice 'PASS A2: validating the same batches again is refused (422)';

  -- B: a role that cannot validate stock is refused
  perform public._b_act(v_pu);
  r := public.validate_batches(array[bu]);
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL B: %', r; end if;
  raise notice 'PASS B: a purchaser cannot validate stock (403)';

  -- C: a pharmacist limited to Mirpur validates only the Mirpur batch
  perform public._b_owner();
  perform public.admin_set_user_branches('pharmacist@medivo.test', false, array['Mirpur']);
  perform public._b_act(v_ph);
  r := public.validate_batches(array[bu, bm]);
  if not (r ->> 'ok')::boolean or (r ->> 'validated')::int <> 1 or (r ->> 'skipped')::int <> 1 then
    raise exception 'FAIL C1: %', r;
  end if;
  perform public._b_owner();
  if (select validated from public.batches where id = bu) then raise exception 'FAIL C2: a batch of another branch was validated'; end if;
  if not (select validated from public.batches where id = bm) then raise exception 'FAIL C3: the Mirpur batch was not validated'; end if;
  raise notice 'PASS C: a branch-limited pharmacist validates only their own branch';

  -- D: limits
  perform public.admin_set_user_branches('pharmacist@medivo.test', true, '{}');
  perform public._b_act(v_ph);
  r := public.validate_batches((select array_agg(gen_random_uuid()) from generate_series(1, 501)));
  if (r ->> 'status')::int is distinct from 422 or (r ->> 'message') not like '%500%' then raise exception 'FAIL D1: %', r; end if;
  r := public.validate_batches('{}'::uuid[]);
  if (r ->> 'status')::int is distinct from 422 then raise exception 'FAIL D2: %', r; end if;
  raise notice 'PASS D: more than 500 batches or none at all is refused (422)';

  -- E: the audit chain holds the validations and is intact
  perform public._b_owner();
  select count(*) into n from public.audit_log where action = 'batches validated';
  if n < 2 then raise exception 'FAIL E1: only % validation entries', n; end if;
  r := public.admin_verify_audit_chain(v_t);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL E2: %', r; end if;
  raise notice 'PASS E: validations are in an intact audit chain';

  raise notice 'ALL BULK VALIDATE TESTS PASSED';
end $$;

rollback;