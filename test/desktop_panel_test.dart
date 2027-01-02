import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:zoom/core/utils/formatters.dart';
import 'package:zoom/data/sync/data_store_port.dart';
import 'package:zoom/state/finance_controller.dart';
import 'package:zoom/state/settings_controller.dart';
import 'package:zoom/web/desktop/desktop_panel.dart';

void main() {
  testWidgets('painel central sem lancamentos mostra apenas dados reais zerados', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final DataStorePort db = DataStorePort.memory();
    final SettingsController settings = SettingsController(db);
    final FinanceController finance = FinanceController(db);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<FinanceController>.value(value: finance),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: DesktopPanel(
              month: DateTime(2026, 12),
              onMonthChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Painel Central'), findsOneWidget);
    expect(find.text('Dados de exemplo'), findsNothing);
    expect(find.text('Saldo atual'), findsOneWidget);
    expect(find.text('Receitas'), findsWidgets);
    expect(find.text('Despesas'), findsWidgets);
    expect(find.text('Cartão de crédito'), findsNothing);
    expect(find.text('Despesas por categoria'), findsOneWidget);
    expect(find.text('Receitas por categoria'), findsOneWidget);
    expect(find.text('Nenhuma receita registrada neste mês'), findsOneWidget);
    expect(find.text('Nenhuma despesa neste mês'), findsOneWidget);

    // Nenhum valor ou categoria fictícia: tudo zerado/real.
    final String zero = Money.format(0, '', symbol: 'R\$');
    expect(find.text(zero), findsNWidgets(3));
    expect(find.text('Moradia'), findsNothing);
    expect(find.text('Supermercado'), findsNothing);
  });
}
