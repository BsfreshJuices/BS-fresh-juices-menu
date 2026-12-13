-- BS Fresh Juices Loyalty Program
-- Apply once in Supabase SQL Editor. This does not modify existing menu tables.
-- Customer identity is the verified email address from Supabase Auth only.

create table if not exists public.loyalty_settings (
  id smallint primary key default 1 check (id = 1),
  is_active boolean not null default true,
  stamps_required integer not null default 9 check (stamps_required between 1 and 100),
  reward_name_en text not null default 'A free drink',
  reward_name_ar text not null default 'مشروب مجاني',
  min_purchase_lbp bigint not null default 0 check (min_purchase_lbp >= 0),
  updated_at timestamptz not null default now()
);
insert into public.loyalty_settings (id) values (1) on conflict (id) do nothing;

create table if not exists public.loyalty_customers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  email text not null,
  stamps integer not null default 0 check (stamps >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists loyalty_customers_email_lower_idx on public.loyalty_customers (lower(email));

create table if not exists public.loyalty_stamp_requests (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.loyalty_customers(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id),
  review_note text
);
create unique index if not exists loyalty_one_pending_request_per_customer
  on public.loyalty_stamp_requests(customer_id) where status = 'pending';

create table if not exists public.loyalty_stamp_events (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.loyalty_customers(id) on delete cascade,
  delta integer not null check (delta <> 0),
  event_type text not null check (event_type in ('request_approved','manual_add','manual_remove','reward_redeemed')),
  request_id uuid references public.loyalty_stamp_requests(id),
  note text,
  performed_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists loyalty_requests_status_date_idx on public.loyalty_stamp_requests(status, requested_at desc);
create index if not exists loyalty_events_customer_date_idx on public.loyalty_stamp_events(customer_id, created_at desc);

create or replace function public.is_loyalty_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admin_users a where a.user_id = auth.uid());
$$;
revoke all on function public.is_loyalty_admin() from public, anon;
grant execute on function public.is_loyalty_admin() to authenticated;

-- Create the customer profile from the authenticated, verified Supabase email.
-- Customers cannot choose or alter the email stored on their loyalty profile.
create or replace function public.loyalty_register_customer()
returns jsonb language plpgsql security definer set search_path = public, auth as $$
declare
  v_email text;
  v_customer public.loyalty_customers%rowtype;
begin
  if auth.uid() is null then raise exception 'Please sign in first'; end if;
  select lower(email) into v_email
  from auth.users
  where id = auth.uid() and email_confirmed_at is not null;
  if v_email is null then raise exception 'Verify your email address first'; end if;

  insert into public.loyalty_customers(user_id, email)
  values (auth.uid(), v_email)
  on conflict (user_id) do nothing;

  select * into v_customer from public.loyalty_customers where user_id = auth.uid();
  return jsonb_build_object(
    'id', v_customer.id,
    'email', v_customer.email,
    'stamps', v_customer.stamps,
    'is_active', v_customer.is_active
  );
end;
$$;
revoke all on function public.loyalty_register_customer() from public, anon;
grant execute on function public.loyalty_register_customer() to authenticated;

alter table public.loyalty_settings enable row level security;
alter table public.loyalty_customers enable row level security;
alter table public.loyalty_stamp_requests enable row level security;
alter table public.loyalty_stamp_events enable row level security;

drop policy if exists "loyalty settings admin access" on public.loyalty_settings;
create policy "loyalty settings admin access" on public.loyalty_settings
for all to authenticated using (public.is_loyalty_admin()) with check (public.is_loyalty_admin());
drop policy if exists "loyalty settings customer read" on public.loyalty_settings;
create policy "loyalty settings customer read" on public.loyalty_settings
for select to authenticated using (is_active = true);

drop policy if exists "loyalty customers admin access" on public.loyalty_customers;
create policy "loyalty customers admin access" on public.loyalty_customers
for all to authenticated using (public.is_loyalty_admin()) with check (public.is_loyalty_admin());
drop policy if exists "loyalty customer read own profile" on public.loyalty_customers;
create policy "loyalty customer read own profile" on public.loyalty_customers
for select to authenticated using (user_id = auth.uid());

drop policy if exists "loyalty requests admin read" on public.loyalty_stamp_requests;
create policy "loyalty requests admin read" on public.loyalty_stamp_requests
for select to authenticated using (public.is_loyalty_admin());
drop policy if exists "loyalty customer read own requests" on public.loyalty_stamp_requests;
create policy "loyalty customer read own requests" on public.loyalty_stamp_requests
for select to authenticated using (
  exists (select 1 from public.loyalty_customers c where c.id = customer_id and c.user_id = auth.uid())
);
drop policy if exists "loyalty customer submit own request" on public.loyalty_stamp_requests;
create policy "loyalty customer submit own request" on public.loyalty_stamp_requests
for insert to authenticated with check (
  status = 'pending' and reviewed_at is null and reviewed_by is null
  and exists (select 1 from public.loyalty_customers c
    where c.id = customer_id and c.user_id = auth.uid() and c.is_active = true)
);

drop policy if exists "loyalty events admin read" on public.loyalty_stamp_events;
create policy "loyalty events admin read" on public.loyalty_stamp_events
for select to authenticated using (public.is_loyalty_admin());
drop policy if exists "loyalty customer read own events" on public.loyalty_stamp_events;
create policy "loyalty customer read own events" on public.loyalty_stamp_events
for select to authenticated using (
  exists (select 1 from public.loyalty_customers c where c.id = customer_id and c.user_id = auth.uid())
);

create or replace function public.loyalty_review_stamp_request(p_request_id uuid, p_approve boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_request public.loyalty_stamp_requests%rowtype;
  v_customer public.loyalty_customers%rowtype;
begin
  if not public.is_loyalty_admin() then raise exception 'Not authorized'; end if;
  select * into v_request from public.loyalty_stamp_requests where id = p_request_id for update;
  if not found then raise exception 'Request not found'; end if;
  if v_request.status <> 'pending' then raise exception 'Request has already been reviewed'; end if;
  select * into v_customer from public.loyalty_customers where id = v_request.customer_id for update;
  if not found or not v_customer.is_active then raise exception 'Customer is unavailable or disabled'; end if;
  if p_approve then
    if not exists (select 1 from public.loyalty_settings where id = 1 and is_active = true) then raise exception 'Loyalty program is paused'; end if;
    update public.loyalty_customers set stamps = stamps + 1, updated_at = now() where id = v_customer.id;
    insert into public.loyalty_stamp_events(customer_id,delta,event_type,request_id,note,performed_by)
    values(v_customer.id,1,'request_approved',v_request.id,nullif(trim(p_note),''),auth.uid());
    update public.loyalty_stamp_requests set status='approved',reviewed_at=now(),reviewed_by=auth.uid(),review_note=nullif(trim(p_note),'') where id=v_request.id;
  else
    update public.loyalty_stamp_requests set status='rejected',reviewed_at=now(),reviewed_by=auth.uid(),review_note=nullif(trim(p_note),'') where id=v_request.id;
  end if;
  return jsonb_build_object('success',true,'status',case when p_approve then 'approved' else 'rejected' end);
end;
$$;

create or replace function public.loyalty_adjust_stamps(p_customer_id uuid,p_delta integer,p_note text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare v_before integer; v_after integer; v_actual integer; v_type text;
begin
  if not public.is_loyalty_admin() then raise exception 'Not authorized'; end if;
  if p_delta=0 or abs(p_delta)>100 then raise exception 'Invalid stamp adjustment'; end if;
  select stamps into v_before from public.loyalty_customers where id=p_customer_id and is_active=true for update;
  if not found then raise exception 'Customer not found or disabled'; end if;
  v_after:=greatest(0,v_before+p_delta); v_actual:=v_after-v_before;
  if v_actual=0 then return v_after; end if;
  v_type:=case when v_actual>0 then 'manual_add' else 'manual_remove' end;
  update public.loyalty_customers set stamps=v_after,updated_at=now() where id=p_customer_id;
  insert into public.loyalty_stamp_events(customer_id,delta,event_type,note,performed_by)
  values(p_customer_id,v_actual,v_type,nullif(trim(p_note),''),auth.uid());
  return v_after;
end;
$$;

create or replace function public.loyalty_redeem_reward(p_customer_id uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare v_stamps integer; v_required integer; v_after integer;
begin
  if not public.is_loyalty_admin() then raise exception 'Not authorized'; end if;
  select stamps into v_stamps from public.loyalty_customers where id=p_customer_id and is_active=true for update;
  if not found then raise exception 'Customer not found or disabled'; end if;
  select stamps_required into v_required from public.loyalty_settings where id=1 and is_active=true;
  if not found then raise exception 'Loyalty program is paused'; end if;
  if v_stamps<v_required then raise exception 'Customer has not earned the reward'; end if;
  v_after:=v_stamps-v_required;
  update public.loyalty_customers set stamps=v_after,updated_at=now() where id=p_customer_id;
  insert into public.loyalty_stamp_events(customer_id,delta,event_type,note,performed_by)
  values(p_customer_id,-v_required,'reward_redeemed','Reward redeemed by admin',auth.uid());
  return v_after;
end;
$$;

revoke all on function public.loyalty_review_stamp_request(uuid,boolean,text) from public,anon;
revoke all on function public.loyalty_adjust_stamps(uuid,integer,text) from public,anon;
revoke all on function public.loyalty_redeem_reward(uuid) from public,anon;
grant execute on function public.loyalty_review_stamp_request(uuid,boolean,text) to authenticated;
grant execute on function public.loyalty_adjust_stamps(uuid,integer,text) to authenticated;
grant execute on function public.loyalty_redeem_reward(uuid) to authenticated;

grant select on public.loyalty_customers to authenticated;
grant select,insert on public.loyalty_stamp_requests to authenticated;
grant select on public.loyalty_stamp_events to authenticated;
grant select,update,insert,delete on public.loyalty_settings to authenticated;
