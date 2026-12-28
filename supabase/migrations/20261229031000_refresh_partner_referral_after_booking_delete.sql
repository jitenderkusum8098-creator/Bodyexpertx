
create or replace function public.bex_admin_delete_bookings(p_booking_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ids uuid[];
  v_refs text[];
  v_referral_ids uuid[];
  v_commission_ids uuid[];
  v_deleted_count integer := 0;
begin
  if p_booking_ids is null or cardinality(p_booking_ids) = 0 then
    raise exception 'Select at least one booking to delete.';
  end if;
  if cardinality(p_booking_ids) > 1000 then
    raise exception 'A maximum of 1000 bookings can be deleted at once.';
  end if;

  select array_agg(b.id),
         array_agg(b.reference_code),
         array_agg(b.partner_referral_id) filter (where b.partner_referral_id is not null)
    into v_ids, v_refs, v_referral_ids
  from public.booking_assignments b
  where b.id = any(p_booking_ids);

  if coalesce(cardinality(v_ids), 0) = 0 then
    return jsonb_build_object('success', true, 'deleted_count', 0);
  end if;

  select array_agg(pc.id) into v_commission_ids
  from public.partner_commissions pc where pc.booking_id = any(v_ids);

  delete from public.partner_notifications
  where booking_id = any(v_ids)
     or (v_commission_ids is not null and commission_id = any(v_commission_ids));

  if v_commission_ids is not null then
    delete from public.partner_payment_allocations where commission_id = any(v_commission_ids);
  end if;

  delete from public.therapist_wallet_transactions where booking_id = any(v_ids);
  delete from public.therapist_commission_ledger where booking_id = any(v_ids);
  delete from public.partner_commissions where booking_id = any(v_ids);
  delete from public.therapist_ratings where booking_reference = any(v_refs);

  delete from public.booking_assignments where id = any(v_ids);
  get diagnostics v_deleted_count = row_count;

  -- Keep the referral profile, but refresh its "latest booking" summary
  -- from any other booking still attached to that referral.
  if v_referral_ids is not null then
    update public.partner_referrals pr
    set latest_booking_status = latest.status,
        latest_service_tier = latest.tier,
        last_booking_at = latest.created_at
    from (
      select unnest(v_referral_ids) as referral_id
    ) affected
    left join lateral (
      select b.status, b.tier, b.created_at
      from public.booking_assignments b
      where b.partner_referral_id = affected.referral_id
      order by b.created_at desc
      limit 1
    ) latest on true
    where pr.id = affected.referral_id;
  end if;

  return jsonb_build_object('success', true, 'deleted_count', v_deleted_count);
end;
$function$;

revoke all on function public.bex_admin_delete_bookings(uuid[]) from public, anon, authenticated;
grant execute on function public.bex_admin_delete_bookings(uuid[]) to service_role;
