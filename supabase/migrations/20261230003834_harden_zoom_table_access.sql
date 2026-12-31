-- Migration recuperada do hist?rico remoto de produ??o (20261230003834_harden_zoom_table_access).
-- SQL preservado exatamente como foi aplicado originalmente.
-- Mantida no reposit?rio para que o hist?rico local e remoto sejam 1:1.

-- Harden all ZOOM tables: no anonymous or PUBLIC access.
-- Authenticated users retain CRUD only where owner-scoped RLS policies apply.
DO $$
DECLARE t record;
BEGIN
  FOR t IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r','p')
      AND c.relname LIKE 'zoom\_%' ESCAPE '\'
      AND c.relname <> 'zoom_schema_migrations'
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t.relname);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t.relname);
    EXECUTE format('REVOKE ALL PRIVILEGES ON TABLE public.%I FROM PUBLIC, anon', t.relname);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.%I TO authenticated', t.relname);
  END LOOP;
END $$;

-- Internal migration bookkeeping must not be reachable through the Data API.
ALTER TABLE public.zoom_schema_migrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.zoom_schema_migrations FORCE ROW LEVEL SECURITY;
REVOKE ALL PRIVILEGES ON TABLE public.zoom_schema_migrations FROM PUBLIC, anon, authenticated, service_role;
