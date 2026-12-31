-- =============================================================================
-- ZOOM — Testes de segurança da tabela profiles e ativação de assinatura
-- =============================================================================
-- Executar no SQL Editor do Supabase DEPOIS das migrations 001 a 007.
-- Tudo roda dentro de uma transação e termina com ROLLBACK (nada fica gravado).
--
-- Modelo validado (migration 005 + 006 + 007):
--   * authenticated tem SELECT no próprio perfil (RLS) e UPDATE apenas nas
--     colunas (email, updated_at) via GRANT de coluna.
--   * INSERT/DELETE em profiles e UPDATE em colunas de assinatura são bloqueados
--     já no GRANT (SQLSTATE 42501) e também protegidos por policy/trigger.
--   * zoom_activate_subscription só tem EXECUTE para service_role e é idempotente.
--   * service_role insere em zoom_processed_payments passando pelo trigger
--     zoom_enforce_owner corrigido na migration 006.
-- =============================================================================

begin;

insert into auth.users (id, aud, role, email)
values
  ('11111111-1111-4111-8111-111111111111', 'authenticated', 'authenticated', 'zoom_test_a@example.test'),
  ('22222222-2222-4222-8222-222222222222', 'authenticated', 'authenticated', 'zoom_test_b@example.test')
on conflict (id) do nothing;

-- Limpa fixtures de teste anteriores que porventura tenham ficado commitadas (tudo ser? revertido no ROLLBACK)
delete from public.zoom_processed_payments
 where payment_id in ('ORD_TEST_SEC_001', 'pay_forge_1')
    or user_id in ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222');
delete from public.profiles
 where id in ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222');

-- Cria perfis iniciais como administrador (service_role/Edge Function faz isso no app)
insert into public.profiles (id, email, trial_started_at, subscription_status)
values
  ('11111111-1111-4111-8111-111111111111', 'zoom_test_a@example.test', now() - interval '1 day', 'trial'),
  ('22222222-2222-4222-8222-222222222222', 'zoom_test_b@example.test', now() - interval '1 day', 'trial');

create or replace function pg_temp.zoom_act_as(p_user uuid)
returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_user::text, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  execute 'set local role authenticated';
end;
$$;

do $$
declare
  v_a constant uuid := '11111111-1111-4111-8111-111111111111';
  v_b constant uuid := '22222222-2222-4222-8222-222222222222';
  v_count int;
  v_result jsonb;
  v_blocked boolean;
  v_exp1 timestamptz;
  v_exp2 timestamptz;
begin
  -- ==========================================================================
  -- 1. SELECT do próprio perfil funciona; perfil de terceiro é invisível (RLS)
  -- ==========================================================================
  perform pg_temp.zoom_act_as(v_a);
  select count(*) into v_count from public.profiles;
  assert v_count = 1, 'Usuário A deveria ver exatamente o próprio perfil';
  assert (select id from public.profiles) = v_a, 'Usuário A viu perfil de outro usuário';

  select count(*) into v_count from public.profiles where id = v_b;
  assert v_count = 0, 'Usuário A conseguiu ver perfil de B';

  -- ==========================================================================
  -- 2. UPDATE de email/updated_at é permitido
  -- ==========================================================================
  update public.profiles set email = 'novo@example.test', updated_at = now() where id = v_a;
  get diagnostics v_count = row_count;
  assert v_count = 1, 'authenticated deveria atualizar o próprio email';
  assert (select email from public.profiles where id = v_a) = 'novo@example.test', 'Email não foi atualizado';

  -- ==========================================================================
  -- 3. UPDATE de TODAS as colunas sensíveis é bloqueado
  -- ==========================================================================
  v_blocked := false;
  begin
    update public.profiles set subscription_status = 'active' where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated alterou subscription_status';

  v_blocked := false;
  begin
    update public.profiles set product_id = 'zoom_mensal' where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated alterou product_id';

  v_blocked := false;
  begin
    update public.profiles set subscription_expires_at = now() + interval '10 years' where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated alterou subscription_expires_at';

  v_blocked := false;
  begin
    update public.profiles set trial_started_at = now() - interval '100 days' where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated alterou trial_started_at';

  v_blocked := false;
  begin
    update public.profiles set purchase_token = 'forged-token' where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated alterou purchase_token';

  v_blocked := false;
  begin
    update public.profiles set mercadopago_customer_id = 'forged-customer' where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated alterou mercadopago_customer_id';

  -- Confere que nada mudou nas colunas protegidas
  assert (select subscription_status from public.profiles where id = v_a) = 'trial', 'Status mudou após tentativas bloqueadas';
  assert (select product_id from public.profiles where id = v_a) is null, 'product_id mudou após tentativas bloqueadas';

  -- ==========================================================================
  -- 4. INSERT, DELETE e UPDATE em perfil de outro usuário são bloqueados
  -- ==========================================================================
  v_blocked := false;
  begin
    insert into public.profiles (id, email, subscription_status)
    values (gen_random_uuid(), 'fake@example.test', 'trial');
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated conseguiu INSERT direto em profiles';

  v_blocked := false;
  begin
    delete from public.profiles where id = v_a;
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated conseguiu DELETE em profiles';

  update public.profiles set email = 'hijack@example.test' where id = v_b;
  get diagnostics v_count = row_count;
  assert v_count = 0, 'Usuário A conseguiu UPDATE no perfil de B';

  -- ==========================================================================
  -- 5. authenticated NÃO consegue executar zoom_activate_subscription
  -- ==========================================================================
  v_blocked := false;
  begin
    v_result := public.zoom_activate_subscription(v_a, 'pay_forge_1', 'zoom_mensal', now() + interval '30 days');
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: authenticated executou zoom_activate_subscription';

  -- ==========================================================================
  -- 6. anon não lê profiles nem zoom_processed_payments
  -- ==========================================================================
  execute 'reset role';
  execute 'set local role anon';
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  perform set_config('request.jwt.claim.role', 'anon', true);

  v_blocked := false;
  begin
    perform 1 from public.profiles limit 1;
  exception when insufficient_privilege then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: anon leu profiles';

  v_blocked := false;
  begin
    perform 1 from public.zoom_processed_payments limit 1;
  exception when insufficient_privilege then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: anon leu zoom_processed_payments';

  -- ==========================================================================
  -- 7. service_role ativa assinatura via RPC (também valida trigger owner na 006)
  -- ==========================================================================
  execute 'reset role';
  execute 'set local role service_role';
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  perform set_config('request.jwt.claim.role', 'service_role', true);
  perform set_config('request.jwt.claim.sub', '', true);

  v_result := public.zoom_activate_subscription(
    v_a, 'ORD_TEST_SEC_001', 'zoom_mensal', now() + interval '30 days'
  );
  assert v_result->>'already_processed' = 'false', 'Primeira ativação não deveria ser already_processed';
  assert v_result->>'subscription_status' = 'active', 'Status deveria ficar active';

  -- ==========================================================================
  -- 8. Idempotência: repetição não altera expires_at
  -- ==========================================================================
  select expires_at into v_exp1 from public.zoom_processed_payments where payment_id = 'ORD_TEST_SEC_001';
  assert v_exp1 is not null, 'Pagamento não foi registrado em zoom_processed_payments';

  v_result := public.zoom_activate_subscription(
    v_a, 'ORD_TEST_SEC_001', 'zoom_mensal', now() + interval '90 days'
  );
  assert v_result->>'already_processed' = 'true', 'Repetição deveria retornar already_processed=true';

  select expires_at into v_exp2 from public.zoom_processed_payments where payment_id = 'ORD_TEST_SEC_001';
  assert v_exp1 = v_exp2, 'Repetição alterou expires_at do pagamento já processado (imutabilidade quebrada)';

  -- ==========================================================================
  -- 9. Coerência: mesmo payment_id para outro user_id deve falhar
  -- ==========================================================================
  v_blocked := false;
  begin
    v_result := public.zoom_activate_subscription(
      v_b, 'ORD_TEST_SEC_001', 'zoom_mensal', now() + interval '30 days'
    );
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: mesmo payment_id foi aceito para outro usuário';
  assert (select subscription_status from public.profiles where id = v_b) = 'trial', 'Perfil de B foi alterado indevidamente';

  -- ==========================================================================
  -- 10. Parâmetros nulos/vazios rejeitados
  -- ==========================================================================
  v_blocked := false;
  begin
    v_result := public.zoom_activate_subscription(null, 'pay_null', 'zoom_mensal', now() + interval '1 day');
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: RPC aceitou user_id nulo';

  v_blocked := false;
  begin
    v_result := public.zoom_activate_subscription(v_a, 'pay_blank', '   ', now() + interval '1 day');
  exception when others then v_blocked := true;
  end;
  assert v_blocked, 'FALHA: RPC aceitou product_id em branco';

  -- ==========================================================================
  -- 11. Leitura final pelo próprio usuário A reflete assinatura ativa
  -- ==========================================================================
  perform pg_temp.zoom_act_as(v_a);
  assert (select subscription_status from public.profiles where id = v_a) = 'active', 'Usuário A deveria ver seu status active';
  assert (select product_id from public.profiles where id = v_a) = 'zoom_mensal', 'Usuário A deveria ver product_id zoom_mensal';
  assert (select count(*) from public.zoom_processed_payments where payment_id = 'ORD_TEST_SEC_001') = 1, 'Usuário A deveria ver seu pagamento processado';

  raise notice 'TODOS OS TESTES DE SEGURANCA DE PROFILES PASSARAM';
end $$;

rollback;
