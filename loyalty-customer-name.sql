-- BS Fresh Juices: add customer names to loyalty profiles.
-- Run once in Supabase SQL Editor. Existing stamps and requests are preserved.

alter table public.loyalty_customers
  add column if not exists full_name text;

drop function if exists public.loyalty_register_customer();
create or replace function public.loyalty_register_customer(p_full_name text default null)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_email text;
  v_name text;
  v_customer public.loyalty_customers%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Please sign in first';
  end if;

  select lower(email) into v_email
  from auth.users
  where id = auth.uid() and email_confirmed_at is not null;

  if v_email is null then
    raise exception 'Verify your email address first';
  end if;

  v_name := nullif(trim(p_full_name), '');
  if v_name is not null and char_length(v_name) < 2 then
    raise exception 'Please enter your full name';
  end if;

  insert into public.loyalty_customers(user_id, email, full_name)
  values (auth.uid(), v_email, v_name)
  on conflict (user_id) do update
    set full_name = coalesce(excluded.full_name, public.loyalty_customers.full_name),
        email = excluded.email,
        updated_at = now();

  select * into v_customer
  from public.loyalty_customers
  where user_id = auth.uid();

  return jsonb_build_object(
    'id', v_customer.id,
    'email', v_customer.email,
    'full_name', v_customer.full_name,
    'stamps', v_customer.stamps,
    'is_active', v_customer.is_active
  );
end;
$$;

revoke all on function public.loyalty_register_customer(text) from public, anon;
grant execute on function public.loyalty_register_customer(text) to authenticated;
