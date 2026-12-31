-- =============================================================================
-- ZOOM — Teste de isolamento RLS diretamente no PostgreSQL (3 usuários)
-- =============================================================================
-- Executar no SQL Editor do Supabase DEPOIS das migrations 001 a 007.
-- Tudo roda dentro de uma transação e termina com ROLLBACK: nenhum registro
-- de teste permanece no banco.
--
-- Valida:
--   1. A, B e C criam seus próprios registros.
--   2. Cada um consulta exclusivamente seus registros.
--   3. Nenhum consegue consultar dados de outro.
--   4. Nenhum consegue alterar dados de outro.
--   5. Nenhum consegue excluir dados de outro.
--   6. Nenhum consegue alterar user_id (trigger + RLS).
--   7. anon não tem acesso às tabelas.
--   8. zoom_export_account_data() retorna somente os dados do chamador.
--   9. zoom_fetch_account_snapshot() retorna snapshot atômico só do dono.
--  10. zoom_sync_state aceita UPDATE (coluna updated_at compatível com trigger).
-- =============================================================================

begin;

-- Usuários de teste (serão removidos pelo ROLLBACK).
insert into auth.users (id, aud, role, email)
values
  ('11111111-1111-4111-8111-111111111111', 'authenticated', 'authenticated', 'zoom_rls_a@example.test'),
  ('22222222-2222-4222-8222-222222222222', 'authenticated', 'authenticated', 'zoom_rls_b@example.test'),
  ('33333333-3333-4333-8333-333333333333', 'authenticated', 'authenticated', 'zoom_rls_c@example.test')
on conflict (id) do nothing;

-- Limpa res?duos de execu??es anteriores que porventura tenham ficado commitadas (revertido no ROLLBACK)
do $$
declare
  u uuid;
begin
  foreach u in array array[
    '11111111-1111-4111-8111-111111111111'::uuid,
    '22222222-2222-4222-8222-222222222222'::uuid,
    '33333333-3333-4333-8333-333333333333'::uuid
  ] loop
    delete from public.zoom_goal_contributions where user_id = u;
    delete from public.zoom_transactions where user_id = u;
    delete from public.zoom_budgets where user_id = u;
    delete from public.zoom_reminders where user_id = u;
    delete from public.zoom_agenda_entries where user_id = u;
    delete from public.zoom_goals where user_id = u;
    delete from public.zoom_categories where user_id = u;
    delete from public.zoom_accounts where user_id = u;
    delete from public.zoom_sync_state where user_id = u;
    delete from public.zoom_backup_snapshots where user_id = u;
    delete from public.zoom_settings where user_id = u;
  end loop;
end $$;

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

-- Cria dados para cada usuário, com o mesmo ID local propositalmente
-- (comprova que PK composta (user_id, id) isola IDs idênticos).
do $$
declare
  v_users uuid[] := array[
    '11111111-1111-4111-8111-111111111111'::uuid,
    '22222222-2222-4222-8222-222222222222'::uuid,
    '33333333-3333-4333-8333-333333333333'::uuid
  ];
  v_uid uuid;
  v_other uuid;
  v_i int;
  v_count int;
begin
  for v_i in 1..3 loop
    v_uid := v_users[v_i];
    perform pg_temp.zoom_act_as(v_uid);

    insert into public.zoom_accounts (id, name, type, initial_balance)
    values ('shared-id', 'Conta ' || v_i, 'checking', 100 * v_i);

    insert into public.zoom_categories (id, name, kind)
    values ('cat-1', 'Categoria ' || v_i, 'expense');

    insert into public.zoom_goals (id, name, target_amount)
    values ('goal-1', 'Meta ' || v_i, 1000 * v_i);

    insert into public.zoom_goal_contributions (id, goal_id, account_id, amount)
    values ('contrib-1', 'goal-1', 'shared-id', 10 * v_i);

    insert into public.zoom_transactions (id, type, amount, category_id, date, account_id, goal_id)
    values ('tx-1', 'expense', 10 * v_i, 'cat-1', now(), 'shared-id', 'goal-1');

    insert into public.zoom_budgets (id, category_id, limit_amount, month_key)
    values ('budget-1', 'cat-1', 500 * v_i, '2026-12');

    insert into public.zoom_agenda_entries (id, date, title)
    values ('entry-1', now(), 'Diário ' || v_i);

    insert into public.zoom_reminders (id, title, date_time)
    values ('rem-1', 'Lembrete ' || v_i, now());

    insert into public.zoom_settings (user_id, user_name, onboarding_done)
    values (v_uid, 'Usuário ' || v_i, true)
    on conflict (user_id) do update set user_name = excluded.user_name;

    -- Tentativa de inserir com user_id de outro dono: trigger corrige para auth.uid()
    -- O INSERT "sucede" mas o registro é criado com o proprietário correto (usuário autenticado)
    v_other := v_users[(v_i % 3) + 1];
    insert into public.zoom_transactions (user_id, id, type, amount, category_id, date)
    values (v_other, 'hijack-insert', 'expense', 1, 'cat-1', now());

    -- Verificar que o registro NÃO existe com o user_id de terceiro
    perform pg_temp.zoom_act_as(v_other);
    select count(*) into v_count
    from public.zoom_transactions
    where user_id = v_other and id = 'hijack-insert';
    assert v_count = 0, 'Registro NÃO deveria existir com user_id de terceiro';

    -- Verificar que o registro EXISTE com o user_id correto (do usuário autenticado)
    perform pg_temp.zoom_act_as(v_uid);
    select count(*) into v_count
    from public.zoom_transactions
    where user_id = v_uid and id = 'hijack-insert';
    assert v_count = 1, 'Registro DEVERIA existir com user_id correto (auth.uid())';

    -- Limpar o registro auxiliar para deixar exatamente 1 lançamento ('tx-1') por usuário
    delete from public.zoom_transactions where user_id = v_uid and id = 'hijack-insert';
  end loop;
end $$;

-- Verificações de isolamento
do $$
declare
  v_a constant uuid := '11111111-1111-4111-8111-111111111111';
  v_b constant uuid := '22222222-2222-4222-8222-222222222222';
  v_c constant uuid := '33333333-3333-4333-8333-333333333333';
  v_count int;
  v_export jsonb;
begin
  perform pg_temp.zoom_act_as(v_a);

  -- 2 e 3: cada usuário vê exatamente 1 registro por coleção (o seu)
  select count(*) into v_count from public.zoom_transactions;
  assert v_count = 1, 'A deveria ver apenas 1 lançamento';
  assert (select amount from public.zoom_transactions) = 10, 'A viu lançamento de outro usuário';
  assert (select count(*) from public.zoom_accounts) = 1, 'A deveria ver apenas 1 conta';
  assert (select count(*) from public.zoom_categories) = 1, 'A deveria ver apenas 1 categoria';
  assert (select count(*) from public.zoom_goals) = 1, 'A deveria ver apenas 1 meta';
  assert (select count(*) from public.zoom_goal_contributions) = 1, 'A deveria ver apenas 1 contribuição';
  assert (select count(*) from public.zoom_budgets) = 1, 'A deveria ver apenas 1 orçamento';
  assert (select count(*) from public.zoom_agenda_entries) = 1, 'A deveria ver apenas 1 entrada de diário';
  assert (select count(*) from public.zoom_reminders) = 1, 'A deveria ver apenas 1 lembrete';
  assert (select count(*) from public.zoom_settings) = 1, 'A deveria ver apenas 1 registro de configurações';

  -- 4: A não consegue alterar registro de B (mesmo sabendo o ID)
  update public.zoom_transactions set amount = 999
  where user_id = v_b and id = 'tx-1';
  assert found = false, 'A conseguiu alterar lançamento de B';
  get diagnostics v_count = row_count;
  assert v_count = 0, 'A alterou 0 linhas esperadas';

  -- 5: A não consegue excluir registro de C
  delete from public.zoom_transactions where user_id = v_c and id = 'tx-1';
  get diagnostics v_count = row_count;
  assert v_count = 0, 'A conseguiu excluir lançamento de C';

  -- 6: A não consegue mudar o dono do próprio registro
  begin
    update public.zoom_transactions set user_id = v_b where id = 'tx-1';
    raise exception 'FALHA: mudança de user_id foi aceita';
  exception
    when raise_exception then
      if sqlerrm like 'FALHA:%' then raise; end if;
  end;

  -- 8: exportação individual retorna somente dados de A
  v_export := public.zoom_export_account_data();
  assert v_export->>'ownerId' = v_a::text, 'exportação retornou owner incorreto';
  assert jsonb_array_length(v_export->'transactions') = 1, 'exportação trouxe lançamentos de outros';
  assert (v_export->'transactions'->0->>'amount')::numeric = 10, 'exportação trouxe valor de outro usuário';

  -- 9: snapshot atômico retorna somente os dados de A e rejeita outro dono
  v_export := public.zoom_fetch_account_snapshot(v_a);
  assert v_export is not null and v_export->>'ownerId' = v_a::text, 'snapshot retornou owner incorreto';
  assert jsonb_array_length(v_export->'transactions') = 1, 'snapshot trouxe lançamentos de outros';
  assert (v_export->'transactions'->0->>'amount')::numeric = 10, 'snapshot trouxe valor de outro usuário';
  assert public.zoom_fetch_account_snapshot(v_b) is null, 'snapshot aceitou p_user_id de outro usuário';

  -- 10: zoom_sync_state aceita UPDATE (migration 003 adiciona updated_at)
  insert into public.zoom_sync_state (user_id, collection, last_synced_at)
  values (v_a, 'transactions', now());
  update public.zoom_sync_state set last_synced_at = now() where user_id = v_a;
  get diagnostics v_count = row_count;
  assert v_count = 1, 'zoom_sync_state não aceitou UPDATE após migration 003';

  -- Troca de conta na mesma sessão: B vê somente seus dados
  perform pg_temp.zoom_act_as(v_b);
  assert (select amount from public.zoom_transactions) = 20, 'B não vê seus próprios dados após troca de conta';
  assert (select count(*) from public.zoom_transactions) = 1, 'B vê dados de A ou C';

  perform pg_temp.zoom_act_as(v_c);
  assert (select amount from public.zoom_transactions) = 30, 'C não vê seus próprios dados';
  assert (select count(*) from public.zoom_transactions) = 1, 'C vê dados de A ou B';

  -- 7: anon não possui privilégio em nenhuma tabela de dados
  execute 'set local role anon';
  begin
    perform 1 from public.zoom_transactions limit 1;
    raise exception 'FALHA: anon conseguiu consultar zoom_transactions';
  exception
    when insufficient_privilege then null;
    when raise_exception then
      if sqlerrm like 'FALHA:%' then raise; end if;
  end;
end $$;

rollback;
