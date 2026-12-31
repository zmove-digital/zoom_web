-- =============================================================================
-- ZOOM - Migration 003: corrigir trigger de updated_at em zoom_sync_state
-- =============================================================================
-- ADITIVA: preserva registros existentes e nao altera migrations anteriores.
-- A migration 002 cria zoom_touch_updated_at_trg sobre zoom_sync_state, cuja
-- funcao zoom_touch_updated_at() atribui NEW.updated_at := now(). Como
-- zoom_sync_state nao possui coluna updated_at, UPDATEs nessa tabela falham.
--
-- Correcao: adiciona a coluna updated_at (compativel com o trigger existente)
-- e a mantem atualizada por default + trigger. Nenhum dado e removido.
-- =============================================================================

begin;

alter table public.zoom_sync_state
  add column if not exists updated_at timestamptz not null default now();

-- Recria o trigger de updated_at de forma idempotente, mantendo o mesmo nome.
drop trigger if exists zoom_touch_updated_at_trg on public.zoom_sync_state;
create trigger zoom_touch_updated_at_trg
  before update on public.zoom_sync_state
  for each row execute function public.zoom_touch_updated_at();

insert into public.zoom_schema_migrations (version)
values ('20261229000100_zoom_sync_state_updated_at')
on conflict (version) do nothing;

commit;
