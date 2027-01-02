-- ZOOM - Vinculo da assinatura recorrente Mercado Pago ao perfil
-- ADITIVA e IDEMPOTENTE.

begin;

alter table public.profiles
  add column if not exists mp_subscription_id text,
  add column if not exists mp_subscription_synced_at timestamptz;

create index if not exists profiles_mp_subscription_id_idx
  on public.profiles (mp_subscription_id);

grant select, insert, update, delete on table public.profiles to service_role;

insert into public.zoom_schema_migrations (version)
values ('20270102000100_profiles_mp_subscription')
on conflict (version) do nothing;

commit;
