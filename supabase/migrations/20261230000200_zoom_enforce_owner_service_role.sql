-- =============================================================================
-- ZOOM - Migration 006: correção da identificação de service_role no trigger de ownership
-- =============================================================================
-- ADITIVA: preserva registros existentes e não altera migrations anteriores.
-- A migration 001 (zoom_finance_core) já foi aplicada em produção e permanece inalterada.
-- Esta migration corrige a função zoom_enforce_owner() para identificar corretamente
-- a role service_role dentro de funções SECURITY DEFINER e triggers.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- Correção da função zoom_enforce_owner()
-- -----------------------------------------------------------------------------
-- PROBLEMA: A implementação anterior usava session_user = 'service_role',
-- mas session_user NÃO é alterado por SET ROLE (apenas por SET SESSION AUTHORIZATION).
-- O PostgREST usa SET LOCAL ROLE service_role, que altera current_setting('role'),
-- mas NÃO altera session_user.
--
-- SOLUÇÃO: Usar current_setting('role') que retorna a role efetiva da sessão
-- e É alterada por SET ROLE. Isso funciona corretamente dentro de funções
-- SECURITY DEFINER e triggers, pois a role efetiva da sessão é mantida.
--
-- VERIFICAÇÃO ADICIONAL: current_setting('request.jwt.claim.role', true)
-- captura o claim 'role' do JWT quando o PostgREST define o GUC request.jwt.claims.
-- Isso fornece defesa em profundidade, mas NÃO substitui a verificação principal.
-- -----------------------------------------------------------------------------

create or replace function public.zoom_enforce_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- service_role (Edge Functions / operações administrativas) não é restringido.
  -- Em funções SECURITY DEFINER, current_user retorna o owner da função (postgres).
  -- A role real da sessão está em current_setting('role') que É alterada por SET ROLE.
  -- session_user NÃO é alterado por SET ROLE (apenas por SET SESSION AUTHORIZATION).
  if current_setting('role') = 'service_role' then
    return new;
  end if;

  -- Defesa em profundidade: claim JWT quando disponível (PostgREST define GUC request.jwt.claims)
  if current_setting('request.jwt.claim.role', true) = 'service_role' then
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

-- Recria o trigger em todas as tabelas que o utilizam (idempotente)
do $$
declare
  t text;
begin
  foreach t in array array[
    'zoom_accounts', 'zoom_categories', 'zoom_subcategories',
    'zoom_goals', 'zoom_goal_contributions', 'zoom_transactions',
    'zoom_budgets', 'zoom_agenda_entries', 'zoom_reminders', 'zoom_settings',
    'zoom_backup_snapshots', 'zoom_sync_state', 'zoom_processed_payments'
  ] loop
    execute format('drop trigger if exists zoom_enforce_owner_trg on public.%I', t);
    execute format(
      'create trigger zoom_enforce_owner_trg before insert or update on public.%I '
      'for each row execute function public.zoom_enforce_owner()', t
    );
  end loop;
end $$;

-- Garante grants corretos
revoke all on function public.zoom_enforce_owner() from public, anon;
grant execute on function public.zoom_enforce_owner() to authenticated, service_role;

insert into public.zoom_schema_migrations (version)
values ('20261230000200_zoom_enforce_owner_service_role')
on conflict (version) do nothing;

commit;