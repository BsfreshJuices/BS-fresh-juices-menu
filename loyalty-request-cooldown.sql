-- BS Fresh Juices: prevent repeated customer stamp requests.
-- Apply once in Supabase SQL Editor.
-- A customer may submit one request every 30 minutes, regardless of whether
-- the previous request is pending, approved, or rejected.

create or replace function public.enforce_loyalty_stamp_request_cooldown()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_locked_customer_id uuid;
  v_last_request timestamptz;
begin
  -- Serialize simultaneous requests from the same customer.
  select id
    into v_locked_customer_id
    from public.loyalty_customers
   where id = new.customer_id
   for update;

  select max(requested_at)
    into v_last_request
    from public.loyalty_stamp_requests
   where customer_id = new.customer_id;

  if v_last_request is not null
     and v_last_request > now() - interval '30 minutes' then
    raise exception 'يمكنك طلب ختم جديد بعد مرور 30 دقيقة على آخر طلب.'
      using errcode = 'P0001';
  end if;

  return new;
end;
$$;

drop trigger if exists loyalty_stamp_request_cooldown
  on public.loyalty_stamp_requests;

create trigger loyalty_stamp_request_cooldown
before insert on public.loyalty_stamp_requests
for each row
execute function public.enforce_loyalty_stamp_request_cooldown();
