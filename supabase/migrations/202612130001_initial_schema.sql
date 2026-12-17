-- PhoneStock initial backend foundation
-- Every exposed table must remain RLS protected.

create extension if not exists pgcrypto;

create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  currency text not null default 'DZD',
  created_at timestamptz not null default now()
);

create table if not exists public.store_members (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'partner',
  created_at timestamptz not null default now(),
  unique(store_id, user_id)
);

create or replace function public.is_store_member(target_store uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.store_members
    where store_id = target_store and user_id = auth.uid()
  );
$$;

create table if not exists public.devices (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  internal_code text not null,
  brand text not null,
  model text not null,
  storage text not null,
  ram text,
  color text,
  category text not null,
  imei text,
  serial_number text,
  purchase_date date,
  purchase_price_centimes bigint not null default 0,
  additional_expenses_centimes bigint not null default 0,
  min_selling_price_centimes bigint not null default 0,
  max_selling_price_centimes bigint not null default 0,
  battery_health smallint check (battery_health between 0 and 100),
  condition_notes text,
  status text not null default 'available' check (status in ('available','reserved','sold')),
  version bigint not null default 1,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique(store_id, internal_code)
);

create table if not exists public.device_images (
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.devices(id) on delete cascade,
  storage_path text,
  local_path text,
  is_primary boolean not null default false,
  sort_order integer not null default 0
);

create table if not exists public.device_checks (
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.devices(id) on delete cascade,
  component text not null,
  condition text not null,
  verification_source text not null,
  notes text,
  updated_at timestamptz not null default now()
);

create table if not exists public.reservations (
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.devices(id) on delete cascade,
  customer_name text,
  reserved_at timestamptz not null default now(),
  expires_at timestamptz,
  notes text,
  status text not null default 'active',
  created_by uuid not null references auth.users(id)
);

create table if not exists public.sales (
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.devices(id) on delete restrict,
  actual_selling_price_centimes bigint,
  sold_at timestamptz not null default now(),
  sold_by uuid not null references auth.users(id),
  notes text,
  version bigint not null default 1,
  unique(device_id)
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.devices(id) on delete cascade,
  amount_centimes bigint not null,
  description text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.activity_logs (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  user_id uuid not null references auth.users(id),
  entity_type text not null,
  entity_id uuid not null,
  event_type text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.store_invitations (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  email text not null,
  token_hash text not null,
  invited_by uuid not null references auth.users(id),
  accepted_by uuid references auth.users(id),
  expires_at timestamptz not null,
  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  unique(store_id, email)
);

alter table public.stores enable row level security;
alter table public.store_members enable row level security;
alter table public.devices enable row level security;
alter table public.device_images enable row level security;
alter table public.device_checks enable row level security;
alter table public.reservations enable row level security;
alter table public.sales enable row level security;
alter table public.expenses enable row level security;
alter table public.activity_logs enable row level security;
alter table public.store_invitations enable row level security;

create policy "store_members_can_read_own_stores" on public.stores
for select using (public.is_store_member(id));

create policy "members_can_read_membership" on public.store_members
for select using (public.is_store_member(store_id));

create policy "members_manage_devices" on public.devices
for all using (public.is_store_member(store_id))
with check (public.is_store_member(store_id));

create policy "members_manage_device_images" on public.device_images
for all using (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
)) with check (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
));

create policy "members_manage_checks" on public.device_checks
for all using (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
)) with check (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
));

create policy "members_manage_reservations" on public.reservations
for all using (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
)) with check (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
));

create policy "members_manage_sales" on public.sales
for all using (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
)) with check (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
));

create policy "members_manage_expenses" on public.expenses
for all using (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
)) with check (exists (
  select 1 from public.devices d
  where d.id = device_id and public.is_store_member(d.store_id)
));

create policy "members_read_activity" on public.activity_logs
for select using (public.is_store_member(store_id));

create policy "members_read_store_invitations" on public.store_invitations
for select using (public.is_store_member(store_id));

revoke all on function public.phonestock_create_store(text) from public;
revoke all on function public.phonestock_create_invitation(uuid, text) from public;
revoke all on function public.phonestock_accept_invitation(text) from public;

grant execute on function public.phonestock_create_store(text) to authenticated;
grant execute on function public.phonestock_create_invitation(uuid, text) to authenticated;
grant execute on function public.phonestock_accept_invitation(text) to authenticated;

create or replace function public.phonestock_create_store(store_name text)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  new_store_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if btrim(store_name) = '' then
    raise exception 'Store name is required';
  end if;

  insert into public.stores(name)
  values (btrim(store_name))
  returning id into new_store_id;

  insert into public.store_members(store_id, user_id, role)
  values (new_store_id, auth.uid(), 'owner');

  insert into public.activity_logs(store_id, user_id, entity_type, entity_id, event_type, metadata)
  values (new_store_id, auth.uid(), 'store', new_store_id, 'store_created', '{}'::jsonb);

  return new_store_id;
end;
$$;

create or replace function public.phonestock_create_invitation(target_store_id uuid, target_email text)
returns text
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  token text;
  token_hash_value text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.is_store_member(target_store_id) then
    raise exception 'Not a store member';
  end if;
  if btrim(target_email) = '' then
    raise exception 'Email is required';
  end if;

  token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  token_hash_value := encode(digest(token, 'sha256'), 'hex');

  insert into public.store_invitations(store_id, email, token_hash, invited_by, expires_at)
  values (target_store_id, lower(btrim(target_email)), token_hash_value, auth.uid(), now() + interval '7 days')
  on conflict (store_id, email) do update
  set token_hash = excluded.token_hash,
      invited_by = excluded.invited_by,
      accepted_by = null,
      accepted_at = null,
      expires_at = excluded.expires_at,
      created_at = now();

  return token;
end;
$$;

create or replace function public.phonestock_accept_invitation(invitation_token text)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  invitation record;
  invited_email text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into invitation
  from public.store_invitations
  where token_hash = encode(digest(btrim(invitation_token), 'sha256'), 'hex')
    and accepted_at is null
    and expires_at > now();

  if invitation.id is null then
    raise exception 'Invitation is invalid or expired';
  end if;

  select email into invited_email
  from auth.users
  where id = auth.uid();

  if invited_email is null or lower(invited_email) <> lower(invitation.email) then
    raise exception 'Invitation belongs to a different email account';
  end if;

  insert into public.store_members(store_id, user_id, role)
  values (invitation.store_id, auth.uid(), 'partner')
  on conflict (store_id, user_id) do update set role = public.store_members.role;

  update public.store_invitations
  set accepted_by = auth.uid(), accepted_at = now()
  where id = invitation.id;

  insert into public.activity_logs(store_id, user_id, entity_type, entity_id, event_type, metadata)
  values (invitation.store_id, auth.uid(), 'store', invitation.store_id, 'partner_joined', '{}'::jsonb);

  return invitation.store_id;
end;
$$;

-- Compatibility and security hardening
alter table public.store_members
  add constraint store_members_role_check
  check (role in ('owner', 'partner'));

alter table public.store_invitations
  add constraint store_invitations_email_check
  check (email <> '' and email ~* '^[^[:space:]@]+@[^[:space:]@]+\\.[^[:space:]@]+$');

create index if not exists devices_store_status_idx on public.devices(store_id, status);
create index if not exists devices_store_brand_idx on public.devices(store_id, brand);
create index if not exists devices_store_internal_code_idx on public.devices(store_id, internal_code);
create index if not exists reservations_device_status_idx on public.reservations(device_id, status);
create index if not exists sales_sold_at_idx on public.sales(sold_at);
create index if not exists activity_store_created_idx on public.activity_logs(store_id, created_at desc);
create index if not exists invitations_token_hash_idx on public.store_invitations(token_hash);
