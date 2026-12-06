-- MEDIVO Task 1 / 020: branch-wise access.
-- A person is either allowed every branch (all_branches = true) or only the branches
-- listed in user_branches. The database enforces it:
--   reads    -> row level security
--   writes   -> triggers (these also protect the database functions, which run with
--               their own rights). Statements run by the database owner have no
--               signed-in user and are not limited.

alter table public.profiles
  add column if not exists all_branches boolean not null default true;

create table if not exists public.user_branches (
  user_id uuid not null references public.profiles (id) on delete cascade,
  tenant_id uuid not null,
  branch_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (user_id, branch_id),
  foreign key (tenant_id, branch_id) references public.branches (tenant_id, id)
);
create index if not exists user_branches_tenant_idx on public.user_branches (tenant_id, user_id);

-- New tables get broad default rights in Supabase, so take them away first.
revoke all on public.user_branches from anon, authenticated;
alter table public.user_branches enable row level security;
drop policy if exists user_branches_select on public.user_branches;
create policy user_branches_select on public.user_branches for select to authenticated
  using (user_id = auth.uid());
grant select on public.user_branches to authenticated;

-- Helpers -------------------------------------------------------------------
create or replace function public.has_all_branches() returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_tenant() is not null
     and exists (select 1 from public.profiles pr
                  where pr.id = auth.uid() and pr.active and pr.all_branches)
$$;

create or replace function public.can_access_branch(p_branch uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_tenant() is not null
     and exists (
       select 1
         from public.branches b
         join public.profiles pr on pr.id = auth.uid()
        where b.id = p_branch and b.tenant_id = pr.tenant_id and pr.active
          and (pr.all_branches
               or exists (select 1 from public.user_branches ub
                           where ub.user_id = pr.id and ub.branch_id = b.id)))
$$;

revoke execute on function public.has_all_branches(), public.can_access_branch(uuid) from public, anon;
grant execute on function public.has_all_branches(), public.can_access_branch(uuid) to authenticated;

-- Reads ---------------------------------------------------------------------
drop policy if exists branches_select on public.branches;
create policy branches_select on public.branches for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and public.can_access_branch(id));

drop policy if exists batches_select on public.batches;
create policy batches_select on public.batches for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and public.can_access_branch(branch_id));

drop policy if exists medicine_sales_select on public.medicine_sales;
create policy medicine_sales_select on public.medicine_sales for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and public.can_access_branch(branch_id));

drop policy if exists forecast_runs_select on public.forecast_runs;
create policy forecast_runs_select on public.forecast_runs for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and public.can_access_branch(branch_id));

drop policy if exists transfers_select on public.transfers;
create policy transfers_select on public.transfers for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and (public.can_access_branch(from_branch_id) or public.can_access_branch(to_branch_id)));

-- Plans and outcomes cover every branch, so only all-branches people see them.
drop policy if exists stock_plans_select on public.stock_plans;
create policy stock_plans_select on public.stock_plans for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and public.has_all_branches());

drop policy if exists outcomes_select on public.outcomes;
create policy outcomes_select on public.outcomes for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_overview')
         and public.has_all_branches());

drop policy if exists audit_select on public.audit_log;
create policy audit_select on public.audit_log for select to authenticated
  using (tenant_id = public.auth_tenant() and public.has_permission('view_audit')
         and (public.has_all_branches() or actor_id = auth.uid()));

-- Writes --------------------------------------------------------------------
create or replace function public.scope_branch_guard() returns trigger
language plpgsql as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if not public.can_access_branch(new.branch_id) then
    raise exception 'MEDIVO_403: this branch is outside your access' using errcode = 'PT403';
  end if;
  return new;
end $$;

create or replace function public.scope_all_guard() returns trigger
language plpgsql as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if not public.has_all_branches() then
    raise exception 'MEDIVO_403: plans cover every branch and need head-office access' using errcode = 'PT403';
  end if;
  return new;
end $$;

create or replace function public.scope_transfer_guard() returns trigger
language plpgsql as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if not public.has_all_branches() then
      raise exception 'MEDIVO_403: transfers are created with a plan, which needs head-office access'
        using errcode = 'PT403';
    end if;
  elsif new.state is distinct from old.state then
    if not public.can_access_branch(old.from_branch_id) then
      raise exception 'MEDIVO_403: only the sending branch can decide this transfer' using errcode = 'PT403';
    end if;
  end if;
  return new;
end $$;

revoke execute on function
  public.scope_branch_guard(), public.scope_all_guard(), public.scope_transfer_guard()
from public, anon, authenticated;

drop trigger if exists batches_scope_trg on public.batches;
create trigger batches_scope_trg before insert or update on public.batches
  for each row execute function public.scope_branch_guard();

drop trigger if exists sales_scope_trg on public.medicine_sales;
create trigger sales_scope_trg before insert or update on public.medicine_sales
  for each row execute function public.scope_branch_guard();

drop trigger if exists forecast_scope_trg on public.forecast_runs;
create trigger forecast_scope_trg before insert or update on public.forecast_runs
  for each row execute function public.scope_branch_guard();

drop trigger if exists plans_scope_trg on public.stock_plans;
create trigger plans_scope_trg before insert or update on public.stock_plans
  for each row execute function public.scope_all_guard();

drop trigger if exists outcomes_scope_trg on public.outcomes;
create trigger outcomes_scope_trg before insert on public.outcomes
  for each row execute function public.scope_all_guard();

drop trigger if exists transfers_scope_trg on public.transfers;
create trigger transfers_scope_trg before insert or update on public.transfers
  for each row execute function public.scope_transfer_guard();

-- Functions that listed every branch ------------------------------------------
create or replace function public.sales_freshness() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(
           jsonb_build_object('branch', b.name, 'last_day', s.last_day, 'days_old', current_date - s.last_day)
           order by b.name), '[]'::jsonb)
    from public.branches b
    left join (
      select branch_id, max(day) as last_day
        from public.medicine_sales
       where tenant_id = public.auth_tenant()
       group by branch_id
    ) s on s.branch_id = b.id
   where b.tenant_id = public.auth_tenant()
     and public.has_permission('view_overview')
     and public.can_access_branch(b.id)
$$;

-- What the app needs after sign-in, now with the branch access.
create or replace function public.my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'user_id', pr.id,
    'full_name', pr.full_name,
    'tenant_id', pr.tenant_id,
    'tenant_name', t.name,
    'role', pr.role,
    'permissions', coalesce((select jsonb_agg(rp.permission order by rp.permission)
                               from public.role_permissions rp where rp.role = pr.role), '[]'::jsonb),
    'all_branches', pr.all_branches,
    'branches', case when pr.all_branches then '[]'::jsonb
                     else coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name)
                                      from public.user_branches ub
                                      join public.branches b on b.id = ub.branch_id and b.tenant_id = ub.tenant_id
                                     where ub.user_id = pr.id), '[]'::jsonb) end)
    from public.profiles pr join public.tenants t on t.id = pr.tenant_id
   where pr.id = auth.uid() and pr.active and (not t.require_mfa or public.mfa_ok())
$$;

-- Owner tools (SQL editor only) -------------------------------------------------
create or replace function public.admin_set_user_branches(
  p_email text, p_all_branches boolean, p_branch_names text[] default '{}'
) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_id uuid;
  v_tenant uuid;
  v_name text;
  v_b uuid;
  v_n integer := 0;
begin
  select u.id, p.tenant_id into v_id, v_tenant
    from auth.users u join public.profiles p on p.id = u.id
   where lower(u.email) = lower(btrim(p_email));
  if v_id is null then
    raise exception 'No linked user with this email.';
  end if;
  if not p_all_branches and coalesce(array_length(p_branch_names, 1), 0) = 0 then
    raise exception 'Choose at least one branch, or give access to all branches.';
  end if;

  delete from public.user_branches where user_id = v_id;
  update public.profiles set all_branches = p_all_branches where id = v_id;
  if not p_all_branches then
    foreach v_name in array p_branch_names loop
      select id into v_b from public.branches
       where tenant_id = v_tenant and lower(name) = lower(btrim(v_name));
      if v_b is null then
        raise exception 'Unknown branch: %', v_name;
      end if;
      insert into public.user_branches (user_id, tenant_id, branch_id)
      values (v_id, v_tenant, v_b) on conflict do nothing;
      v_n := v_n + 1;
    end loop;
  end if;
  perform public.admin_audit(v_tenant, 'user branch access changed',
    jsonb_build_object('email', lower(btrim(p_email)), 'all_branches', p_all_branches,
                       'branches', to_jsonb(p_branch_names)));
  return jsonb_build_object('ok', true, 'all_branches', p_all_branches, 'branches', v_n);
end $$;

create or replace function public.admin_list_users() returns jsonb
language sql security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'email', u.email, 'name', p.full_name, 'role', p.role, 'active', p.active,
           'tenant', t.name, 'all_branches', p.all_branches,
           'branches', case when p.all_branches then '[]'::jsonb
                            else coalesce((select jsonb_agg(b.name order by b.name)
                                             from public.user_branches ub
                                             join public.branches b on b.id = ub.branch_id and b.tenant_id = ub.tenant_id
                                            where ub.user_id = p.id), '[]'::jsonb) end)
           order by t.name, p.full_name), '[]'::jsonb)
    from public.profiles p
    join auth.users u on u.id = p.id
    join public.tenants t on t.id = p.tenant_id
$$;

revoke execute on function public.admin_set_user_branches(text, boolean, text[]) from public, anon, authenticated;