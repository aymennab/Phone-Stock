-- PhoneStock Phase 2 backend: reservations, sales, sync, and private image support.
-- Apply only after reviewing and selecting the verified Supabase project.

create table if not exists public.sync_operations (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  entity_type text not null,
  entity_id uuid not null,
  operation_type text not null,
  payload jsonb not null,
  status text not null default 'pending',
  retry_count integer not null default 0,
  error text,
  created_at timestamptz not null default now()
);

create table if not exists public.sync_conflicts (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  operation_id uuid not null references public.sync_operations(id) on delete cascade,
  entity_type text not null,
  entity_id uuid not null,
  local_payload jsonb not null,
  remote_payload jsonb,
  reason text not null,
  status text not null default 'open',
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);

alter table public.sync_operations enable row level security;
alter table public.sync_conflicts enable row level security;

create policy "members_manage_sync_operations" on public.sync_operations
for all using (public.is_store_member(store_id))
with check (public.is_store_member(store_id));

create policy "members_manage_sync_conflicts" on public.sync_conflicts
for all using (public.is_store_member(store_id))
with check (public.is_store_member(store_id));

alter table public.reservations
  drop constraint if exists reservations_status_check,
  add constraint reservations_status_check check (status in ('active','cancelled','completed','expired'));

alter table public.devices
  drop constraint if exists devices_status_check,
  add constraint devices_status_check check (status in ('available','reserved','sold'));

create unique index if not exists sales_device_unique on public.sales(device_id);
create unique index if not exists reservations_active_device_unique
  on public.reservations(device_id) where status = 'active';

create or replace function public.phonestock_sell_device(
  target_device_id uuid,
  target_sale_id uuid,
  target_actual_selling_price_centimes bigint,
  target_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  device record;
  sale_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into device
  from public.devices
  where id = target_device_id
  for update;

  if device.id is null then raise exception 'Device not found'; end if;
  if not public.is_store_member(device.store_id) then raise exception 'Not a store member'; end if;
  if device.status = 'sold' or exists (select 1 from public.sales where device_id = target_device_id) then
    raise exception 'Conflict: device has already been sold';
  end if;
  if target_actual_selling_price_centimes is not null and target_actual_selling_price_centimes < 0 then
    raise exception 'Actual selling price cannot be negative';
  end if;

  sale_id := coalesce(target_sale_id, gen_random_uuid());

  insert into public.sales(id, device_id, actual_selling_price_centimes, sold_at, sold_by, notes)
  values (sale_id, target_device_id, target_actual_selling_price_centimes, now(), auth.uid(), target_notes);

  update public.devices
  set status = 'sold', version = version + 1, updated_at = now()
  where id = target_device_id;

  update public.reservations
  set status = 'completed'
  where device_id = target_device_id and status = 'active';

  insert into public.activity_logs(store_id, user_id, entity_type, entity_id, event_type, metadata)
  values (device.store_id, auth.uid(), 'device', target_device_id, 'device_sold', jsonb_build_object('sale_id', sale_id, 'actual_selling_price_centimes', target_actual_selling_price_centimes));

  return sale_id;
end;
$$;

create or replace function public.phonestock_correct_sale(
  target_sale_id uuid,
  target_actual_selling_price_centimes bigint,
  target_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  sale record;
  device record;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into sale from public.sales where id = target_sale_id for update;
  if sale.id is null then raise exception 'Sale not found'; end if;
  select * into device from public.devices where id = sale.device_id;
  if not public.is_store_member(device.store_id) then raise exception 'Not a store member'; end if;
  if target_actual_selling_price_centimes is not null and target_actual_selling_price_centimes < 0 then
    raise exception 'Actual selling price cannot be negative';
  end if;

  update public.sales
  set actual_selling_price_centimes = target_actual_selling_price_centimes,
      notes = target_notes,
      version = version + 1
  where id = target_sale_id;

  insert into public.activity_logs(store_id, user_id, entity_type, entity_id, event_type, metadata)
  values (device.store_id, auth.uid(), 'sale', target_sale_id, 'sale_corrected', jsonb_build_object('actual_selling_price_centimes', target_actual_selling_price_centimes));

  return target_sale_id;
end;
$$;

create or replace function public.phonestock_apply_sync_operation(
  operation_id uuid,
  entity_type text,
  entity_id uuid,
  operation_type text,
  payload jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  device record;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into device from public.devices where id = entity_id;
  if entity_type in ('device','reservation','sale','device_image') and device.id is not null then
    if not public.is_store_member(device.store_id) then raise exception 'Not a store member'; end if;
  end if;

  if operation_type = 'reserve' then
    perform public.phonestock_reserve_device(
      entity_id,
      nullif(payload->>'reservation_id','')::uuid,
      payload->>'customer_name',
      nullif(payload->>'expires_at','')::timestamptz,
      payload->>'notes'
    );
  elsif operation_type = 'cancelReservation' then
    perform public.phonestock_cancel_reservation(nullif(payload->>'reservation_id','')::uuid);
  elsif operation_type = 'sell' then
    perform public.phonestock_sell_device(
      entity_id,
      nullif(payload->>'sale_id','')::uuid,
      nullif(payload->>'actual_selling_price_centimes','')::bigint,
      payload->>'notes'
    );
  elsif operation_type = 'correctSale' then
    perform public.phonestock_correct_sale(
      nullif(payload->>'sale_id','')::uuid,
      nullif(payload->>'actual_selling_price_centimes','')::bigint,
      payload->>'notes'
    );
  elsif operation_type = 'uploadImage' then
    if payload->>'storage_path' is null then raise exception 'Missing storage path'; end if;
    insert into public.device_images(id, device_id, storage_path, is_primary, sort_order)
    values (
      gen_random_uuid(),
      entity_id,
      payload->>'storage_path',
      coalesce((payload->>'is_primary')::boolean,false),
      coalesce((payload->>'sort_order')::integer,0)
    );
  end if;

  return true;
end;
$$;

insert into storage.buckets(id, name, public)
values ('device-images','device-images',false)
on conflict (id) do update set public = false;

revoke all on function public.phonestock_sell_device(uuid, uuid, bigint, text) from public;
revoke all on function public.phonestock_correct_sale(uuid, bigint, text) from public;
revoke all on function public.phonestock_apply_sync_operation(uuid, text, uuid, text, jsonb) from public;
grant execute on function public.phonestock_sell_device(uuid, uuid, bigint, text) to authenticated;
grant execute on function public.phonestock_correct_sale(uuid, bigint, text) to authenticated;
grant execute on function public.phonestock_apply_sync_operation(uuid, text, uuid, text, jsonb) to authenticated;
grant execute on function public.phonestock_reserve_device(uuid, uuid, text, timestamptz, text) to authenticated;
grant execute on function public.phonestock_cancel_reservation(uuid) to authenticated;

create policy "members_upload_private_device_images" on storage.objects
for insert to authenticated
with check (
  bucket_id = 'device-images'
  and exists (
    select 1 from public.devices d
    where d.id::text = (storage.foldername(name))[1]
      and public.is_store_member(d.store_id)
  )
);

create policy "members_read_private_device_images" on storage.objects
for select to authenticated
using (
  bucket_id = 'device-images'
  and exists (
    select 1 from public.devices d
    where d.id::text = (storage.foldername(name))[1]
      and public.is_store_member(d.store_id)
  )
);

create policy "members_delete_private_device_images" on storage.objects
for delete to authenticated
using (
  bucket_id = 'device-images'
  and exists (
    select 1 from public.devices d
    where d.id::text = (storage.foldername(name))[1]
      and public.is_store_member(d.store_id)
  )
);

create or replace function public.phonestock_reserve_device(
  target_device_id uuid,
  target_reservation_id uuid,
  target_customer_name text,
  target_expires_at timestamptz,
  target_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  device record;
  reservation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into device from public.devices where id = target_device_id for update;
  if device.id is null then raise exception 'Device not found'; end if;
  if not public.is_store_member(device.store_id) then raise exception 'Not a store member'; end if;
  if device.status = 'sold' then raise exception 'Cannot reserve a sold device'; end if;
  if exists (select 1 from public.reservations where device_id = target_device_id and status = 'active') then
    raise exception 'Conflict: device already has an active reservation';
  end if;
  if target_expires_at is not null and target_expires_at <= now() then
    raise exception 'Reservation expiration must be in the future';
  end if;

  reservation_id := coalesce(target_reservation_id, gen_random_uuid());
  insert into public.reservations(id, device_id, customer_name, reserved_at, expires_at, notes, status, created_by)
  values (reservation_id, target_device_id, nullif(btrim(target_customer_name), ''), now(), target_expires_at, target_notes, 'active', auth.uid());

  update public.devices set status = 'reserved', version = version + 1, updated_at = now()
  where id = target_device_id;

  insert into public.activity_logs(store_id, user_id, entity_type, entity_id, event_type, metadata)
  values (device.store_id, auth.uid(), 'device', target_device_id, 'device_reserved', jsonb_build_object('reservation_id', reservation_id));

  return reservation_id;
end;
$$;

create or replace function public.phonestock_cancel_reservation(target_reservation_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  reservation record;
  device record;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into reservation from public.reservations where id = target_reservation_id for update;
  if reservation.id is null then raise exception 'Reservation not found'; end if;
  select * into device from public.devices where id = reservation.device_id for update;
  if not public.is_store_member(device.store_id) then raise exception 'Not a store member'; end if;
  if reservation.status <> 'active' then raise exception 'Reservation is already closed'; end if;

  update public.reservations set status = 'cancelled' where id = target_reservation_id;
  update public.devices set status = 'available', version = version + 1, updated_at = now()
  where id = reservation.device_id and status = 'reserved';

  insert into public.activity_logs(store_id, user_id, entity_type, entity_id, event_type, metadata)
  values (device.store_id, auth.uid(), 'device', reservation.device_id, 'reservation_cancelled', jsonb_build_object('reservation_id', target_reservation_id));

  return target_reservation_id;
end;
$$;
