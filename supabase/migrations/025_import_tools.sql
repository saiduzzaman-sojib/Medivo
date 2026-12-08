-- MEDIVO Task 3 / 025: importing from a table of rows (Excel or CSV, read by the app).
--  - import_sales_table : same rules as import_sales, with a fixed name for the arguments
--  - import_batches     : opening stock, row by row through add_batch (every rule still applies)
--  - import_medicines   : the medicine list, new codes are added and changed ones updated

create or replace function public.import_sales_table(p_rows jsonb, p_fingerprint text)
returns jsonb language plpgsql set search_path = public as $$
begin
  return public.import_sales(p_rows, p_fingerprint);
end $$;

create or replace function public.import_batches(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  r jsonb;
  v_i integer := 0;
  v_med uuid;
  v_br uuid;
  res jsonb;
  v_msg text;
  v_added integer := 0;
  v_rej integer := 0;
  v_errors jsonb := '[]'::jsonb;
begin
  if not public.has_permission('add_batch') then
    return public._deny(403, 'Your role cannot add batches.', 'import_batches', '{}'::jsonb);
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then
    return public._deny(422, 'The file has no rows.', 'import_batches', '{}'::jsonb);
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    return public._deny(422, 'The file has more than 2,000 rows. Split it into smaller files.', 'import_batches', '{}'::jsonb);
  end if;

  for r in select value from jsonb_array_elements(p_rows) loop
    v_i := v_i + 1;
    v_msg := null;
    select id into v_med from public.medicines
     where tenant_id = v_tenant and product_code = upper(btrim(coalesce(r ->> 'product_code', '')));
    select id into v_br from public.branches
     where tenant_id = v_tenant and lower(name) = lower(btrim(coalesce(r ->> 'branch', '')));
    if v_med is null then
      v_msg := 'unknown product code';
    elsif v_br is null then
      v_msg := 'unknown branch';
    else
      begin
        res := public.add_batch(v_med, v_br, btrim(coalesce(r ->> 'batch_code', '')),
                                (r ->> 'quantity')::integer, (r ->> 'expires')::date);
        if not coalesce((res ->> 'ok')::boolean, false) then
          v_msg := coalesce(res ->> 'message', 'the batch was refused');
        end if;
      exception
        when sqlstate 'PT403' then
          v_msg := 'this branch is outside your access';
        when others then
          v_msg := 'the quantity or the date is not valid';
      end;
    end if;

    if v_msg is null then
      v_added := v_added + 1;
    else
      v_rej := v_rej + 1;
      if jsonb_array_length(v_errors) < 50 then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object('row', v_i, 'message', v_msg));
      end if;
    end if;
  end loop;

  perform public.write_audit('batches imported', true,
    jsonb_build_object('added', v_added, 'rejected', v_rej));
  return jsonb_build_object('ok', true, 'added', v_added, 'rejected', v_rej, 'errors', v_errors);
end $$;

create or replace function public.import_medicines(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  r jsonb;
  v_i integer := 0;
  v_code text;
  v_name text;
  v_pack integer;
  v_price numeric;
  v_lead integer;
  v_msg text;
  v_old public.medicines%rowtype;
  v_seen text[] := '{}';
  v_added integer := 0;
  v_updated integer := 0;
  v_same integer := 0;
  v_rej integer := 0;
  v_errors jsonb := '[]'::jsonb;
begin
  if not public.has_permission('manage_medicines') then
    return public._deny(403, 'Your role cannot manage medicines.', 'import_medicines', '{}'::jsonb);
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then
    return public._deny(422, 'The file has no rows.', 'import_medicines', '{}'::jsonb);
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    return public._deny(422, 'The file has more than 2,000 rows. Split it into smaller files.', 'import_medicines', '{}'::jsonb);
  end if;

  for r in select value from jsonb_array_elements(p_rows) loop
    v_i := v_i + 1;
    v_msg := null;
    v_code := upper(btrim(coalesce(r ->> 'code', '')));
    v_name := btrim(coalesce(r ->> 'name', ''));
    begin
      v_pack := (r ->> 'pack')::integer;
      v_price := (r ->> 'price')::numeric;
      v_lead := coalesce(nullif(btrim(r ->> 'lead'), ''), '3')::integer;
    exception when others then
      v_msg := 'pack size, price and lead time must be numbers';
    end;

    if v_msg is null then
      if v_pack is null or v_price is null then
        v_msg := 'the pack size and the price are required';
      elsif v_code !~ '^[A-Z0-9_-]{2,30}$' then
        v_msg := 'the product code needs 2 to 30 letters, digits, dashes or underscores';
      elsif v_name = '' or length(v_name) > 80 then
        v_msg := 'the name must be 1 to 80 characters';
      elsif v_pack < 1 or v_pack > 100000 then
        v_msg := 'the pack size must be from 1 to 100000';
      elsif v_price < 0 or v_price > 1000000 then
        v_msg := 'the price must be from 0 to 1000000';
      elsif v_lead < 0 or v_lead > 365 then
        v_msg := 'the lead time must be from 0 to 365 days';
      elsif v_code = any (v_seen) then
        v_msg := 'this product code appears twice in the file';
      end if;
    end if;

    if v_msg is not null then
      v_rej := v_rej + 1;
      if jsonb_array_length(v_errors) < 50 then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object('row', v_i, 'message', v_msg));
      end if;
      continue;
    end if;

    v_seen := v_seen || v_code;
    select * into v_old from public.medicines where tenant_id = v_tenant and product_code = v_code;
    if not found then
      insert into public.medicines (tenant_id, product_code, name, pack_size, unit_price, lead_time_days)
      values (v_tenant, v_code, v_name, v_pack, v_price, v_lead);
      v_added := v_added + 1;
    elsif v_old.name = v_name and v_old.pack_size = v_pack and v_old.unit_price = v_price
          and v_old.lead_time_days = v_lead then
      v_same := v_same + 1;
    else
      update public.medicines
         set name = v_name, pack_size = v_pack, unit_price = v_price, lead_time_days = v_lead
       where id = v_old.id;
      v_updated := v_updated + 1;
    end if;
  end loop;

  perform public.write_audit('medicines imported', true, jsonb_build_object(
    'added', v_added, 'updated', v_updated, 'unchanged', v_same, 'rejected', v_rej));
  return jsonb_build_object('ok', true, 'added', v_added, 'updated', v_updated,
                            'unchanged', v_same, 'rejected', v_rej, 'errors', v_errors);
end $$;

revoke execute on function
  public.import_sales_table(jsonb, text), public.import_batches(jsonb), public.import_medicines(jsonb)
from public, anon;
grant execute on function
  public.import_sales_table(jsonb, text), public.import_batches(jsonb), public.import_medicines(jsonb)
to authenticated;

notify pgrst, 'reload schema';