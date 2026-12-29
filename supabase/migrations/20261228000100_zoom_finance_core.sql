-- =============================================================================
-- ZOOM — Migration 001: núcleo financeiro multiusuário (Supabase PostgreSQL)
-- =============================================================================
-- Executar no SQL Editor do Supabase (ou via `supabase db push`).
-- Esta migration é ADITIVA: não apaga nem altera tabelas/registros existentes.
--
-- Princípios:
--   * auth.uid() é a única fonte de propriedade (nunca user_metadata nem body).
--   * PK composta (user_id, id) permite IDs locais (ex.: 'goal_x_c') sem colisão
--     entre usuários e garante integridade referencial dentro do mesmo dono.
--   * RLS FORCE + políticas SELECT/INSERT/UPDATE/DELETE para authenticated.
--   * Trigger impede alteração de user_id mesmo fora de UPDATEs controlados.
--   * anon não recebe nenhum privilégio sobre as tabelas de dados.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- Funções auxiliares
-- -----------------------------------------------------------------------------
create or replace function public.zoom_enforce_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- service_role (Edge Functions / operações administrativas) não é restringido.
  if current_user = 'service_role' then
    return new;
  end if;

  if auth.uid() is null then
    raise exception 'zoom: sessão autenticada obrigatória';
  end if;

  if tg_op = 'INSERT' then
    new.user_id := auth.uid();
  elsif tg_op = 'UPDATE' then
    if new.user_id is distinct from old.user_id then
      raise exception 'zoom: não é permitido alterar user_id';
    end if;
    new.user_id := auth.uid();
  end if;

  return new;
end;
$$;

create or replace function public.zoom_touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function public.zoom_enforce_owner() from public, anon;
revoke all on function public.zoom_touch_updated_at() from public, anon;
grant execute on function public.zoom_touch_updated_at() to authenticated;

-- -----------------------------------------------------------------------------
-- Contas financeiras
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_accounts (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  name text not null default '',
  type text not null default 'other'
    check (type in ('cash', 'checking', 'savings', 'investment', 'other')),
  initial_balance double precision not null default 0,
  color_hex text not null default '06D6A0',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

-- -----------------------------------------------------------------------------
-- Categorias e subcategorias
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_categories (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  name text not null default '',
  kind text not null default 'both'
    check (kind in ('income', 'expense', 'both')),
  color_hex text not null default '6C5CE7',
  icon_code_point integer not null default 0xe59c,
  sticker text not null default '',
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.zoom_subcategories (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  category_id text not null,
  name text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id),
  foreign key (user_id, category_id)
    references public.zoom_categories(user_id, id) on delete cascade
);

-- -----------------------------------------------------------------------------
-- Metas e contribuições (criadas antes de lançamentos para FK)
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_goals (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  name text not null default '',
  target_amount double precision not null default 0
    check (target_amount >= 0),
  deadline timestamptz,
  color_hex text not null default '06D6A0',
  icon_code_point integer not null default 0xe8f7,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.zoom_goal_contributions (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  goal_id text not null,
  account_id text not null default '',
  amount double precision not null default 0
    check (amount >= 0),
  date timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id),
  foreign key (user_id, goal_id)
    references public.zoom_goals(user_id, id) on delete cascade
);

-- -----------------------------------------------------------------------------
-- Lançamentos (receitas, despesas, recorrências, parcelamentos, transferências)
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_transactions (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  type text not null default 'expense'
    check (type in ('income', 'expense')),
  amount double precision not null default 0
    check (amount >= 0),
  category_id text not null check (category_id <> ''),
  date timestamptz not null default now(),
  account_id text,
  description text not null default '',
  notes text not null default '',
  is_paid boolean,
  recurrence_id text,
  recurrence text
    check (recurrence is null or recurrence in ('weekly', 'biweekly', 'monthly')),
  recurrence_count integer,
  goal_id text,
  goal_contribution_id text,
  transfer_to_account_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id),
  foreign key (user_id, goal_id)
    references public.zoom_goals(user_id, id) on delete cascade
);

-- -----------------------------------------------------------------------------
-- Orçamentos
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_budgets (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  category_id text not null check (category_id <> ''),
  limit_amount double precision not null default 0
    check (limit_amount >= 0),
  month_key text not null check (month_key ~ '^[0-9]{4}-[0-9]{2}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

-- -----------------------------------------------------------------------------
-- Diário / Agenda
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_agenda_entries (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  date timestamptz not null default now(),
  title text not null default '',
  content text not null default '',
  mood text not null default 'neutral'
    check (mood in ('great', 'good', 'neutral', 'bad', 'awful')),
  color_hex text not null default '6C5CE7',
  tags text[] not null default '{}',
  rating integer not null default 0 check (rating between 0 and 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

-- -----------------------------------------------------------------------------
-- Lembretes / Agendamentos
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_reminders (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  title text not null default '',
  date_time timestamptz not null default now(),
  message text not null default '',
  repeat text not null default 'none'
    check (repeat in ('none', 'daily', 'weekly', 'monthly')),
  enabled boolean not null default true,
  sound_path text,
  linked_type text,
  linked_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

-- -----------------------------------------------------------------------------
-- Configurações e preferências (uma linha por usuário)
-- PIN em texto plano NUNCA é enviado: apenas pin_hash + pin_salt.
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_settings (
  user_id uuid primary key
    references auth.users(id) on delete cascade,
  onboarding_done boolean not null default false,
  user_name text not null default '',
  currency_code text not null default 'BRL',
  theme_mode text not null default 'system'
    check (theme_mode in ('system', 'light', 'dark')),
  seed_color_hex text not null default '6C5CE7',
  accent_color_hex text not null default '00B894',
  background_image_path text,
  profile_image_path text,
  background_opacity double precision not null default 0.12,
  card_opacity double precision not null default 1.0,
  font_scale double precision not null default 1.0,
  use_rounded_cards boolean not null default true,
  sound_enabled boolean not null default true,
  tap_sound_path text,
  notification_sound_path text,
  haptics_enabled boolean not null default true,
  notifications_enabled boolean not null default true,
  backup_email text not null default '',
  backup_reminder_enabled boolean not null default false,
  backup_reminder_hour integer not null default 20,
  backup_reminder_minute integer not null default 0,
  overdue_reminder_enabled boolean not null default true,
  overdue_reminder_hour integer not null default 9,
  overdue_reminder_minute integer not null default 0,
  last_backup_at timestamptz,
  pin_enabled boolean not null default false,
  pin_hash text,
  pin_salt text,
  pin_attempts integer not null default 0,
  pin_locked_until timestamptz,
  hide_balance boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- Índices para consultas por usuário e período
-- -----------------------------------------------------------------------------
create index if not exists zoom_transactions_user_date_idx
  on public.zoom_transactions (user_id, date desc);
create index if not exists zoom_transactions_user_category_idx
  on public.zoom_transactions (user_id, category_id);
create index if not exists zoom_transactions_user_recurrence_idx
  on public.zoom_transactions (user_id, recurrence_id);
create index if not exists zoom_transactions_user_goal_idx
  on public.zoom_transactions (user_id, goal_id);
create index if not exists zoom_categories_user_name_idx
  on public.zoom_categories (user_id, name);
create index if not exists zoom_budgets_user_month_idx
  on public.zoom_budgets (user_id, month_key);
create index if not exists zoom_goal_contributions_user_goal_idx
  on public.zoom_goal_contributions (user_id, goal_id);
create index if not exists zoom_agenda_user_date_idx
  on public.zoom_agenda_entries (user_id, date desc);
create index if not exists zoom_reminders_user_datetime_idx
  on public.zoom_reminders (user_id, date_time);
create index if not exists zoom_subcategories_user_category_idx
  on public.zoom_subcategories (user_id, category_id);

-- -----------------------------------------------------------------------------
-- Triggers de propriedade e updated_at
-- -----------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array[
    'zoom_accounts', 'zoom_categories', 'zoom_subcategories',
    'zoom_goals', 'zoom_goal_contributions', 'zoom_transactions',
    'zoom_budgets', 'zoom_agenda_entries', 'zoom_reminders', 'zoom_settings'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('drop trigger if exists zoom_enforce_owner_trg on public.%I', t);
    execute format(
      'create trigger zoom_enforce_owner_trg before insert or update on public.%I '
      'for each row execute function public.zoom_enforce_owner()', t
    );
    execute format('drop trigger if exists zoom_touch_updated_at_trg on public.%I', t);
    execute format(
      'create trigger zoom_touch_updated_at_trg before update on public.%I '
      'for each row execute function public.zoom_touch_updated_at()', t
    );
  end loop;
end $$;

-- -----------------------------------------------------------------------------
-- Políticas RLS: cada usuário acessa exclusivamente seus próprios registros
-- -----------------------------------------------------------------------------
do $$
declare
  t text;
  owner_expr text;
begin
  foreach t in array array[
    'zoom_accounts', 'zoom_categories', 'zoom_subcategories',
    'zoom_goals', 'zoom_goal_contributions', 'zoom_transactions',
    'zoom_budgets', 'zoom_agenda_entries', 'zoom_reminders', 'zoom_settings'
  ] loop
    owner_expr := case when t = 'zoom_settings' then 'user_id = auth.uid()' else 'user_id = auth.uid()' end;

    execute format('drop policy if exists %I on public.%I', t || '_select_own', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using (%s)',
      t || '_select_own', t, owner_expr
    );

    execute format('drop policy if exists %I on public.%I', t || '_insert_own', t);
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (%s)',
      t || '_insert_own', t, owner_expr
    );

    execute format('drop policy if exists %I on public.%I', t || '_update_own', t);
    execute format(
      'create policy %I on public.%I for update to authenticated using (%s) with check (%s)',
      t || '_update_own', t, owner_expr, owner_expr
    );

    execute format('drop policy if exists %I on public.%I', t || '_delete_own', t);
    execute format(
      'create policy %I on public.%I for delete to authenticated using (%s)',
      t || '_delete_own', t, owner_expr
    );
  end loop;
end $$;

-- -----------------------------------------------------------------------------
-- GRANTs: somente authenticated; anon não vê nenhuma tabela de dados
-- -----------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array[
    'zoom_accounts', 'zoom_categories', 'zoom_subcategories',
    'zoom_goals', 'zoom_goal_contributions', 'zoom_transactions',
    'zoom_budgets', 'zoom_agenda_entries', 'zoom_reminders', 'zoom_settings'
  ] loop
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
  end loop;
end $$;

-- Registro de versão
create table if not exists public.zoom_schema_migrations (
  version text primary key,
  applied_at timestamptz not null default now()
);
insert into public.zoom_schema_migrations (version)
values ('20261228000100_zoom_finance_core')
on conflict (version) do nothing;

commit;
