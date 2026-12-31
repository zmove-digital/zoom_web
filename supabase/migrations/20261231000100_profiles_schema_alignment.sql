-- =============================================================================
-- ZOOM - Migration 007: alinhamento estrutural de profiles e grants finais
-- =============================================================================
-- ADITIVA e IDEMPOTENTE: n?o apaga dados e n?o altera migrations anteriores.
--
-- Contexto: em produ??o a tabela profiles foi criada manualmente antes da 001,
-- sem created_at, sem NOT NULL em subscription_status/updated_at, sem o CHECK
-- de status e sem ON DELETE CASCADE na FK para auth.users. Al?m disso a 005 usa
-- "create table if not exists", que preserva a estrutura pr?-existente, e os
-- scripts remotos de hardening podem conceder privil?gios residuais em tabelas
-- zoom_* em bancos rec?m-criados ou fora de ordem.
--
-- Esta migration fecha o estado final desejado da 005 de forma determin?stica,
-- independentemente da ordem em que scripts hist?ricos foram executados.
-- =============================================================================

begin;

-- Contexto administrativo de migration (sem JWT de usu?rio): informa ao trigger
-- zoom_validate_subscription_transition que este backfill ? executado pelo servidor,
-- usando o ramo service_role j? previsto na 005. V?lido apenas nesta transa??o.
select set_config('request.jwt.claim.role', 'service_role', true);

-- -----------------------------------------------------------------------------
-- 1. Colunas ausentes em profiles (s? adiciona o que falta)
-- -----------------------------------------------------------------------------
alter table public.profiles
  add column if not exists email text,
  add column if not exists trial_started_at timestamptz,
  add column if not exists subscription_status text default 'trial',
  add column if not exists product_id text,
  add column if not exists purchase_token text,
  add column if not exists mercadopago_customer_id text,
  add column if not exists subscription_expires_at timestamptz,
  add column if not exists updated_at timestamptz default now();

-- created_at: quando adicionado agora, preenche com a data real de cadastro (auth.users)
do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'profiles' and column_name = 'created_at'
  ) then
    alter table public.profiles add column created_at timestamptz default now();
    update public.profiles p
       set created_at = u.created_at
      from auth.users u
     where u.id = p.id
       and u.created_at is not null;
  end if;
end $$;

-- -----------------------------------------------------------------------------
-- 2. Defaults, NOT NULL, CHECK de status e FK ON DELETE CASCADE
-- -----------------------------------------------------------------------------
update public.profiles set subscription_status = 'trial' where subscription_status is null;
update public.profiles set updated_at = now() where updated_at is null;
update public.profiles set created_at = now() where created_at is null;

alter table public.profiles alter column subscription_status set default 'trial';
alter table public.profiles alter column subscription_status set not null;
alter table public.profiles alter column updated_at set default now();
alter table public.profiles alter column updated_at set not null;
alter table public.profiles alter column created_at set default now();
alter table public.profiles alter column created_at set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and conname = 'profiles_subscription_status_check'
  ) then
    alter table public.profiles
      add constraint profiles_subscription_status_check
      check (subscription_status in ('trial', 'active', 'canceled', 'expired'));
  end if;
end $$;

do $$
declare
  v_fkdef text;
begin
  select pg_get_constraintdef(c.oid) into v_fkdef
    from pg_constraint c
   where c.conrelid = 'public.profiles'::regclass
     and c.conname = 'profiles_id_fkey';

  if v_fkdef is null or position('ON DELETE CASCADE' in v_fkdef) = 0 then
    alter table public.profiles drop constraint if exists profiles_id_fkey;
    alter table public.profiles
      add constraint profiles_id_fkey
      foreign key (id) references auth.users(id) on delete cascade;
  end if;
end $$;

-- -----------------------------------------------------------------------------
-- 3. RLS e policies can?nicas (remove policies antigas duplicadas equivalentes)
-- -----------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.profiles force row level security;

drop policy if exists "Users can read own profile" on public.profiles;
drop policy if exists "Users can update own profile" on public.profiles;

drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select to authenticated
  using (id = auth.uid());

drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles
  for insert to authenticated
  with check (id = auth.uid());

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- -----------------------------------------------------------------------------
-- 4. Grants finais estritos (modelo da 005: cliente s? l? o pr?prio perfil e
--    atualiza email/updated_at; pagamentos/ativa??o s? via servidor service_role)
-- -----------------------------------------------------------------------------
revoke all on table public.profiles from public, anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (email, updated_at) on table public.profiles to authenticated;
grant select, insert, update, delete on table public.profiles to service_role;

revoke all on table public.zoom_processed_payments from public, anon, authenticated;
grant select on table public.zoom_processed_payments to authenticated;
grant select, insert on table public.zoom_processed_payments to service_role;

-- -----------------------------------------------------------------------------
-- 5. Registro na tabela interna de vers?es do projeto
-- -----------------------------------------------------------------------------
insert into public.zoom_schema_migrations (version)
values ('20261231000100_profiles_schema_alignment')
on conflict (version) do nothing;

commit;
