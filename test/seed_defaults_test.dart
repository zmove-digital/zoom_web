import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:zoom/core/constants.dart';
import 'package:zoom/data/models/account.dart';
import 'package:zoom/data/models/app_settings.dart';
import 'package:zoom/data/models/category.dart';
import 'package:zoom/data/models/transaction.dart';
import 'package:zoom/data/repositories/seed_data.dart';
import 'package:zoom/data/sync/data_store_port.dart';
import 'package:zoom/data/sync/user_data_store.dart';
import 'package:zoom/screens/categories/categories_screen.dart';
import 'package:zoom/screens/onboarding/onboarding_screen.dart';
import 'package:zoom/services/backup_service.dart';
import 'package:zoom/services/entitlement_service.dart';
import 'package:zoom/services/notification_service.dart';
import 'package:zoom/state/agenda_controller.dart';
import 'package:zoom/state/finance_controller.dart';
import 'package:zoom/state/reminder_controller.dart';
import 'package:zoom/state/settings_controller.dart';

import 'helpers/fake_user_data_repository.dart';

class _FakeNotificationService extends NotificationService {
  @override
  Future<bool> requestPermissions() async => true;
}

void main() {
  test('categorias e contas padrão usam os nomes padronizados', () {
    final categories = SeedData.defaultCategories();
    final accounts = SeedData.defaultAccounts();

    expect(
      categories.map((c) => c.name),
      containsAll(<String>[
        'Salário',
        'Empréstimos',
        'Comissões',
        'Supermercado',
        'Lazer',
        'Luz',
        'Água',
        'Telefone',
        'Internet',
        'Pets',
        'Combustível',
        'Oficina Mecânica',
        'Saúde',
        'Aluguel',
        'Bobagens',
        'Restaurante',
        'Shopee',
      ]),
    );
    expect(
      categories.where((c) => c.name == 'Empréstimos').map((c) => c.kind),
      containsAll(<CategoryKind>[CategoryKind.income, CategoryKind.expense]),
    );
    expect(
      categories.where((c) => c.name == 'Outros' || c.name == 'Freela'),
      isEmpty,
    );
    expect(categories.every((c) => c.isDefault), isTrue);
    expect(
      accounts.map((a) => a.name),
      containsAll(<String>['Carteira', 'NuBank', 'Mercado Pago']),
    );
  });

  test('não renomeia nem recria categorias/contas padrão ao carregar ou dar reload',
      () async {
    final DataStorePort db = DataStorePort.memory();
    await db.setList(
      DbKeys.categories,
      <Map<String, dynamic>>[
        Category(
          id: 'c-salario',
          name: 'Salario',
          kind: CategoryKind.income,
          colorHex: '111111',
          iconCodePoint: 0xe263,
          isDefault: true,
        ).toJson(),
        Category(
          id: 'c-freela',
          name: 'Freela',
          kind: CategoryKind.income,
          colorHex: '222222',
          iconCodePoint: 0xe53d,
          isDefault: true,
        ).toJson(),
        Category(
          id: 'c-contas',
          name: 'Contas',
          kind: CategoryKind.expense,
          colorHex: '333333',
          iconCodePoint: 0xe8a1,
          isDefault: true,
        ).toJson(),
        Category(
          id: 'c-outros',
          name: 'Outros',
          kind: CategoryKind.both,
          colorHex: '444444',
          iconCodePoint: 0xe5d3,
          isDefault: true,
        ).toJson(),
        Category(
          id: 'c-custom',
          name: 'Viagem',
          kind: CategoryKind.expense,
          colorHex: '06D6A0',
          iconCodePoint: 0xe59c,
        ).toJson(),
      ],
    );
    await db.setList(
      DbKeys.accounts,
      <Map<String, dynamic>>[
        Account(
          id: 'a-carteira',
          name: 'Carteira',
          type: AccountType.cash,
        ).toJson(),
      ],
    );

    final FinanceController finance = FinanceController(db);

    expect(
      finance.categories.map((c) => c.name).toList(),
      <String>['Salario', 'Freela', 'Contas', 'Outros', 'Viagem'],
    );
    expect(
      finance.categories.map((c) => c.kind).toList(),
      <CategoryKind>[
        CategoryKind.income,
        CategoryKind.income,
        CategoryKind.expense,
        CategoryKind.both,
        CategoryKind.expense,
      ],
    );
    expect(
      finance.accounts.map((a) => a.name).toList(),
      <String>['Carteira'],
    );

    finance.reload();
    expect(finance.categories, hasLength(5));
    expect(finance.accounts, hasLength(1));
    // Nada foi gravado/persistido por trás dos panos.
    expect(db.listOf(DbKeys.categories), hasLength(5));
    expect(db.listOf(DbKeys.accounts), hasLength(1));
  });

  test('categoria apagada ou renomeada não volta depois de reload (nem quando esvazia)',
      () async {
    final DataStorePort db = DataStorePort.memory(<String, dynamic>{
      DbKeys.categories: <Map<String, dynamic>>[
        Category(
          id: 'c1',
          name: 'Salário',
          kind: CategoryKind.income,
          colorHex: '06D6A0',
          iconCodePoint: 0xe263,
          isDefault: true,
        ).toJson(),
        Category(
          id: 'c2',
          name: 'Shopee',
          kind: CategoryKind.expense,
          colorHex: 'F78FB3',
          iconCodePoint: 0xe59a,
          isDefault: true,
        ).toJson(),
      ],
      DbKeys.accounts: <Map<String, dynamic>>[
        Account(
          id: 'a1',
          name: 'NuBank',
          type: AccountType.checking,
        ).toJson(),
      ],
    });

    final FinanceController finance = FinanceController(db);

    await finance.deleteCategory('c2');
    finance.reload();
    expect(finance.categories.map((c) => c.name), <String>['Salário']);

    await finance.updateCategory(
      finance.categories.single.copyWith(name: 'Meu salário líquido'),
    );
    finance.reload();
    expect(
      finance.categories.map((c) => c.name),
      <String>['Meu salário líquido'],
    );

    await finance.deleteCategory('c1');
    finance.reload();
    expect(finance.categories, isEmpty);
    expect(db.listOf(DbKeys.categories), isEmpty);
  });

  test(
      'restaurar backup na nuvem substitui tudo sem recriar categorias/contas nem lançamentos',
      () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed(
      'A',
      DbKeys.categories,
      SeedData.defaultCategories().map((c) => c.toJson()).toList(),
    );
    repo.seed(
      'A',
      DbKeys.accounts,
      SeedData.defaultAccounts().map((a) => a.toJson()).toList(),
    );
    repo.seed('A', DbKeys.transactions, <Map<String, dynamic>>[
      Transaction(
        id: 'tx-antiga',
        type: TransactionType.expense,
        amount: 50,
        categoryId: 'qualquer',
        date: DateTime(2026, 12, 20),
        accountId: 'qualquer',
      ).toJson(),
    ]);

    final UserDataStore cloud = UserDataStore(remote: repo);
    await cloud.bindUser('A');
    final DataStorePort port = DataStorePort.synced(cloud);
    final SettingsController settings = SettingsController(port);
    final FinanceController finance = FinanceController(port);
    final BackupService backup = BackupService(port);

    final String raw = jsonEncode(<String, dynamic>{
      'app': 'ZOOM',
      'schemaVersion': 1,
      'data': <String, dynamic>{
        DbKeys.categories: <Map<String, dynamic>>[
          Category(
            id: 'cat-minha',
            name: 'Minha categoria',
            kind: CategoryKind.expense,
            colorHex: '123456',
            iconCodePoint: 0xe59c,
          ).toJson(),
        ],
        DbKeys.accounts: <Map<String, dynamic>>[
          Account(
            id: 'acc-minha',
            name: 'Banco Inter',
            type: AccountType.checking,
          ).toJson(),
        ],
        DbKeys.transactions: <Map<String, dynamic>>[
          Transaction(
            id: 'tx-minha',
            type: TransactionType.expense,
            amount: 42.5,
            categoryId: 'cat-minha',
            date: DateTime(2026, 12, 21),
            accountId: 'acc-minha',
          ).toJson(),
        ],
        DbKeys.budgets: <Map<String, dynamic>>[],
        DbKeys.goals: <Map<String, dynamic>>[],
        DbKeys.agenda: <Map<String, dynamic>>[],
        DbKeys.reminders: <Map<String, dynamic>>[],
        DbKeys.settings: AppSettings(onboardingDone: true).toJson(),
      },
    });

    final RestoreOutcome outcome = await backup.restoreFromRaw(raw);
    expect(outcome, RestoreOutcome.ok);

    // Mesma sequência executada pela tela de configurações após restaurar.
    settings.reload();
    finance.reload();

    expect(finance.categories.map((c) => c.name), <String>['Minha categoria']);
    expect(finance.accounts.map((a) => a.name), <String>['Banco Inter']);
    expect(finance.transactions.map((t) => t.id), <String>['tx-minha']);

    // No servidor (nuvem) também não sobrou nenhuma categoria/conta recriada.
    expect(
      repo
          .rows('A', DbKeys.categories)
          .map((Map<String, dynamic> e) => e['name']),
      <String>['Minha categoria'],
    );
    expect(
      repo.rows('A', DbKeys.accounts).map((Map<String, dynamic> e) => e['name']),
      <String>['Banco Inter'],
    );

    // Simula novo login do mesmo usuário numa sessão limpa.
    final UserDataStore cloud2 = UserDataStore(remote: repo);
    await cloud2.bindUser('A');
    final FinanceController finance2 =
        FinanceController(DataStorePort.synced(cloud2));
    expect(finance2.categories.map((c) => c.name), <String>['Minha categoria']);
    expect(finance2.accounts.map((a) => a.name), <String>['Banco Inter']);
    expect(finance2.transactions.map((t) => t.id), <String>['tx-minha']);
  });

  test('restaurar backup com categorias vazias não recria padrões', () async {
    final FakeUserDataRepository repo = FakeUserDataRepository();
    repo.seed(
      'A',
      DbKeys.categories,
      SeedData.defaultCategories().map((c) => c.toJson()).toList(),
    );
    final UserDataStore cloud = UserDataStore(remote: repo);
    await cloud.bindUser('A');
    final DataStorePort port = DataStorePort.synced(cloud);
    final FinanceController finance = FinanceController(port);
    final BackupService backup = BackupService(port);

    final String raw = jsonEncode(<String, dynamic>{
      'data': <String, dynamic>{
        DbKeys.categories: <Map<String, dynamic>>[],
        DbKeys.transactions: <Map<String, dynamic>>[],
      },
    });
    expect(await backup.restoreFromRaw(raw), RestoreOutcome.ok);
    finance.reload();

    expect(finance.categories, isEmpty);
    expect(finance.transactions, isEmpty);
    expect(repo.rows('A', DbKeys.categories), isEmpty);
  });

  test('primeira utilização cria só categorias/contas e restauração explícita só adiciona o que falta',
      () async {
    final DataStorePort db = DataStorePort.memory();
    final FinanceController finance = FinanceController(db);
    expect(finance.categories, isEmpty);
    expect(finance.accounts, isEmpty);

    await finance.seedInitialDefaults();
    expect(finance.categories, hasLength(SeedData.defaultCategories().length));
    expect(finance.accounts, hasLength(SeedData.defaultAccounts().length));
    expect(finance.transactions, isEmpty);
    expect(finance.budgets, isEmpty);
    expect(finance.goals, isEmpty);

    // Apagar e renomear continuam valendo; seedInitialDefaults não repõe o que falta.
    final Category shopee =
        finance.categories.firstWhere((c) => c.name == 'Shopee');
    await finance.deleteCategory(shopee.id);
    await finance.seedInitialDefaults();
    expect(finance.categories.where((c) => c.name == 'Shopee'), isEmpty);

    final Category salario =
        finance.categories.firstWhere((c) => c.name == 'Salário');
    await finance.updateCategory(salario.copyWith(name: 'Salário do trabalho'));
    await finance.deleteAccount(
      finance.accounts.firstWhere((a) => a.name == 'NuBank').id,
    );

    // Botão explícito: adiciona o que falta sem tocar/duplicar o que já existe.
    final int addedCats = await finance.restoreDefaultCategories();
    expect(addedCats, greaterThan(0));
    expect(
      finance.categories.where((c) => c.name == 'Salário do trabalho'),
      hasLength(1),
    );
    expect(
      finance.categories.where((c) => c.name == 'Salário'),
      hasLength(1),
    );
    expect(finance.categories.where((c) => c.name == 'Shopee'), hasLength(1));
    expect(await finance.restoreDefaultCategories(), 0);

    final int addedAccs = await finance.restoreDefaultAccounts();
    expect(addedAccs, 1);
    expect(
      finance.accounts.where((a) => a.name == 'NuBank'),
      hasLength(1),
    );
    expect(await finance.restoreDefaultAccounts(), 0);
  });

  testWidgets('tela de categorias tem botão explícito e respeita exclusões',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final DataStorePort db = DataStorePort.memory(<String, dynamic>{
      DbKeys.categories: <Map<String, dynamic>>[
        Category(
          id: 'custom-1',
          name: 'Só minha',
          kind: CategoryKind.expense,
          colorHex: '06D6A0',
          iconCodePoint: 0xe59c,
        ).toJson(),
      ],
    });
    final SettingsController settings = SettingsController(db);
    final FinanceController finance = FinanceController(db);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<FinanceController>.value(value: finance),
        ],
        child: const MaterialApp(home: CategoriesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final Finder restoreButton = find.text('Restaurar categorias padrão');
    expect(restoreButton, findsOneWidget);
    await tester.ensureVisible(restoreButton);
    await tester.pumpAndSettle();
    await tester.tap(restoreButton);
    await tester.pumpAndSettle();

    expect(finance.categories.length, SeedData.defaultCategories().length + 1);
    expect(finance.categories.where((c) => c.id == 'custom-1'), hasLength(1));

    final Category shopee =
        finance.categories.firstWhere((c) => c.name == 'Shopee');
    await finance.deleteCategory(shopee.id);
    await tester.pumpAndSettle();
    expect(find.text('Shopee'), findsNothing);
  });

  testWidgets('onboarding da primeira utilização não cria lançamentos nem dados de exemplo',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1360, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final DataStorePort db = DataStorePort.memory();
    final SettingsController settings = SettingsController(db);
    final FinanceController finance = FinanceController(db);
    final AgendaController agenda = AgendaController(db);
    final ReminderController reminders = ReminderController(db);
    final NotificationService notifications = _FakeNotificationService();
    final EntitlementService entitlement =
        EntitlementService.cloud(db, settings);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<FinanceController>.value(value: finance),
          ChangeNotifierProvider<AgendaController>.value(value: agenda),
          ChangeNotifierProvider<ReminderController>.value(value: reminders),
          Provider<NotificationService>.value(value: notifications),
          ChangeNotifierProvider<EntitlementService>.value(value: entitlement),
        ],
        child: const MaterialApp(home: OnboardingScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Começar'));
    await tester.pumpAndSettle();

    expect(settings.settings.onboardingDone, isTrue);
    expect(finance.categories, hasLength(SeedData.defaultCategories().length));
    expect(finance.accounts, hasLength(SeedData.defaultAccounts().length));
    expect(finance.transactions, isEmpty);
    expect(finance.goals, isEmpty);
    expect(finance.budgets, isEmpty);
    expect(agenda.entries, isEmpty);
    expect(reminders.reminders, isEmpty);
  });
}
