-- =============================================================================
-- ZOOM - Migration 004: leitura atômica de todo o snapshot do usuário
-- =============================================================================
-- ADITIVA: cria apenas uma função RPC; não altera nem remove dados existentes.
-- A carga inicial do app passa a ler todas as coleções e configurações em um
-- único snapshot (função STABLE: todas as consultas internas compartilham o
-- mesmo snapshot transacional), evitando estados parciais entre tabelas.
-- SECURITY INVOKER mantém todas as consultas sob RLS e exige auth.uid() igual
-- ao p_user_id informado; se divergirem, retorna NULL.
-- =============================================================================

begin;

create or replace function public.zoom_fetch_account_snapshot(p_user_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select
    case
      when auth.uid() is null or auth.uid() <> p_user_id then null::jsonb
      else jsonb_build_object(
        'ownerId', p_user_id,
        'loadedAt', now(),
        'accounts', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_accounts t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'categories', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_categories t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'subcategories', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_subcategories t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'goals', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_goals t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'zoom_goal_contributions', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_goal_contributions t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'transactions', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_transactions t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'budgets', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_budgets t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'zoom_agenda_entries', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_agenda_entries t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'zoom_reminders', coalesce((
          select jsonb_agg(to_jsonb(t) - 'user_id')
          from public.zoom_reminders t where t.user_id = p_user_id
        ), '[]'::jsonb),
        'settings', (
          select to_jsonb(t) - 'user_id'
          from public.zoom_settings t where t.user_id = p_user_id
        )
      )
    end;
$$;

revoke all on function public.zoom_fetch_account_snapshot(uuid) from public, anon;
grant execute on function public.zoom_fetch_account_snapshot(uuid) to authenticated;

insert into public.zoom_schema_migrations (version)
values ('20261229000200_zoom_atomic_snapshot')
on conflict (version) do nothing;

commit;
