-- MEDIVO Task 4 / 027: the savings report.
-- One function that adds everything up inside the database, so the app only shows numbers.
-- Head-office people only (they see every branch). Money = quantity x unit price.
--   exposure : stock on the shelf now, by how close it is to expiry
--   plans    : estimated loss avoided by approved plans (what the plan said)
--   outcomes : realized loss avoided (what the pharmacist recorded)

create or replace function public.savings_report(p_days integer default 365)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := public.auth_tenant();
  v_days integer := greatest(1, least(coalesce(p_days, 365), 3650));
  v_since timestamptz;
  v_exposure jsonb;
  v_branch jsonb;
  v_med jsonb;
  v_plans jsonb;
  v_orders numeric;
  v_tn integer;
  v_tv numeric;
  v_on integer;
  v_ob numeric;
  v_op numeric;
  v_cycles jsonb;
begin
  if v_tenant is null then
    return jsonb_build_object('ok', false, 'status', 403, 'message', 'No access.');
  end if;
  if not (public.has_permission('view_overview') and public.has_all_branches()) then
    return public._deny(403, 'Your role cannot view the savings report.', 'savings_report');
  end if;
  v_since := now() - make_interval(days => v_days);

  select jsonb_build_object(
           'expired', coalesce(sum(x.value) filter (where not x.recalled and x.days_left <= 0), 0),
           'd30', coalesce(sum(x.value) filter (where not x.recalled and x.days_left between 1 and 30), 0),
           'd90', coalesce(sum(x.value) filter (where not x.recalled and x.days_left between 31 and 90), 0),
           'over90', coalesce(sum(x.value) filter (where not x.recalled and x.days_left > 90), 0),
           'recalled', coalesce(sum(x.value) filter (where x.recalled), 0),
           'expired_batches', count(*) filter (where not x.recalled and x.days_left <= 0),
           'd30_batches', count(*) filter (where not x.recalled and x.days_left between 1 and 30),
           'd90_batches', count(*) filter (where not x.recalled and x.days_left between 31 and 90))
    into v_exposure
    from (select b.recalled, b.quantity * m.unit_price as value, (b.expires_on - current_date) as days_left
            from public.batches b
            join public.medicines m on m.id = b.medicine_id and m.tenant_id = b.tenant_id
           where b.tenant_id = v_tenant and b.quantity > 0) x;

  select coalesce(jsonb_agg(jsonb_build_object('name', q.name, 'at_risk', q.at_risk, 'expired', q.expired)
                            order by q.at_risk desc, q.name), '[]'::jsonb)
    into v_branch
    from (select br.name,
                 coalesce(sum(b.quantity * m.unit_price) filter (where not b.recalled and (b.expires_on - current_date) <= 90), 0) as at_risk,
                 coalesce(sum(b.quantity * m.unit_price) filter (where not b.recalled and (b.expires_on - current_date) <= 0), 0) as expired
            from public.batches b
            join public.medicines m on m.id = b.medicine_id and m.tenant_id = b.tenant_id
            join public.branches br on br.id = b.branch_id and br.tenant_id = b.tenant_id
           where b.tenant_id = v_tenant and b.quantity > 0
           group by br.id, br.name
          having coalesce(sum(b.quantity * m.unit_price) filter (where not b.recalled and (b.expires_on - current_date) <= 90), 0) > 0
           order by 2 desc, 1
           limit 6) q;

  select coalesce(jsonb_agg(jsonb_build_object('name', q.name, 'at_risk', q.at_risk, 'expired', q.expired)
                            order by q.at_risk desc, q.name), '[]'::jsonb)
    into v_med
    from (select m.name,
                 coalesce(sum(b.quantity * m.unit_price) filter (where not b.recalled and (b.expires_on - current_date) <= 90), 0) as at_risk,
                 coalesce(sum(b.quantity * m.unit_price) filter (where not b.recalled and (b.expires_on - current_date) <= 0), 0) as expired
            from public.batches b
            join public.medicines m on m.id = b.medicine_id and m.tenant_id = b.tenant_id
           where b.tenant_id = v_tenant and b.quantity > 0
           group by m.id, m.name
          having coalesce(sum(b.quantity * m.unit_price) filter (where not b.recalled and (b.expires_on - current_date) <= 90), 0) > 0
           order by 2 desc, 1
           limit 6) q;

  select jsonb_build_object(
           'total', count(*),
           'approved', count(*) filter (where p.state = 'approved'),
           'estimated_saved', coalesce(sum(p.risk_before - p.risk_after) filter (where p.state = 'approved'), 0),
           'estimated_before', coalesce(sum(p.risk_before) filter (where p.state = 'approved'), 0))
    into v_plans
    from public.stock_plans p
   where p.tenant_id = v_tenant and p.created_at >= v_since;

  select coalesce(sum(case when (o.value ->> 'cost') ~ '^[0-9]+(\.[0-9]+)?$' then (o.value ->> 'cost')::numeric else 0 end), 0)
    into v_orders
    from public.stock_plans p, jsonb_array_elements(p.orders) o
   where p.tenant_id = v_tenant and p.state = 'approved' and p.created_at >= v_since
     and jsonb_typeof(o.value) = 'object';

  select count(*), coalesce(sum(t.quantity * m.unit_price), 0)
    into v_tn, v_tv
    from public.transfers t
    join public.medicines m on m.id = t.medicine_id and m.tenant_id = t.tenant_id
   where t.tenant_id = v_tenant and t.state = 'approved'
     and coalesce(t.decided_at, t.created_at) >= v_since;

  select count(*), coalesce(sum(baseline_cost), 0), coalesce(sum(plan_cost), 0)
    into v_on, v_ob, v_op
    from public.outcomes
   where tenant_id = v_tenant and created_at >= v_since;

  select coalesce(jsonb_agg(jsonb_build_object(
           'label', o.cycle_label, 'baseline', o.baseline_cost, 'plan', o.plan_cost,
           'created_at', o.created_at) order by o.created_at desc), '[]'::jsonb)
    into v_cycles
    from (select * from public.outcomes
           where tenant_id = v_tenant and created_at >= v_since
           order by created_at desc limit 12) o;

  return jsonb_build_object(
    'ok', true,
    'generated_at', now(),
    'days', v_days,
    'exposure', v_exposure,
    'by_branch', v_branch,
    'by_medicine', v_med,
    'plans', v_plans || jsonb_build_object('orders_value', v_orders),
    'transfers', jsonb_build_object('approved', v_tn, 'value', v_tv),
    'outcomes', jsonb_build_object('count', v_on, 'baseline', v_ob, 'plan', v_op, 'cycles', v_cycles));
end $$;

revoke execute on function public.savings_report(integer) from public, anon;
grant execute on function public.savings_report(integer) to authenticated;

notify pgrst, 'reload schema';