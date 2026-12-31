-- Migration recuperada do hist?rico remoto de produ??o (20261228045005_harden_zoom_profile_access).
-- SQL preservado exatamente como foi aplicado originalmente.
-- Mantida no reposit?rio para que o hist?rico local e remoto sejam 1:1.

begin;

-- These tables are server-managed. Browser roles receive no direct table privileges.
revoke all privileges on table public.profiles from anon, authenticated, public;
revoke all privileges on table public.user_entitlements from anon, authenticated, public;

-- The check-entitlement Edge Function uses the service role and needs these operations.
grant usage on schema public to service_role;
grant select, insert, update on table public.profiles to service_role;

-- Keep profile RLS policies scoped to signed-in users if client grants are ever added later.
drop policy if exists "Users can read own profile" on public.profiles;
create policy "Users can read own profile"
on public.profiles
for select
to authenticated
using (auth.uid() = id);

drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile"
on public.profiles
for update
to authenticated
using (auth.uid() = id)
with check (auth.uid() = id);

commit;
