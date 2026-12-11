-- MEDIVO Task 5 / 029: validate many batches after a shelf count.
-- Same rules as validate_batch (not recalled, not expired), plus: not already validated,
-- and only branches the person may work with. Batches that do not qualify are skipped and counted.

create or replace function public.validate_batches(p_batches uuid[], p_note text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant uuid := public.auth_tenant();
  v_ids uuid[];
  v_asked integer;
  v_done uuid[];
  v_n integer;
  v_detail jsonb;
begin
  v_ids := array(select distinct x from unnest(coalesce(p_batches, '{}'::uuid[])) as x);
  v_asked := coalesce(array_length(v_ids, 1), 0);
  v_detail := jsonb_build_object('requested', v_asked);

  if not public.has_permission('validate_stock') then
    return public._deny(403, 'Your role cannot validate stock.', 'validate_batches', v_detail);
  end if;
  if v_asked = 0 then
    return public._deny(422, 'Choose at least one batch.', 'validate_batches', v_detail);
  end if;
  if v_asked > 500 then
    return public._deny(422, 'Validate at most 500 batches at a time.', 'validate_batches', v_detail);
  end if;

  with u as (
    update public.batches b
       set validated = true, validated_by = auth.uid(), version = b.version + 1
     where b.tenant_id = v_tenant
       and b.id = any (v_ids)
       and not b.validated
       and not b.recalled
       and b.expires_on > current_date
       and public.can_access_branch(b.branch_id)
    returning b.id
  )
  select array_agg(id) into v_done from u;

  v_n := coalesce(array_length(v_done, 1), 0);
  if v_n = 0 then
    return public._deny(422,
      'None of the chosen batches could be validated. They may already be validated, expired, recalled or outside your branches.',
      'validate_batches', v_detail);
  end if;

  perform public.write_audit('batches validated', true, v_detail || jsonb_build_object(
    'validated', v_n,
    'note', left(btrim(coalesce(p_note, '')), 200),
    'batch_ids', to_jsonb(v_done[1:50])));
  return jsonb_build_object('ok', true, 'validated', v_n, 'skipped', v_asked - v_n);
end $$;

revoke execute on function public.validate_batches(uuid[], text) from public, anon;
grant execute on function public.validate_batches(uuid[], text) to authenticated;

notify pgrst, 'reload schema';