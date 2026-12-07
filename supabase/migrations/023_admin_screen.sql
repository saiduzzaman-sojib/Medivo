-- MEDIVO Task 2 / 023: administration from the app.
-- Only people whose role has the manage_* permissions can call these functions.
-- Each one checks the role, stays inside the caller's organisation, and writes an
-- audit entry. Creating a sign-in account is not here: that needs the service key,
-- which never belongs in the app.

insert into public.role_permissions (role, permission) values
  ('admin', 'view_overview'),
  ('admin', 'view_audit'),
  ('admin', 'manage_people'),
  ('admin', 'manage_branches'),
  ('admin', 'manage_medicines')
on conflict do nothing;

create or replace function public.list_people() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_tenant uuid := public.auth_tenant();
begin
  if not public.has_permission('manage_people') then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'user_id', p.id,
             'email', u.email,
             'name', p.full_name,
             'role', p.role,
             'active', p.active,
             'all_branches', p.all_branches,
             'branch_ids', case when p.all_branches then '[]'::jsonb
                                else coalesce((select jsonb_agg(ub.branch_id)
                                                 from public.user_branches ub
                                                where ub.user_id = p.id), '[]'::jsonb) end,
             'is_me', p.id = auth.uid()) order by p.full_name)
      from public.profiles p
      join auth.users u on u.id = p.id
     where p.tenant_id = v_tenant), '[]'::jsonb);
end $$;

create or replace function public.link_person(
  p_email text, p_full_name text, p_role public.user_role,
  p_all_branches boolean, p_branch_ids uuid[]
) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  v_id uuid;
  v_all boolean := coalesce(p_all_branches, false) or p_role = 'admin';
  v_detail jsonb := jsonb_build_object('email', lower(btrim(coalesce(p_email, ''))), 'role', p_role);
begin
  if not public.has_permission('manage_people') then
    return public._deny(403, 'Your role cannot manage people.', 'link_person', v_detail);
  end if;
  if p_email is null or btrim(p_email) = '' or p_full_name is null or btrim(p_full_name) = '' or p_role is null then
    return public._deny(422, 'Enter an email, a full name and a role.', 'link_person', v_detail);
  end if;
  select id into v_id from auth.users where lower(email) = lower(btrim(p_email));
  if v_id is null then
    return public._deny(422,
      'No sign-in account has this email yet. Create it first in Supabase (Authentication, Users), then add the person here.',
      'link_person', v_detail);
  end if;
  if exists (select 1 from public.profiles where id = v_id and tenant_id <> v_tenant) then
    return public._deny(409, 'This account already belongs to another organisation.', 'link_person', v_detail);
  end if;
  if exists (select 1 from public.profiles where id = v_id) then
    return public._deny(409, 'This person is already added. Edit them from the list.', 'link_person', v_detail);
  end if;
  if not v_all then
    if coalesce(array_length(p_branch_ids, 1), 0) = 0 then
      return public._deny(422, 'Choose at least one branch, or allow all branches.', 'link_person', v_detail);
    end if;
    if exists (select 1 from unnest(p_branch_ids) as x(id)
                where not exists (select 1 from public.branches b where b.id = x.id and b.tenant_id = v_tenant)) then
      return public._deny(422, 'Unknown branch.', 'link_person', v_detail);
    end if;
  end if;

  insert into public.profiles (id, tenant_id, full_name, role, active, all_branches)
  values (v_id, v_tenant, btrim(p_full_name), p_role, true, v_all);
  if not v_all then
    insert into public.user_branches (user_id, tenant_id, branch_id)
    select v_id, v_tenant, x from unnest(p_branch_ids) as x on conflict do nothing;
  end if;
  perform public.write_audit('person added', true, v_detail || jsonb_build_object('user_id', v_id));
  return jsonb_build_object('ok', true, 'user_id', v_id);
end $$;

create or replace function public.update_person(
  p_user uuid, p_full_name text, p_role public.user_role, p_active boolean,
  p_all_branches boolean, p_branch_ids uuid[]
) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  v_p public.profiles%rowtype;
  v_all boolean := coalesce(p_all_branches, false) or p_role = 'admin';
  v_detail jsonb := jsonb_build_object('user_id', p_user);
  v_other_admins integer;
begin
  if not public.has_permission('manage_people') then
    return public._deny(403, 'Your role cannot manage people.', 'update_person', v_detail);
  end if;
  select * into v_p from public.profiles where id = p_user and tenant_id = v_tenant for update;
  if not found then
    return public._deny(422, 'Person not found.', 'update_person', v_detail);
  end if;
  if p_full_name is null or btrim(p_full_name) = '' or p_role is null or p_active is null then
    return public._deny(422, 'Enter a full name, a role and whether the person is active.', 'update_person', v_detail);
  end if;
  if p_user = auth.uid() and (p_role <> v_p.role or not p_active) then
    return public._deny(409,
      'You cannot change your own role or switch yourself off. Ask another administrator.',
      'update_person', v_detail);
  end if;
  if not v_all then
    if coalesce(array_length(p_branch_ids, 1), 0) = 0 then
      return public._deny(422, 'Choose at least one branch, or allow all branches.', 'update_person', v_detail);
    end if;
    if exists (select 1 from unnest(p_branch_ids) as x(id)
                where not exists (select 1 from public.branches b where b.id = x.id and b.tenant_id = v_tenant)) then
      return public._deny(422, 'Unknown branch.', 'update_person', v_detail);
    end if;
  end if;
  select count(*) into v_other_admins from public.profiles
   where tenant_id = v_tenant and role = 'admin' and active and id <> p_user;
  if v_other_admins + (case when p_role = 'admin' and p_active then 1 else 0 end) = 0 then
    return public._deny(409, 'The organisation needs at least one active administrator.', 'update_person', v_detail);
  end if;

  update public.profiles
     set full_name = btrim(p_full_name), role = p_role, active = p_active, all_branches = v_all
   where id = p_user;
  delete from public.user_branches where user_id = p_user;
  if not v_all then
    insert into public.user_branches (user_id, tenant_id, branch_id)
    select p_user, v_tenant, x from unnest(p_branch_ids) as x on conflict do nothing;
  end if;
  perform public.write_audit('person updated', true, v_detail || jsonb_build_object(
    'role_before', v_p.role, 'role_after', p_role, 'active', p_active, 'all_branches', v_all));
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.save_branch(p_name text, p_id uuid default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  v_id uuid;
  v_name text := btrim(coalesce(p_name, ''));
  v_detail jsonb := jsonb_build_object('name', btrim(coalesce(p_name, '')));
  v_n integer;
begin
  if not public.has_permission('manage_branches') then
    return public._deny(403, 'Your role cannot manage branches.', 'save_branch', v_detail);
  end if;
  if v_name = '' or length(v_name) > 60 then
    return public._deny(422, 'Enter a branch name of up to 60 characters.', 'save_branch', v_detail);
  end if;
  begin
    if p_id is null then
      insert into public.branches (tenant_id, name) values (v_tenant, v_name) returning id into v_id;
    else
      update public.branches set name = v_name where id = p_id and tenant_id = v_tenant;
      get diagnostics v_n = row_count;
      if v_n = 0 then
        return public._deny(422, 'Branch not found.', 'save_branch', v_detail);
      end if;
      v_id := p_id;
    end if;
  exception when unique_violation then
    return public._deny(409, 'A branch with this name already exists.', 'save_branch', v_detail);
  end;
  perform public.write_audit(case when p_id is null then 'branch added' else 'branch renamed' end,
                             true, v_detail || jsonb_build_object('branch_id', v_id));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.save_medicine(
  p_code text, p_name text, p_pack integer, p_price numeric, p_lead integer, p_id uuid default null
) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  v_id uuid;
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_name text := btrim(coalesce(p_name, ''));
  v_old text;
  v_n integer;
  v_detail jsonb := jsonb_build_object('code', upper(btrim(coalesce(p_code, ''))), 'name', btrim(coalesce(p_name, '')));
begin
  if not public.has_permission('manage_medicines') then
    return public._deny(403, 'Your role cannot manage medicines.', 'save_medicine', v_detail);
  end if;
  if v_code !~ '^[A-Z0-9_-]{2,30}$' then
    return public._deny(422, 'The product code needs 2 to 30 letters, digits, dashes or underscores.', 'save_medicine', v_detail);
  end if;
  if v_name = '' or length(v_name) > 80 then
    return public._deny(422, 'Enter a medicine name of up to 80 characters.', 'save_medicine', v_detail);
  end if;
  if p_pack is null or p_pack < 1 or p_pack > 100000 then
    return public._deny(422, 'The pack size must be a whole number from 1 to 100000.', 'save_medicine', v_detail);
  end if;
  if p_price is null or p_price < 0 or p_price > 1000000 then
    return public._deny(422, 'The unit price must be between 0 and 1000000.', 'save_medicine', v_detail);
  end if;
  if p_lead is null or p_lead < 0 or p_lead > 365 then
    return public._deny(422, 'The lead time must be from 0 to 365 days.', 'save_medicine', v_detail);
  end if;
  begin
    if p_id is null then
      insert into public.medicines (tenant_id, product_code, name, pack_size, unit_price, lead_time_days)
      values (v_tenant, v_code, v_name, p_pack, p_price, p_lead) returning id into v_id;
    else
      select product_code into v_old from public.medicines where id = p_id and tenant_id = v_tenant;
      if v_old is null then
        return public._deny(422, 'Medicine not found.', 'save_medicine', v_detail);
      end if;
      if v_old <> v_code then
        return public._deny(422, 'The product code cannot change. Add a new medicine instead.', 'save_medicine', v_detail);
      end if;
      update public.medicines
         set name = v_name, pack_size = p_pack, unit_price = p_price, lead_time_days = p_lead
       where id = p_id and tenant_id = v_tenant;
      get diagnostics v_n = row_count;
      v_id := p_id;
    end if;
  exception when unique_violation then
    return public._deny(409, 'A medicine with this product code already exists.', 'save_medicine', v_detail);
  end;
  perform public.write_audit(case when p_id is null then 'medicine added' else 'medicine updated' end,
                             true, v_detail || jsonb_build_object('medicine_id', v_id));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke execute on function
  public.list_people(),
  public.link_person(text, text, public.user_role, boolean, uuid[]),
  public.update_person(uuid, text, public.user_role, boolean, boolean, uuid[]),
  public.save_branch(text, uuid),
  public.save_medicine(text, text, integer, numeric, integer, uuid)
from public, anon;
grant execute on function
  public.list_people(),
  public.link_person(text, text, public.user_role, boolean, uuid[]),
  public.update_person(uuid, text, public.user_role, boolean, boolean, uuid[]),
  public.save_branch(text, uuid),
  public.save_medicine(text, text, integer, numeric, integer, uuid)
to authenticated;

notify pgrst, 'reload schema';