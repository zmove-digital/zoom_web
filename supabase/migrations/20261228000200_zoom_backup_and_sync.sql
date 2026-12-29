-- =============================================================================
-- ZOOM — Migration 002: backup centralizado e estado de sincronização
-- =============================================================================
-- ADITIVA: não apaga nem altera registros existentes.
-- O backup centralizado é um histórico de snapshots pertencentes ao usuário,
-- separado do cache local (que é apenas temporário).
-- =============================================================================

begin;

create table if not exists public.zoom_backup_snapshots (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  id text not null,
  label text not null default '',
  encryption text not null default 'none'
    check (encryption in ('none', 'AES-256-GCM')),
  payload jsonb not null,
  sha256 text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

create index if not exists zoom_backup_snapshots_user_created_idx
  on public.zoom_backup_snapshots (user_id, created_at desc);

create table if not exists public.zoom_sync_state (
  user_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  collection text not null,
  last_synced_at timestamptz not null default now(),
  primary key (user_id, collection)
);

alter table public.zoom_backup_snapshots enable row level security;
alter table public.zoom_backup_snapshots force row level security;
alter table public.zoom_sync_state enable row level security;
alter table public.zoom_sync_state force row level security;

do $$
declare
  t text;
begin
  foreach t in array array['zoom_backup_snapshots', 'zoom_sync_state'] loop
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

do $$
declare
  t text;
begin
  foreach t in array array['zoom_backup_snapshots', 'zoom_sync_state'] loop
    execute format('drop policy if exists %I on public.%I', t || '_select_own', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using (user_id = auth.uid())',
      t || '_select_own', t
    );
    execute format('drop policy if exists %I on public.%I', t || '_insert_own', t);
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (user_id = auth.uid())',
      t || '_insert_own', t
    );
    execute format('drop policy if exists %I on public.%I', t || '_update_own', t);
    execute format(
      'create policy %I on public.%I for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid())',
      t || '_update_own', t
    );
    execute format('drop policy if exists %I on public.%I', t || '_delete_own', t);
    execute format(
      'create policy %I on public.%I for delete to authenticated using (user_id = auth.uid())',
      t || '_delete_own', t
    );
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
  end loop;
end $$;

-- Exportação individual dos dados do próprio usuário.
-- SECURITY INVOKER: roda com as permissões e o JWT do chamador, portanto
-- todas as consultas abaixo continuam sujeitas às políticas RLS.
create or replace function public.zoom_export_account_data()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'exportedAt', now(),
    'ownerId', auth.uid(),
    'accounts', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_accounts t), '[]'::jsonb),
    'categories', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_categories t), '[]'::jsonb),
    'subcategories', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_subcategories t), '[]'::jsonb),
    'goals', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_goals t), '[]'::jsonb),
    'goalContributions', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_goal_contributions t), '[]'::jsonb),
    'transactions', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_transactions t), '[]'::jsonb),
    'budgets', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_budgets t), '[]'::jsonb),
    'agenda', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_agenda_entries t), '[]'::jsonb),
    'reminders', coalesce((select jsonb_agg(to_jsonb(t) - 'user_id') from public.zoom_reminders t), '[]'::jsonb),
    'settings', (select to_jsonb(t) - 'user_id' from public.zoom_settings t where t.user_id = auth.uid())
  );
$$;

revoke all on function public.zoom_export_account_data() from public, anon;
grant execute on function public.zoom_export_account_data() to authenticated;

insert into public.zoom_schema_migrations (version)
values ('20261228000200_zoom_backup_and_sync')
on conflict (version) do nothing;

commit;
