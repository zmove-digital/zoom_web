import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:zoom/core/constants.dart';
import 'package:zoom/data/models/category.dart';
import 'package:zoom/data/storage/local_database.dart';
import 'package:zoom/data/sync/data_store_port.dart';
import 'package:zoom/screens/categories/categories_screen.dart';
import 'package:zoom/state/finance_controller.dart';
import 'package:zoom/state/settings_controller.dart';
import 'package:zoom/widgets/category_avatar.dart';

void main() {
  test('opções de ícones e figurinhas são válidas', () {
    expect(kCategoryStickers.length, greaterThan(20));
    expect(kCategoryIconChoices.length, greaterThan(20));
    for (final int code in kCategoryIconChoices) {
      expect(kIconsByCodePoint.containsKey(code), isTrue, reason: '$code');
      expect(kCategoryIconLabels.containsKey(code), isTrue, reason: '$code');
    }
  });

  test('figurinha sobrevive ao json e ao copyWith', () {
    final Category c = Category(
      id: 'c1',
      name: 'Viagem',
      kind: CategoryKind.both,
      colorHex: '06D6A0',
      iconCodePoint: 0xe297,
      sticker: '✈️',
    );
    final Category restored = Category.fromJson(c.toJson());
    expect(restored.sticker, '✈️');
    expect(restored.kind, CategoryKind.both);
    expect(restored.supportsIncome, isTrue);
    expect(restored.supportsExpense, isTrue);
    expect(restored.copyWith(name: 'Passeios').sticker, '✈️');
  });

  testWidgets('cria categoria de ambas com figurinha e ícone', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1360, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final LocalDatabase db = LocalDatabase.inMemory();
    final SettingsController settings = SettingsController(DataStorePort.local(db));
    final FinanceController finance = FinanceController(DataStorePort.local(db));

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

    await tester.tap(find.text('Nova categoria'));
    await tester.pumpAndSettle();

    expect(find.text('Figurinha'), findsOneWidget);
    expect(find.text('Ícone'), findsOneWidget);
    expect(find.text('Despesa'), findsOneWidget);
    expect(find.text('Receita'), findsOneWidget);
    expect(find.text('Ambas'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Passeios');
    await tester.tap(find.text('Ambas'));
    await tester.tap(find.text('✈️'));
    await tester.ensureVisible(find.text('Salvar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    final Category created = finance.categories.singleWhere(
      (Category c) => c.name == 'Passeios',
    );
    expect(created.kind, CategoryKind.both);
    expect(created.sticker, '✈️');
    expect(find.text('Passeios'), findsWidgets);
    expect(find.text('✈️'), findsWidgets);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: CategoryAvatar(category: created))),
    );
    await tester.pumpAndSettle();
    expect(find.text('✈️'), findsOneWidget);
  });
}
