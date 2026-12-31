import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zoom/core/constants.dart';
import 'package:zoom/data/models/account.dart';
import 'package:zoom/data/models/agenda_entry.dart';
import 'package:zoom/data/models/budget.dart';
import 'package:zoom/data/models/category.dart';
import 'package:zoom/data/models/goal.dart';
import 'package:zoom/data/models/reminder.dart';
import 'package:zoom/data/models/transaction.dart';
import 'package:zoom/data/sync/data_store_port.dart';
import 'package:zoom/data/sync/session_bind_coordinator.dart';
import 'package:zoom/data/sync/user_data_store.dart';
import 'package:zoom/state/agenda_controller.dart';
import 'package:zoom/state/finance_controller.dart';
import 'package:zoom/state/reminder_controller.dart';

import 'helpers/fake_user_data_repository.dart';

Map<String, dynamic> tx(String id, {String? accountId, String? goalId, String? transferTo}) =>
    Transaction(
      id: id,
      type: TransactionType.expense,
      amount: 10,
      categoryId: 'cat-1',
      date: DateTime(2026, 12, 29),
      accountId: accountId ?? 'a1',
      goalId: goalId,
      transferToAccountId: transferTo,
    ).toJson();

Map<String, dynamic> acc(String id) => Account(
      id: id,
      name: 'Conta $id',
      type: AccountType.checking,
      initialBalance: 100,
    ).toJson();

Map<String, dynamic> cat(String id) => Category(
      id: id,
      name: 'Categoria $id',
      kind: CategoryKind.expense,
      colorHex: '7B61FF',
      iconCodePoint: 0,
    ).toJson();

Map<String, dynamic> budget(String id, String categoryId) => Budget(
      id: id,
      categoryId: categoryId,
      limit: 100,
      monthKey: '2026-12',
    ).toJson();

Map<String, dynamic> goal(String id) => Goal(
      id: id,
      name: 'Meta $id',
      targetAmount: 500,
    ).toJson();

void main() {
  test('excluir um registro envia delete ao repositório remoto', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[
      tx('t1'),
      tx('t2'),
    ]);
    final UserDataStore store = UserDataStore(remote: repo);
    final DataStorePort port = DataStorePort.synced(store);
    await store.bindUser('A');

    await port.setListDiff(
      DbKeys.transactions,
      <Map<String, dynamic>>[tx('t2')],
      previousIds: <String>{'t1', 't2'},
    );

    expect(repo.operations, contains('delete:A:transactions'));
    expect(repo.rows('A', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t2']);
    expect(store.items(DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t2']);
  });

  test('excluir o último registro de uma coleção sincroniza coleção vazia', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('t1')]);
    final UserDataStore store = UserDataStore(remote: repo);
    final DataStorePort port = DataStorePort.synced(store);
    await store.bindUser('A');

    await port.setListDiff(
      DbKeys.transactions,
      <Map<String, dynamic>>[],
      previousIds: <String>{'t1'},
    );

    expect(repo.operations, contains('delete:A:transactions'));
    expect(repo.rows('A', DbKeys.transactions), isEmpty);
    expect(store.items(DbKeys.transactions), isEmpty);
  });

  test('excluir categoria remove orçamentos associados no servidor', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.accounts, <Map<String, dynamic>>[acc('a1'), acc('a2')]);
    repo.seed('A', DbKeys.categories, <Map<String, dynamic>>[cat('cat-1'), cat('cat-2')]);
    repo.seed('A', DbKeys.budgets, <Map<String, dynamic>>[
      budget('b1', 'cat-1'),
      budget('b2', 'cat-2'),
    ]);
    final UserDataStore store = UserDataStore(remote: repo);
    await store.bindUser('A');
    final FinanceController finance = FinanceController(DataStorePort.synced(store));

    await finance.deleteCategory('cat-1');

    final List<String> remoteCategories = repo.rows('A', DbKeys.categories)
        .map((Map<String, dynamic> e) => e['id'] as String)
        .toList();
    expect(remoteCategories, isNot(contains('cat-1')));
    expect(remoteCategories, contains('cat-2'));
    expect(repo.rows('A', DbKeys.budgets).map((Map<String, dynamic> e) => e['id']), <String>['b2']);
  });

  test('excluir meta remove registros relacionados no servidor', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.accounts, <Map<String, dynamic>>[acc('a1'), acc('a2')]);
    repo.seed('A', DbKeys.categories, <Map<String, dynamic>>[cat('cat-1'), cat('cat-2')]);
    repo.seed('A', DbKeys.goals, <Map<String, dynamic>>[goal('g1'), goal('g2')]);
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[
      tx('t1', goalId: 'g1'),
      tx('t2'),
    ]);
    final UserDataStore store = UserDataStore(remote: repo);
    await store.bindUser('A');
    final FinanceController finance = FinanceController(DataStorePort.synced(store));

    await finance.deleteGoal('g1');

    expect(repo.rows('A', DbKeys.goals).map((Map<String, dynamic> e) => e['id']), <String>['g2']);
    expect(repo.rows('A', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t2']);
  });

  test('excluir conta remapeia transações e remove transferência órfã', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.accounts, <Map<String, dynamic>>[acc('a1'), acc('a2')]);
    repo.seed('A', DbKeys.categories, <Map<String, dynamic>>[cat('cat-1'), cat('cat-2')]);
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[
      tx('t1', accountId: 'a1'),
      tx('t2', accountId: 'a2'),
      tx('t3', accountId: 'a1', transferTo: 'a2'),
    ]);
    final UserDataStore store = UserDataStore(remote: repo);
    await store.bindUser('A');
    final FinanceController finance = FinanceController(DataStorePort.synced(store));

    await finance.deleteAccount('a1');

    final List<String> remoteAccounts = repo.rows('A', DbKeys.accounts)
        .map((Map<String, dynamic> e) => e['id'] as String)
        .toList();
    expect(remoteAccounts, isNot(contains('a1')));
    expect(remoteAccounts, contains('a2'));
    final List<Map<String, dynamic>> remoteTx = repo.rows('A', DbKeys.transactions);
    expect(remoteTx.map((Map<String, dynamic> e) => e['id']), <String>['t1', 't2']);
    expect(remoteTx.firstWhere((Map<String, dynamic> e) => e['id'] == 't1')['accountId'], 'a2');
  });

  test('replaceEverything remove registros antigos do servidor', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.accounts, <Map<String, dynamic>>[acc('a1'), acc('a2')]);
    repo.seed('A', DbKeys.categories, <Map<String, dynamic>>[cat('cat-1'), cat('old-cat')]);
    repo.seed('A', DbKeys.budgets, <Map<String, dynamic>>[budget('b-old', 'old-cat')]);
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('t-old')]);
    repo.seed('A', DbKeys.goals, <Map<String, dynamic>>[goal('g-old')]);
    final UserDataStore store = UserDataStore(remote: repo);
    await store.bindUser('A');
    final FinanceController finance = FinanceController(DataStorePort.synced(store));

    await finance.replaceEverything(
      transactions: <Transaction>[],
      categories: <Category>[
        Category(
          id: 'cat-1',
          name: 'Categoria cat-1',
          kind: CategoryKind.expense,
          colorHex: '7B61FF',
          iconCodePoint: 0,
        ),
      ],
      budgets: <Budget>[],
      goals: <Goal>[],
      accounts: <Account>[
        Account(id: 'a1', name: 'Conta a1', type: AccountType.checking, initialBalance: 100),
      ],
    );

    final List<String> remoteCategories = repo.rows('A', DbKeys.categories)
        .map((Map<String, dynamic> e) => e['id'] as String)
        .toList();
    expect(remoteCategories, contains('cat-1'));
    expect(remoteCategories, isNot(contains('old-cat')));
    final List<String> remoteAccounts = repo.rows('A', DbKeys.accounts)
        .map((Map<String, dynamic> e) => e['id'] as String)
        .toList();
    expect(remoteAccounts, contains('a1'));
    expect(remoteAccounts, isNot(contains('a2')));
    expect(repo.rows('A', DbKeys.budgets), isEmpty);
    expect(repo.rows('A', DbKeys.goals), isEmpty);
    expect(repo.rows('A', DbKeys.transactions), isEmpty);
  });

  test('trocar de A para B enquanto operação A anterior está pendente não altera B', () async {
    final Completer<void> gate = Completer<void>();
    String currentUser = 'A';
    final FakeUserDataRepository repo = FakeUserDataRepository(
      onOperation: (String op, String userId, String collection) async {
        if (op == 'upsert' && userId == 'A' && collection == DbKeys.transactions) {
          await gate.future;
        }
      },
    );
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    repo.seed('B', DbKeys.transactions, <Map<String, dynamic>>[tx('b-t1')]);
    final UserDataStore store = UserDataStore(
      remote: repo,
      currentUserId: () => currentUser,
    );
    final SessionBindCoordinator coordinator = SessionBindCoordinator(
      store,
      currentUserId: () => currentUser,
    );
    await coordinator.bind('A');

    final Future<void> pending = store.upsertAll(
      DbKeys.transactions,
      <Map<String, dynamic>>[tx('a-t1'), tx('a-t2')],
    );
    currentUser = 'B';
    await coordinator.bind('B');
    gate.complete();

    await expectLater(pending, throwsA(isA<StateError>()));
    expect(store.userId, 'B');
    expect(store.items(DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['b-t1']);
    expect(repo.rows('B', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['b-t1']);
  });

  test('alternar rapidamente entre A e B ignora resposta antiga de A', () async {
    final Completer<void> gateA = Completer<void>();
    final FakeUserDataRepository repo = FakeUserDataRepository(
      onOperation: (String op, String userId, String collection) async {
        if (op == 'fetchAll' && userId == 'A') {
          await gateA.future;
        }
      },
    );
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    repo.seed('B', DbKeys.transactions, <Map<String, dynamic>>[tx('b-t1')]);
    final UserDataStore store = UserDataStore(remote: repo);
    final SessionBindCoordinator coordinator = SessionBindCoordinator(store);

    final Future<void> bindA = coordinator.bind('A');
    await coordinator.bind('B');
    gateA.complete();
    await bindA;

    expect(store.userId, 'B');
    expect(store.items(DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['b-t1']);
    expect(store.lastError, isNull);
    expect(store.hasLoadedSnapshot, isTrue);
  });

  test('logout durante carregamento limpa estado e não exibe dados de A', () async {
    final Completer<void> gate = Completer<void>();
    final FakeUserDataRepository repo = FakeUserDataRepository(
      onOperation: (String op, String userId, String collection) async {
        if (op == 'fetchAll' && userId == 'A') await gate.future;
      },
    );
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    final UserDataStore store = UserDataStore(remote: repo);
    final SessionBindCoordinator coordinator = SessionBindCoordinator(store);

    final Future<void> bindA = coordinator.bind('A');
    await coordinator.bind(null);
    gate.complete();
    await bindA;

    expect(store.userId, isNull);
    expect(store.loading, isFalse);
    expect(store.items(DbKeys.transactions), isEmpty);
    expect(store.hasLoadedSnapshot, isFalse);
  });

  test('falha de conexão no carregamento não marca snapshot como concluído e permite retry', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository(failFetchFor: 'A');
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    final UserDataStore store = UserDataStore(remote: repo);

    await store.bindUser('A');

    expect(store.loading, isFalse);
    expect(store.lastError, isNotNull);
    expect(store.hasLoadedSnapshot, isFalse);
    expect(store.items(DbKeys.transactions), isEmpty);

    repo.failFetchFor = null;
    await store.bindUser('A');

    expect(store.lastError, isNull);
    expect(store.hasLoadedSnapshot, isTrue);
    expect(store.items(DbKeys.transactions), hasLength(1));
  });

  test('falha no meio de fetchAll impede aplicação de coleções parciais', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    final UserDataStore store = UserDataStore(remote: repo);

    // Primeira falha: simula erro de rede/cole??o antes de concluir o snapshot.
    repo.failFetchFor = 'A';
    await store.bindUser('A');
    expect(store.items(DbKeys.transactions), isEmpty);
    expect(store.hasLoadedSnapshot, isFalse);
    expect(store.lastError, isNotNull);

    // Recupera??o: snapshot completo ? aplicado de uma vez.
    repo.failFetchFor = null;
    await store.bindUser('A');
    expect(store.hasLoadedSnapshot, isTrue);
    expect(store.items(DbKeys.transactions), hasLength(1));
  });

  test('nenhuma operação de sessão antiga altera o estado da sessão atual', () async {
    String currentUser = 'A';
    final Completer<void> gate = Completer<void>();
    final FakeUserDataRepository repo = FakeUserDataRepository(
      onOperation: (String op, String userId, String collection) async {
        if (op == 'delete' && userId == 'A') await gate.future;
      },
    );
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    repo.seed('B', DbKeys.transactions, <Map<String, dynamic>>[tx('b-t1')]);
    final UserDataStore store = UserDataStore(
      remote: repo,
      currentUserId: () => currentUser,
    );
    final SessionBindCoordinator coordinator = SessionBindCoordinator(
      store,
      currentUserId: () => currentUser,
    );
    await coordinator.bind('A');

    final Future<void> pendingDelete = store.deleteIds(DbKeys.transactions, <String>['a-t1']);
    currentUser = 'B';
    await coordinator.bind('B');
    gate.complete();

    await expectLater(pendingDelete, throwsA(isA<StateError>()));
    expect(store.items(DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['b-t1']);
    expect(repo.rows('B', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['b-t1']);
  });

  test('restaurar backup remove órfãos remotos sem afetar outra conta', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.accounts, <Map<String, dynamic>>[acc('a-old'), acc('a1')]);
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('t-old'), tx('t1')]);
    repo.seed('A', DbKeys.agenda, <Map<String, dynamic>>[
      AgendaEntry(id: 'ag-old', date: DateTime(2026, 12, 29)).toJson(),
    ]);
    repo.seed('B', DbKeys.transactions, <Map<String, dynamic>>[tx('b-t1')]);
    final UserDataStore store = UserDataStore(remote: repo);
    final DataStorePort port = DataStorePort.synced(store);
    await store.bindUser('A');

    await port.restoreSnapshot(<String, dynamic>{
      DbKeys.accounts: <Map<String, dynamic>>[acc('a1')],
      DbKeys.transactions: <Map<String, dynamic>>[tx('t1')],
      DbKeys.agenda: <Map<String, dynamic>>[],
      DbKeys.settings: <String, dynamic>{'currency': 'BRL'},
    });

    expect(repo.rows('A', DbKeys.accounts).map((Map<String, dynamic> e) => e['id']), <String>['a1']);
    expect(repo.rows('A', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t1']);
    expect(repo.rows('A', DbKeys.agenda), isEmpty);
    expect(repo.rows('B', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['b-t1']);
    expect(repo.settingsOf('A'), isNotNull);
    expect(repo.settingsOf('B'), isNull);
  });

  test('excluir agenda e lembrete propaga delete ao servidor', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.agenda, <Map<String, dynamic>>[
      AgendaEntry(id: 'ag-1', date: DateTime(2026, 12, 29)).toJson(),
      AgendaEntry(id: 'ag-2', date: DateTime(2026, 12, 29)).toJson(),
    ]);
    repo.seed('A', DbKeys.reminders, <Map<String, dynamic>>[
      Reminder(id: 'r-1', title: 'Lembrete', dateTime: DateTime(2026, 12, 29)).toJson(),
    ]);
    final UserDataStore store = UserDataStore(remote: repo);
    final DataStorePort port = DataStorePort.synced(store);
    await store.bindUser('A');
    final AgendaController agenda = AgendaController(port);
    final ReminderController reminders = ReminderController(port);

    await agenda.delete('ag-1');
    await reminders.delete('r-1');

    expect(repo.operations, contains('delete:A:agenda'));
    expect(repo.operations, contains('delete:A:reminders'));
    expect(repo.rows('A', DbKeys.agenda).map((Map<String, dynamic> e) => e['id']), <String>['ag-2']);
    expect(repo.rows('A', DbKeys.reminders), isEmpty);
  });

  test('renovação de token mantém usuário e não recarrega dados cegamente', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('a-t1')]);
    const String currentUser = 'A';
    final UserDataStore store = UserDataStore(
      remote: repo,
      currentUserId: () => currentUser,
    );
    final SessionBindCoordinator coordinator = SessionBindCoordinator(
      store,
      currentUserId: () => currentUser,
    );
    await coordinator.bind('A');
    final int fetches = repo.operations
        .where((String op) => op == 'fetchAll:A:all')
        .length;

    await coordinator.onTokenRefreshed();

    expect(store.userId, 'A');
    expect(store.hasLoadedSnapshot, isTrue);
    expect(repo.operations.where((String op) => op == 'fetchAll:A:all').length, fetches);
  });

  test('falha ao gravar não reporta sucesso e não altera dados remotos', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('t1')]);
    final UserDataStore store = UserDataStore(remote: repo);
    await store.bindUser('A');

    repo.failUpsertFor = 'A';
    await expectLater(
      store.upsertAll(
        DbKeys.transactions,
        <Map<String, dynamic>>[tx('t1'), tx('t2')],
      ),
      throwsA(isA<StateError>()),
    );

    expect(store.lastError, contains('não foi salva'));
    expect(store.items(DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t1']);
    expect(repo.rows('A', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t1']);

    repo.failUpsertFor = null;
    await store.upsertAll(
      DbKeys.transactions,
      <Map<String, dynamic>>[tx('t1'), tx('t2')],
    );
    expect(store.lastError, isNull);
    expect(repo.rows('A', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t1', 't2']);
  });

  test('conflito de versão recarrega servidor e não sobrescreve alteração remota', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[tx('t1')]);
    final UserDataStore store = UserDataStore(remote: repo);
    await store.bindUser('A');

    repo.bumpRemote('A', DbKeys.transactions, 't1');
    await expectLater(
      store.upsertAll(DbKeys.transactions, <Map<String, dynamic>>[tx('t1'), tx('t2')]),
      throwsA(isA<StateError>()),
    );

    expect(store.lastError, contains('outro dispositivo'));
    expect(store.items(DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t1']);
    expect(repo.rows('A', DbKeys.transactions).map((Map<String, dynamic> e) => e['id']), <String>['t1']);
  });
}
