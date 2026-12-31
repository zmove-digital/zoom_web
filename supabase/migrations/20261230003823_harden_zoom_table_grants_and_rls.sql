-- Migration recuperada do hist?rico remoto de produ??o (20261230003823_harden_zoom_table_grants_and_rls).
-- SQL preservado exatamente como foi aplicado originalmente.
-- Mantida no reposit?rio para que o hist?rico local e remoto sejam 1:1.

-- Ensure every ZOOM table remains protected by RLS.
ALTER TABLE public.zoom_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_accounts FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_categories FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_subcategories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_subcategories FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_goals FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_goal_contributions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_goal_contributions FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_transactions FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_budgets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_budgets FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_agenda_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_agenda_entries FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_reminders FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_settings FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_backup_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_backup_snapshots FORCE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_sync_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_sync_state FORCE ROW LEVEL SECURITY;

-- The migration ledger has no user_id and is not a client-facing table.
ALTER TABLE public.zoom_schema_migrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_schema_migrations FORCE ROW LEVEL SECURITY;
REVOKE ALL PRIVILEGES ON TABLE public.zoom_schema_migrations FROM PUBLIC, anon, authenticated;

-- Remove all anonymous/public table privileges from user data tables.
REVOKE ALL PRIVILEGES ON TABLE
  public.zoom_accounts,
  public.zoom_categories,
  public.zoom_subcategories,
  public.zoom_goals,
  public.zoom_goal_contributions,
  public.zoom_transactions,
  public.zoom_budgets,
  public.zoom_agenda_entries,
  public.zoom_reminders,
  public.zoom_settings,
  public.zoom_backup_snapshots,
  public.zoom_sync_state
FROM PUBLIC, anon;

-- Signed-in clients receive CRUD privileges; RLS policies restrict rows to auth.uid() = user_id.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
  public.zoom_accounts,
  public.zoom_categories,
  public.zoom_subcategories,
  public.zoom_goals,
  public.zoom_goal_contributions,
  public.zoom_transactions,
  public.zoom_budgets,
  public.zoom_agenda_entries,
  public.zoom_reminders,
  public.zoom_settings,
  public.zoom_backup_snapshots,
  public.zoom_sync_state
TO authenticated;
