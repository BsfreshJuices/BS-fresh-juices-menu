-- BS Fresh Juices: menu merchandising, loyalty visibility and contact details
-- Run once in Supabase Dashboard > SQL Editor > New query.
alter table public.products
  add column if not exists is_bestseller boolean not null default false,
  add column if not exists badge_type text;

alter table public.site_settings
  add column if not exists loyalty_visible boolean not null default true,
  add column if not exists contact_phone text,
  add column if not exists contact_whatsapp text,
  add column if not exists contact_instagram text,
  add column if not exists contact_address_en text,
  add column if not exists contact_address_ar text;

alter table public.products
  drop constraint if exists products_badge_type_check;

alter table public.products
  add constraint products_badge_type_check
  check (badge_type is null or badge_type in ('new', 'signature'));
