alter table public.site_settings
  add column if not exists loyalty_link_en text,
  add column if not exists loyalty_link_ar text,
  add column if not exists loyalty_card_title_en text,
  add column if not exists loyalty_card_title_ar text;
