-- MEDIVO Step 11 / 018: onboarding and offboarding. Run from the SQL editor only
-- (owner). The app role cannot call these. Every action is written to the audit chain.

create or replace function public.admin_audit(p_tenant uuid, p_action text, p_detail jsonb)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  v_prev text;
  v_ts timestamptz := clock_timestamp();
begin
  perform pg_advisory_xact_lock(hashtext(p_tenant::text));
  select row_hash into v_prev from public.audit_log
   where tenant_id = p_tenant order by id desc limit 1;
  v_prev := coalesce(v_prev, repeat('0', 64));
  insert into public.audit_log (tenant_id, actor_id, actor_role, action, ok, detail, prev_hash, row_hash, created_at)
  values (p_tenant, null, null, p_action, true, p_detail, v_prev,
          public.audit_hash(v_prev, p_tenant, null, p_action, true, p_detail, v_ts), v_ts);
end $$;

create or replace function public.admin_create_tenant(p_name text) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_id uuid;
begin
  if p_name is null or btrim(p_name) = '' then
    raise exception 'A name is required.';
  end if;
  insert into public.tenants (name, require_mfa, require_mfa_for_recall)
  values (btrim(p_name), true, true) returning id into v_id;
  perform public.admin_audit(v_id, 'tenant created', jsonb_build_object('name', btrim(p_name)));
  return v_id;
end $$;

-- Create the user in the Supabase dashboard first (Authentication, Users), then link them here.
create or replace function public.admin_link_user(
  p_email text, p_full_name text, p_role public.user_role, p_tenant uuid
) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_id uuid;
begin
  select id into v_id from auth.users where lower(email) = lower(btrim(p_email));
  if v_id is null then
    raise exception 'No user with this email. Create it in the dashboard first.';
  end if;
  if p_full_name is null or btrim(p_full_name) = '' then
    raise exception 'A full name is required.';
  end if;
  if not exists (select 1 from public.tenants where id = p_tenant) then
    raise exception 'Unknown organisation.';
  end if;
  insert into public.profiles (id, tenant_id, full_name, role, active)
  values (v_id, p_tenant, btrim(p_full_name), p_role, true)
  on conflict (id) do update
    set tenant_id = excluded.tenant_id, full_name = excluded.full_name,
        role = excluded.role, active = true;
  perform public.admin_audit(p_tenant, 'user linked',
    jsonb_build_object('email', lower(btrim(p_email)), 'role', p_role));
  return jsonb_build_object('ok', true, 'user_id', v_id);
end $$;

-- A deactivated person is locked out at once: every database check needs an active profile.
create or replace function public.admin_set_user_active(p_email text, p_active boolean)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_id uuid;
  v_tenant uuid;
begin
  select u.id, p.tenant_id into v_id, v_tenant
    from auth.users u join public.profiles p on p.id = u.id
   where lower(u.email) = lower(btrim(p_email));
  if v_id is null then
    raise exception 'No linked user with this email.';
  end if;
  update public.profiles set active = p_active where id = v_id;
  perform public.admin_audit(v_tenant,
    case when p_active then 'user activated' else 'user deactivated' end,
    jsonb_build_object('email', lower(btrim(p_email))));
  return jsonb_build_object('ok', true, 'active', p_active);
end $$;

create or replace function public.admin_list_users() returns jsonb
language sql security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'email', u.email, 'name', p.full_name, 'role', p.role,
           'active', p.active, 'tenant', t.name) order by t.name, p.full_name), '[]'::jsonb)
    from public.profiles p
    join auth.users u on u.id = p.id
    join public.tenants t on t.id = p.tenant_id
$$;

revoke execute on function
  public.admin_audit(uuid, text, jsonb),
  public.admin_create_tenant(text),
  public.admin_link_user(text, text, public.user_role, uuid),
  public.admin_set_user_active(text, boolean),
  public.admin_list_users()
from public, anon, authenticated;