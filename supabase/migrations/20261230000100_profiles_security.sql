-- =============================================================================
-- ZOOM - Migration 005: segurança da tabela profiles
-- =============================================================================
-- ADITIVA: preserva registros existentes e não altera migrations anteriores.
-- A tabela profiles é criada manualmente (setup guide) e alterada por script avulso.
-- Esta migration adiciona RLS FORCE, policies restritivas, grants por coluna,
-- trigger de validação de transições de assinatura e RPC de ativação.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- 1. Garantir que a tabela profiles existe com a estrutura esperada
-- -----------------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  trial_started_at timestamptz,
  subscription_status text not null default 'trial'
    check (subscription_status in ('trial', 'active', 'canceled', 'expired')),
  product_id text,
  purchase_token text,
  mercadopago_customer_id text,
  subscription_expires_at timestamptz,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- 2. RLS FORCE ROW LEVEL SECURITY
-- -----------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.profiles force row level security;

-- -----------------------------------------------------------------------------
-- 3. Triggers: ownership + updated_at
-- -----------------------------------------------------------------------------
-- IMPORTANTE: profiles usa 'id' (PK) como identificador, não 'user_id'.
-- O trigger zoom_enforce_owner() tenta escrever em new.user_id, que não existe em profiles.
-- Portanto, NÃO instalamos zoom_enforce_owner_trg em profiles.
-- A validação de ownership é feita pelo trigger zoom_validate_subscription_transition.

drop trigger if exists zoom_touch_updated_at_trg on public.profiles;
create trigger zoom_touch_updated_at_trg
  before update on public.profiles
  for each row execute function public.zoom_touch_updated_at();

-- -----------------------------------------------------------------------------
-- 4. Trigger de validação de transições de assinatura
--    Permite apenas transições válidas para usuários comuns.
--    service_role (via RPC) pode fazer qualquer transição válida de negócio.
-- -----------------------------------------------------------------------------
create or replace function public.zoom_validate_subscription_transition()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_status text;
  v_new_status text;
  v_old_product_id text;
  v_new_product_id text;
  v_old_expires_at timestamptz;
  v_new_expires_at timestamptz;
  v_old_trial_started timestamptz;
  v_new_trial_started timestamptz;
  v_is_service_role boolean;
begin
  -- service_role não é restringido (operações administrativas via RPC)
  -- Em trigger SECURITY DEFINER, current_user = owner da função (postgres).
  -- A role real da sessão está em current_setting('role').
  -- session_user NÃO é alterado por SET ROLE.
  if current_setting('role') = 'service_role' then
    return new;
  end if;

  -- Defesa em profundidade: claim JWT quando disponível
  if current_setting('request.jwt.claim.role', true) = 'service_role' then
    return new;
  end if;

  -- Usuário autenticado obrigatório
  if auth.uid() is null then
    raise exception 'zoom: sessão autenticada obrigatória';
  end if;

  -- Não permitir mudança de id (profiles usa 'id' como PK)
  if new.id is distinct from old.id then
    raise exception 'zoom: não é permitido alterar id do perfil';
  end if;

  -- Capturar valores antigos e novos dos campos sensíveis
  v_old_status := old.subscription_status;
  v_new_status := new.subscription_status;
  v_old_product_id := old.product_id;
  v_new_product_id := new.product_id;
  v_old_expires_at := old.subscription_expires_at;
  v_new_expires_at := new.subscription_expires_at;
  v_old_trial_started := old.trial_started_at;
  v_new_trial_started := new.trial_started_at;

  -- Regra: usuário comum NÃO pode alterar campos de assinatura/pagamento
  -- Estas alterações só devem ocorrer via RPC activate_subscription (service_role)
  if v_new_status is distinct from v_old_status then
    raise exception 'zoom: subscription_status só pode ser alterado via ativação de assinatura no servidor';
  end if;

  if v_new_product_id is distinct from v_old_product_id then
    raise exception 'zoom: product_id só pode ser alterado via ativação de assinatura no servidor';
  end if;

  if v_new_expires_at is distinct from v_old_expires_at then
    raise exception 'zoom: subscription_expires_at só pode ser alterado via ativação de assinatura no servidor';
  end if;

  if v_new_trial_started is distinct from v_old_trial_started then
    raise exception 'zoom: trial_started_at só pode ser definido na criação do perfil (check-entitlement)';
  end if;

  -- purchase_token: create-pix-payment atualiza (service_role via RPC ou direto)
  -- Como create-pix-payment usa service_role, permitimos aqui para service_role
  -- Usuário comum não deve alterar
  if new.purchase_token is distinct from old.purchase_token and not v_is_service_role then
    raise exception 'zoom: purchase_token só pode ser alterado pelo servidor';
  end if;

  -- email: usuário pode atualizar seu próprio email (se necessário no futuro)
  -- mercadopago_customer_id: apenas serviço
  if new.mercadopago_customer_id is distinct from old.mercadopago_customer_id and not v_is_service_role then
    raise exception 'zoom: mercadopago_customer_id só pode ser alterado pelo servidor';
  end if;

  return new;
end;
$$;

drop trigger if exists zoom_validate_subscription_trg on public.profiles;
create trigger zoom_validate_subscription_trg
  before update on public.profiles
  for each row execute function public.zoom_validate_subscription_transition();

revoke all on function public.zoom_validate_subscription_transition() from public, anon;
grant execute on function public.zoom_validate_subscription_transition() to authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 5. Policies RLS
-- -----------------------------------------------------------------------------
-- SELECT: próprio perfil
drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select to authenticated
  using (id = auth.uid());

-- INSERT: apenas na criação do próprio perfil (check-entitlement usa service_role + upsert)
-- Usuário comum não deve inserir diretamente
drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles
  for insert to authenticated
  with check (id = auth.uid());

-- UPDATE: próprio perfil, mas campos sensíveis bloqueados pelo trigger
-- O WITH CHECK garante que a linha alvo seja do próprio usuário
drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- DELETE: não permitido (perfil segue ciclo de vida do auth.users via cascade)
-- Não criamos policy DELETE para authenticated

-- -----------------------------------------------------------------------------
-- 6. GRANTS: revogar UPDATE em nível de tabela para authenticated nas colunas sensíveis
--    Conceder UPDATE apenas nas colunas permitidas para o usuário comum
-- -----------------------------------------------------------------------------
revoke all on table public.profiles from public, anon, authenticated;

-- authenticated: SELECT + UPDATE apenas nas colunas permitidas
grant select on table public.profiles to authenticated;
grant update (
  email,
  updated_at
) on table public.profiles to authenticated;

-- service_role: acesso total (para Edge Functions e RPCs)
grant select, insert, update, delete on table public.profiles to service_role;

-- -----------------------------------------------------------------------------
-- 7. Tabela de idempotência: zoom_processed_payments (DEVE VIR ANTES DA RPC)
-- -----------------------------------------------------------------------------
create table if not exists public.zoom_processed_payments (
  payment_id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id text not null,
  expires_at timestamptz not null,
  processed_at timestamptz not null default now()
);

alter table public.zoom_processed_payments enable row level security;
alter table public.zoom_processed_payments force row level security;

drop trigger if exists zoom_enforce_owner_trg on public.zoom_processed_payments;
create trigger zoom_enforce_owner_trg
  before insert or update on public.zoom_processed_payments
  for each row execute function public.zoom_enforce_owner();

-- IMPORTANTE: NÃO instalamos zoom_touch_updated_at_trg em zoom_processed_payments
-- porque a tabela não possui coluna updated_at. O trigger zoom_touch_updated_at()
-- tentaria escrever em NEW.updated_at, que não existe.
-- O campo processed_at já registra quando o pagamento foi processado.

drop policy if exists zoom_processed_payments_select_own on public.zoom_processed_payments;
create policy zoom_processed_payments_select_own on public.zoom_processed_payments
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists zoom_processed_payments_insert_own on public.zoom_processed_payments;
create policy zoom_processed_payments_insert_own on public.zoom_processed_payments
  for insert to authenticated
  with check (user_id = auth.uid());

-- service_role precisa inserir (webhook via RPC)
grant select, insert on table public.zoom_processed_payments to service_role;
grant select on table public.zoom_processed_payments to authenticated;

-- -----------------------------------------------------------------------------
-- 8. RPC: activate_subscription
--     Segura, SECURITY DEFINER, apenas service_role pode executar.
--     A autorização é feita via GRANT EXECUTE (revoke all + grant to service_role).
--     Não há necessidade de verificação adicional dentro da função.
--     Valida pagamento, registra idempotência atômica, atualiza perfil.
-- -----------------------------------------------------------------------------
create or replace function public.zoom_activate_subscription(
  p_user_id uuid,
  p_payment_id text,
  p_product_id text,
  p_expires_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_profile public.profiles%rowtype;
  v_existing public.zoom_processed_payments%rowtype;
begin
  -- Validação de parâmetros obrigatórios
  if p_user_id is null or p_payment_id is null or p_product_id is null or p_expires_at is null then
    raise exception 'zoom: parâmetros obrigatórios ausentes';
  end if;

  -- Validação de product_id: não nulo, não vazio, não apenas espaços
  if p_product_id is null then
    raise exception 'zoom: product_id não pode ser nulo';
  end if;

  if btrim(p_product_id) = '' then
    raise exception 'zoom: product_id não pode ser vazio ou conter apenas espaços';
  end if;

  -- ---------------------------------------------------------------------------
  -- IDEMPOTÊNCIA ATÔMICA COM VALIDAÇÃO DE COERÊNCIA
  -- ---------------------------------------------------------------------------
  -- Tentar inserir o registro de pagamento processado.
  -- INSERT ... ON CONFLICT DO NOTHING é atômico.
  -- Se FOUND = true: inseriu (pagamento novo).
  -- Se FOUND = false: conflito, já existia.
  -- ---------------------------------------------------------------------------
  insert into public.zoom_processed_payments (payment_id, user_id, product_id, expires_at, processed_at)
  values (p_payment_id, p_user_id, p_product_id, p_expires_at, now())
  on conflict (payment_id) do nothing;

  if not found then
    -- -----------------------------------------------------------------------
    -- CENÁRIO B: PAGAMENTO REPETIDO (conflito detectado)
    -- -----------------------------------------------------------------------
    -- Buscar registro existente para validar coerência
    select * into v_existing
    from public.zoom_processed_payments
    where payment_id = p_payment_id;

    if not found then
      -- Race condition improvável: conflito ocorreu mas registro sumiu
      raise exception 'zoom: payment_id % em estado inconsistente (conflito mas registro ausente)', p_payment_id;
    end if;

    -- Validar coerência: payment_id deve pertencer ao mesmo user_id e product_id
    if v_existing.user_id <> p_user_id then
      raise exception 'zoom: payment_id % já associado a outro usuário (user_id: %)',
        p_payment_id, v_existing.user_id;
    end if;

    if v_existing.product_id <> p_product_id then
      raise exception 'zoom: payment_id % já associado a outro produto (product_id: %)',
        p_payment_id, v_existing.product_id;
    end if;

    -- IMUTABILIDADE: não alterar expires_at nem processed_at em repetição.
    -- Renovações devem usar novo payment_id.

    -- Pagamento já processado: retornar estado atual sem erro (idempotência)
    select * into v_profile from public.profiles where id = p_user_id;
    if not found then
      raise exception 'zoom: perfil não encontrado para user_id %', p_user_id;
    end if;
    return jsonb_build_object(
      'already_processed', true,
      'subscription_status', v_profile.subscription_status,
      'subscription_expires_at', v_profile.subscription_expires_at
    );
  end if;

  -- -----------------------------------------------------------------------
  -- CENÁRIO A: PAGAMENTO NOVO (inserção bem-sucedida)
  -- -----------------------------------------------------------------------
  -- Buscar perfil (pode não existir ainda - check-entitlement cria no primeiro acesso)
  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception 'zoom: perfil não encontrado para user_id %', p_user_id;
  end if;

  -- Atualizar perfil com dados da assinatura ativa
  -- UPDATE ... RETURNING para obter valores efetivamente gravados
  update public.profiles
  set
    subscription_status = 'active',
    product_id = p_product_id,
    purchase_token = p_payment_id,
    subscription_expires_at = p_expires_at,
    updated_at = now()
  where id = p_user_id
  returning subscription_status, subscription_expires_at, product_id, purchase_token
  into v_profile.subscription_status, v_profile.subscription_expires_at, v_profile.product_id, v_profile.purchase_token;

  if not found then
    raise exception 'zoom: falha ao atualizar perfil para user_id %', p_user_id;
  end if;

  -- O pagamento já foi registrado pelo INSERT inicial (linha 220) que teve sucesso (FOUND = true).
  -- Não é necessário um segundo INSERT aqui. A transação é atômica:
  -- se o UPDATE falhar, o INSERT inicial será revertido automaticamente.

  -- Retornar novo estado com valores efetivamente gravados
  return jsonb_build_object(
    'already_processed', false,
    'subscription_status', v_profile.subscription_status,
    'subscription_expires_at', v_profile.subscription_expires_at,
    'product_id', v_profile.product_id,
    'purchase_token', v_profile.purchase_token
  );
end;
$$;

-- Autorização via GRANT: apenas service_role pode executar
revoke all on function public.zoom_activate_subscription(uuid, text, text, timestamptz) from public, anon, authenticated;
grant execute on function public.zoom_activate_subscription(uuid, text, text, timestamptz) to service_role;

-- -----------------------------------------------------------------------------
-- 9. Registro de versão
-- -----------------------------------------------------------------------------
insert into public.zoom_schema_migrations (version)
values ('20261230000100_profiles_security')
on conflict (version) do nothing;

commit;