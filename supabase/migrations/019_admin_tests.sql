-- MEDIVO Step 11 / 019: tests for the admin functions. Rolled back at the end.
begin;

do $$
declare
  v_t uuid;
  v_mg uuid;
  r jsonb;
begin
  select id into v_mg from auth.users where email = 'manager@medivo.test';
  if v_mg is null then raise exception 'Create the demo users first.'; end if;

  v_t := public.admin_create_tenant('Temp chain');
  r := public.admin_link_user('manager@medivo.test', 'Temp Manager', 'branch_manager', v_t);
  if not (r ->> 'ok')::boolean then raise exception 'FAIL A: %', r; end if;
  raise notice 'PASS A: a user is linked to a new organisation';

  perform set_config('request.jwt.claim.sub', v_mg::text, true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_mg::text, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  r := public.my_access();
  if r ->> 'tenant_name' <> 'Temp chain' or r ->> 'role' <> 'branch_manager' then
    raise exception 'FAIL B: %', r;
  end if;
  raise notice 'PASS B: the user now sees the new organisation and role';
  execute 'reset role';

  perform public.admin_set_user_active('manager@medivo.test', false);
  execute 'set local role authenticated';
  r := public.my_access();
  if r is not null then raise exception 'FAIL C: a deactivated user still has access: %', r; end if;
  raise notice 'PASS C: a deactivated user is locked out at once';
  execute 'reset role';

  r := public.admin_verify_audit_chain(v_t);
  if not (r ->> 'ok')::boolean or (r ->> 'checked')::int <> 3 then raise exception 'FAIL D: %', r; end if;
  raise notice 'PASS D: all three admin actions are in an intact audit chain';

  execute 'set local role authenticated';
  begin
    perform public.admin_link_user('manager@medivo.test', 'X', 'pharmacist', v_t);
    raise exception 'FAIL E: the app role could call an admin function';
  exception when insufficient_privilege then
    raise notice 'PASS E: the app role cannot call the admin functions';
  end;
  execute 'reset role';

  begin
    perform public.admin_link_user('nobody-here@example.com', 'X', 'pharmacist', v_t);
    raise exception 'FAIL F: an unknown email was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    raise notice 'PASS F: an unknown email is refused';
  end;

  raise notice 'ALL ADMIN TESTS PASSED';
end $$;

rollback;