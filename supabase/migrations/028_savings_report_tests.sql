-- MEDIVO Task 4 / 028: tests for the savings report. Rolled back at the end.
begin;

create or replace function public._v_act(p uuid) returns void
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

create or replace function public._v_owner() returns void
language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
end $f$;
grant execute on function public._v_act(uuid), public._v_owner() to public;

do $$
declare
  v_t2 uuid := gen_random_uuid();
  v_pu uuid; v_med uuid; v_b1 uuid; v_b2 uuid;
  v_p1 uuid; v_p2 uuid; v_batch uuid;
  r jsonb;
begin
  select id into v_pu from auth.users where email = 'purchaser@medivo.test';
  if v_pu is null then raise exception 'Create the demo users first.'; end if;

  -- A separate organisation with numbers we know exactly (price 10 per unit).
  insert into public.tenants (id, name) values (v_t2, 'Savings test chain');
  insert into public.branches (tenant_id, name) values (v_t2, 'Sav B1') returning id into v_b1;
  insert into public.branches (tenant_id, name) values (v_t2, 'Sav B2') returning id into v_b2;
  insert into public.medicines (tenant_id, product_code, name, pack_size, unit_price, lead_time_days)
  values (v_t2, 'TSAV1', 'Savings test 10mg', 10, 10, 3) returning id into v_med;

  perform set_config('medivo.restore', 'on', true);   -- lets the expired batch in
  insert into public.batches (tenant_id, medicine_id, branch_id, batch_code, quantity, expires_on, recalled) values
    (v_t2, v_med, v_b1, 'SAV-EXP', 5, current_date - 3, false),     -- expired:  value 50
    (v_t2, v_med, v_b1, 'SAV-30', 10, current_date + 20, false),    -- 30 days:  value 100
    (v_t2, v_med, v_b2, 'SAV-90', 20, current_date + 60, false),    -- 90 days:  value 200
    (v_t2, v_med, v_b2, 'SAV-LONG', 30, current_date + 200, false), -- over 90:  value 300
    (v_t2, v_med, v_b1, 'SAV-REC', 7, current_date + 50, true),     -- recalled: value 70
    (v_t2, v_med, v_b1, 'SAV-ZERO', 0, current_date + 10, false);   -- empty, ignored
  perform set_config('medivo.restore', 'off', true);

  insert into public.stock_plans (tenant_id, state, risk_before, risk_after, orders, approved_at, revision,
                                  horizon_days, source, input_hash)
  values (v_t2, 'approved', 1000, 400, '[{"cost": 120}, {"cost": 30}, {"note": "x"}]'::jsonb, now(), 1,
          14, 'model', 'sav-1') returning id into v_p1;
  insert into public.stock_plans (tenant_id, state, risk_before, risk_after, orders, horizon_days, source, input_hash)
  values (v_t2, 'draft', 500, 100, '[]'::jsonb, 14, 'model', 'sav-2') returning id into v_p2;
  insert into public.stock_plans (tenant_id, state, risk_before, risk_after, orders, approved_at, revision,
                                  horizon_days, source, input_hash, created_at)
  values (v_t2, 'approved', 100, 0, '[]'::jsonb, now() - interval '400 days', 1,
          14, 'model', 'sav-3', now() - interval '400 days');

  select id into v_batch from public.batches where tenant_id = v_t2 and batch_code = 'SAV-90';
  insert into public.transfers (tenant_id, plan_id, medicine_id, batch_id, from_branch_id, to_branch_id, quantity, state, decided_at)
  values (v_t2, v_p1, v_med, v_batch, v_b2, v_b1, 100, 'approved', now()),
         (v_t2, v_p1, v_med, v_batch, v_b2, v_b1, 10, 'pending', null);

  insert into public.outcomes (tenant_id, plan_id, cycle_label, baseline_cost, plan_cost) values
    (v_t2, v_p1, 'Cycle A', 1000, 400),
    (v_t2, v_p2, 'Cycle B', 500, 300);

  update public.profiles set tenant_id = v_t2, all_branches = true, active = true where id = v_pu;  -- test only
  perform public._v_act(v_pu);
  r := public.savings_report(365);

  -- A: stock value by how close it is to expiry (recalled and empty batches kept out)
  if not (r ->> 'ok')::boolean
     or (r #>> '{exposure,expired}')::numeric <> 50
     or (r #>> '{exposure,d30}')::numeric <> 100
     or (r #>> '{exposure,d90}')::numeric <> 200
     or (r #>> '{exposure,over90}')::numeric <> 300
     or (r #>> '{exposure,recalled}')::numeric <> 70
     or (r #>> '{exposure,expired_batches}')::int <> 1 then
    raise exception 'FAIL A: %', r -> 'exposure';
  end if;
  raise notice 'PASS A: stock value is split by expiry, recalled and empty batches are kept apart';

  -- B: where the risk is, biggest first
  if jsonb_array_length(r -> 'by_branch') <> 2
     or r #>> '{by_branch,0,name}' <> 'Sav B2' or (r #>> '{by_branch,0,at_risk}')::numeric <> 200
     or r #>> '{by_branch,1,name}' <> 'Sav B1' or (r #>> '{by_branch,1,at_risk}')::numeric <> 150
     or (r #>> '{by_branch,1,expired}')::numeric <> 50
     or jsonb_array_length(r -> 'by_medicine') <> 1
     or (r #>> '{by_medicine,0,at_risk}')::numeric <> 350 then
    raise exception 'FAIL B: %', r;
  end if;
  raise notice 'PASS B: risk by branch and by medicine, biggest first';

  -- C: plans and transfers (only approved ones count)
  if (r #>> '{plans,total}')::int <> 2 or (r #>> '{plans,approved}')::int <> 1
     or (r #>> '{plans,estimated_saved}')::numeric <> 600
     or (r #>> '{plans,orders_value}')::numeric <> 150
     or (r #>> '{transfers,approved}')::int <> 1 or (r #>> '{transfers,value}')::numeric <> 1000 then
    raise exception 'FAIL C: %', r;
  end if;
  raise notice 'PASS C: only approved plans and transfers are counted';

  -- D: realized outcomes
  if (r #>> '{outcomes,count}')::int <> 2
     or (r #>> '{outcomes,baseline}')::numeric <> 1500
     or (r #>> '{outcomes,plan}')::numeric <> 700
     or jsonb_array_length(r #> '{outcomes,cycles}') <> 2 then
    raise exception 'FAIL D: %', r -> 'outcomes';
  end if;
  raise notice 'PASS D: realized outcomes add up (1500 down to 700)';

  -- E: the period decides which plans count
  r := public.savings_report(3650);
  if (r #>> '{plans,total}')::int <> 3 or (r #>> '{plans,estimated_saved}')::numeric <> 700 then
    raise exception 'FAIL E: %', r -> 'plans';
  end if;
  raise notice 'PASS E: a longer period includes older plans';

  -- F: a person limited to some branches is refused
  perform public._v_owner();
  update public.profiles set all_branches = false where id = v_pu;
  perform public._v_act(v_pu);
  r := public.savings_report(365);
  if (r ->> 'status')::int is distinct from 403 then raise exception 'FAIL F: %', r; end if;
  raise notice 'PASS F: a branch-limited person cannot see the report (403)';

  -- G: only the organisation's own data, and the audit chain stays intact
  perform public._v_owner();
  r := public.admin_verify_audit_chain(v_t2);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL G: %', r; end if;
  raise notice 'PASS G: the refusal is in an intact audit chain';

  raise notice 'ALL SAVINGS REPORT TESTS PASSED';
end $$;

rollback;