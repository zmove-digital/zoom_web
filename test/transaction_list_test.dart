import 'package:flutter_test/flutter_test.dart';
import 'package:zoom/core/constants.dart';
import 'package:zoom/data/models/transaction.dart';
import 'package:zoom/data/sync/data_store_port.dart';
import 'package:zoom/state/finance_controller.dart';

void main() {
  test('filtered exclui transfer?ncias ao filtrar por tipo', () async {
    final DataStorePort db = DataStorePort.memory(<String, dynamic>{
      DbKeys.categories: const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'cat-food',
          'name': 'Alimenta??o',
          'kind': 'expense',
          'colorHex': 'FF7043',
          'iconCodePoint': 58261,
        },
        <String, dynamic>{
          'id': 'cat-salary',
          'name': 'Sal?rio',
          'kind': 'income',
          'colorHex': '66BB6A',
          'iconCodePoint': 57410,
        },
      ],
      DbKeys.accounts: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'acc-1',
          'name': 'Carteira',
          'type': 'cash',
          'initialBalance': 0.0,
          'colorHex': '06D6A0',
          'iconCodePoint': 57399,
        },
        <String, dynamic>{
          'id': 'acc-2',
          'name': 'Banco',
          'type': 'checking',
          'initialBalance': 0.0,
          'colorHex': '118AB2',
          'iconCodePoint': 57399,
        },
      ],
    });

    final FinanceController finance = FinanceController(db);
    await finance.addTransaction(
      Transaction(
        id: 't1',
        type: TransactionType.expense,
        amount: 50,
        date: DateTime(2026, 1, 10),
        categoryId: 'cat-food',
        accountId: 'acc-1',
        description: 'Mercado',
      ),
    );
    await finance.addTransaction(
      Transaction(
        id: 't2',
        type: TransactionType.income,
        amount: 1000,
        date: DateTime(2026, 1, 5),
        categoryId: 'cat-salary',
        accountId: 'acc-1',
        description: 'Sal?rio',
      ),
    );
    await finance.transferBetweenAccounts(
      fromAccountId: 'acc-1',
      toAccountId: 'acc-2',
      amount: 200,
    );

    final List<Transaction> incomes =
        finance.filtered(type: TransactionType.income);
    final List<Transaction> expenses =
        finance.filtered(type: TransactionType.expense);

    expect(incomes.map((Transaction t) => t.id), <String>['t2']);
    expect(expenses.map((Transaction t) => t.id), <String>['t1']);
  });

  test('filtered respeita intervalo de datas inclusivo', () async {
    final DataStorePort db = DataStorePort.memory(<String, dynamic>{
      DbKeys.categories: const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'cat-food',
          'name': 'Alimenta??o',
          'kind': 'expense',
          'colorHex': 'FF7043',
          'iconCodePoint': 58261,
        },
      ],
      DbKeys.accounts: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'acc-1',
          'name': 'Carteira',
          'type': 'cash',
          'initialBalance': 0.0,
          'colorHex': '06D6A0',
          'iconCodePoint': 57399,
        },
      ],
    });

    final FinanceController finance = FinanceController(db);
    await finance.addTransaction(
      Transaction(
        id: 't1',
        type: TransactionType.expense,
        amount: 10,
        date: DateTime(2026, 1, 1),
        categoryId: 'cat-food',
        accountId: 'acc-1',
      ),
    );
    await finance.addTransaction(
      Transaction(
        id: 't2',
        type: TransactionType.expense,
        amount: 20,
        date: DateTime(2026, 1, 15),
        categoryId: 'cat-food',
        accountId: 'acc-1',
      ),
    );
    await finance.addTransaction(
      Transaction(
        id: 't3',
        type: TransactionType.expense,
        amount: 30,
        date: DateTime(2026, 1, 31),
        categoryId: 'cat-food',
        accountId: 'acc-1',
      ),
    );

    final List<Transaction> jan15to31 = finance.filtered(
      type: TransactionType.expense,
      from: DateTime(2026, 1, 15),
      to: DateTime(2026, 1, 31),
    );

    expect(jan15to31.map((Transaction t) => t.id), <String>['t2', 't3']);
  });
}
