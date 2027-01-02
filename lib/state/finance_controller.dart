import 'dart:async';

import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/utils/formatters.dart';
import '../core/utils/id_generator.dart';
import '../data/models/account.dart';
import '../data/models/budget.dart';
import '../data/models/category.dart';
import '../data/models/goal.dart';
import '../data/models/transaction.dart';
import '../data/repositories/seed_data.dart';
import '../data/sync/data_store_port.dart';

class FinanceController extends ChangeNotifier {
  FinanceController(this._store) {
    _loadFromStore(notify: false);
  }

  final DataStorePort _store;
  List<Transaction> transactions = <Transaction>[];
  List<Category> categories = <Category>[];
  List<Budget> budgets = <Budget>[];
  List<Goal> goals = <Goal>[];
  List<Account> accounts = <Account>[];

  void _loadFromStore({bool notify = true}) {
    transactions =
        _store.listOf(DbKeys.transactions).map(Transaction.fromJson).toList();
    categories = _store.listOf(DbKeys.categories).map(Category.fromJson).toList();
    budgets = _store.listOf(DbKeys.budgets).map(Budget.fromJson).toList();
    goals = _store.listOf(DbKeys.goals).map(Goal.fromJson).toList();
    accounts = _store.listOf(DbKeys.accounts).map(Account.fromJson).toList();

    // Nunca semeia nem "padroniza" categorias/contas ao carregar ou recarregar:
    // depois da primeira utilização (onboarding) ou da restauração de um backup,
    // a lista salva pelo usuário é a única fonte de verdade — mesmo que fique
    // vazia ou contenha itens renomeados.
    if (_store.canWrite) {
      _migrateLegacySettlement();
      _migrateGoalContributions();
    }
    if (notify) notifyListeners();
  }

  String get currencySymbol => kCurrencySymbols['BRL'] ?? 'R\$';

  Category? categoryById(String id) {
    if (id == accountTransferCategoryId) {
      return Category(
        id: accountTransferCategoryId,
        name: 'Transferência',
        kind: CategoryKind.both,
        colorHex: '7B61FF',
        iconCodePoint: Icons.swap_horiz_rounded.codePoint,
      );
    }
    if (id == goalContributionCategoryId) {
      return Category(
        id: goalContributionCategoryId,
        name: 'Meta',
        kind: CategoryKind.expense,
        colorHex: '06D6A0',
        iconCodePoint: Icons.flag_rounded.codePoint,
      );
    }
    for (final Category c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Category> get transactionCategories => <Category>[
    ...categories,
    categoryById(goalContributionCategoryId)!,
    categoryById(accountTransferCategoryId)!,
  ];

  List<Category> get incomeCategories =>
      categories.where((Category c) => c.supportsIncome).toList();
  List<Category> get expenseCategories =>
      categories.where((Category c) => c.supportsExpense).toList();

  List<Transaction> filtered({
    TransactionType? type,
    String? categoryId,
    DateTime? from,
    DateTime? to,
    String? search,
    bool ascending = true,
    bool excludeTransfers = false,
  }) {
    Iterable<Transaction> result = transactions;
    if (type != null) {
      // Ao filtrar por tipo, SEMPRE exclui transfers (transfer tem tipo expense mas não é despesa real)
      result = result.where((Transaction t) => !t.isTransfer && t.type == type);
    } else if (excludeTransfers) {
      result = result.where((Transaction t) => !t.isTransfer);
    }
    if (categoryId != null && categoryId.isNotEmpty) {
      result = result.where((Transaction t) => t.categoryId == categoryId);
    }
    if (from != null) {
      result = result.where((Transaction t) => !t.date.isBefore(from));
    }
    if (to != null) {
      final DateTime inclusive = DateTime(
        to.year,
        to.month,
        to.day,
        23,
        59,
        59,
      );
      result = result.where((Transaction t) => !t.date.isAfter(inclusive));
    }
    if (search != null && search.trim().isNotEmpty) {
      final String q = search.toLowerCase();
      result = result.where((Transaction t) {
        if (t.description.toLowerCase().contains(q) ||
            t.notes.toLowerCase().contains(q)) {
          return true;
        }
        final String? categoryName = categoryById(t.categoryId)?.name;
        return categoryName != null && categoryName.toLowerCase().contains(q);
      });
    }
    final List<Transaction> list =
        result.toList()..sort((Transaction a, Transaction b) {
          final int byDate = a.date.compareTo(b.date);
          final int effectiveDate = ascending ? byDate : -byDate;
          if (effectiveDate != 0) return effectiveDate;
          // Mesma data: ordem estável por criação, seguindo a mesma direção.
          final int byCreated = a.createdAt.compareTo(b.createdAt);
          return ascending ? byCreated : -byCreated;
        });
    return list;
  }

  double sumFor(Iterable<Transaction> list, TransactionType type) {
    double total = 0;
    for (final Transaction t in list) {
      if (!t.isTransfer && t.type == type) total += t.amount;
    }
    return total;
  }

  double get goalsSaved {
    double total = 0;
    for (final Goal g in goals) {
      total += g.savedAmount;
    }
    return total;
  }

  /// Total guardado em metas dentro do período (para descontar no saldo do
  /// extrato, do mesmo jeito que [accountBalance] já desconta por conta).
  double goalContributionsBetween(DateTime from, DateTime to) =>
      Goal.contributionsBetween(goals, from, to);

  Account? accountById(String? id) {
    if (id == null) return null;
    for (final Account a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Saldo de uma conta: saldo inicial + lançamentos efetivados não futuros
  /// - valores guardados nas metas com origem nesta conta.
  /// Se [balanceOverride] estiver definido na conta, ele substitui o cálculo.
  double accountBalance(String id) {
    final Account? a = accountById(id);
    if (a == null) return 0;
    if (a.balanceOverride != null) return a.balanceOverride!;
    double total = a.initialBalance;
    for (final Transaction t in transactions) {
      if (t.isGoalContribution) continue;
      if (!t.isSettled) continue;
      if (t.isTransfer) {
        if (t.accountId == id) total -= t.amount;
        if (t.transferToAccountId == id) total += t.amount;
        continue;
      }
      if (t.accountId != id) continue;
      total += t.signedAmount;
    }
    for (final Goal g in goals) {
      for (final GoalContribution c in g.contributions) {
        if (c.accountId == id) total -= c.amount;
      }
    }
    return total;
  }

  /// Saldo total = soma dos saldos de todas as contas.
  double get totalBalance {
    double total = 0;
    for (final Account a in accounts) {
      total += accountBalance(a.id);
    }
    return total;
  }

  double get incomeThisMonth {
    final DateTime now = DateTime.now();
    return sumFor(
      transactions.where(
        (Transaction t) =>
            DateHelpers.isSameMonth(t.date, now) && !t.isTransfer,
      ),
      TransactionType.income,
    );
  }

  double get expenseThisMonth {
    final DateTime now = DateTime.now();
    return sumFor(
      transactions.where(
        (Transaction t) =>
            DateHelpers.isSameMonth(t.date, now) &&
            t.isSettled &&
            !t.isTransfer,
      ),
      TransactionType.expense,
    );
  }

  static const int recurrenceHorizonMonths = 24;

  /// [repeatCount] = quantos lançamentos a série tem ao todo (o primeiro
  /// incluído). `null` mantém o horizonte padrão de [recurrenceHorizonMonths].
  Future<void> addTransaction(
    Transaction t, {
    RecurrencePeriod? repeat,
    int? repeatCount,
  }) async {
    if (repeat == null) {
      transactions.add(t);
    } else {
      final String groupId = newId();
      t.recurrenceId = groupId;
      t.recurrence = repeat;
      t.recurrenceCount = repeatCount;
      transactions.add(t);
      transactions.addAll(
        _buildOccurrences(
          t,
          repeat,
          groupId,
          count: _extraOccurrences(repeatCount, 1),
        ),
      );
    }
    await _persistTransactions();
    notifyListeners();
  }

  Future<void> updateTransaction(Transaction t) async {
    if (t.isTransfer) return;
    if (t.isGoalContribution) {
      updateGoalContribution(t);
      return;
    }
    final int index = transactions.indexWhere((Transaction e) => e.id == t.id);
    if (index >= 0) {
      transactions[index] = t;
      _persistTransactions();
      notifyListeners();
    }
  }

  Future<void> deleteTransaction(String id) async {
    final int index = transactions.indexWhere((Transaction t) => t.id == id);
    if (index < 0) return;
    final Transaction transaction = transactions[index];
    if (transaction.isGoalContribution) {
      await _removeGoalContribution(transaction);
      return;
    }
    final Set<String> before = _ids(transactions.map((Transaction t) => t.id));
    transactions.removeWhere((Transaction t) => t.id == id);
    await _persistTransactions(previousIds: before);
    notifyListeners();
  }

  /// Efetiva um lançamento. Se a data ainda for futura, move para hoje;
  /// lançamentos vencidos mantêm a data original. Marca como efetivado.
  Future<void> settleTransaction(String id) async {
    final int index = transactions.indexWhere((Transaction t) => t.id == id);
    if (index < 0) return;
    final DateTime now = DateTime.now();
    final Transaction t = transactions[index];
    if (t.isTransfer) return;
    if (t.isFuture) {
      t.date = DateTime(
        now.year,
        now.month,
        now.day,
        t.date.hour,
        t.date.minute,
      );
    }
    t.isPaid = true;
    transactions[index] = t;
    await _persistTransactions();
    notifyListeners();
  }

  /// Lançamentos vencidos (data passada e ainda não efetivados), do mais
  /// antigo para o mais recente.
  List<Transaction> get overdueTransactions {
    final List<Transaction> list =
        transactions.where((Transaction t) => t.isOverdue).toList()
          ..sort((Transaction a, Transaction b) => a.date.compareTo(b.date));
    return list;
  }

  /// Migração de dados legados: antes a efetivação era automática pela data,
  /// então lançamentos antigos (`isPaid == null`) cuja data já chegou (hoje ou
  /// antes) permanecem efetivados — não viram "vencidos" por causa da mudança
  /// para efetivação manual. É idempotente: lançamentos novos sempre têm
  /// `isPaid` definido (true/false), então nunca são tocados.
  void _migrateLegacySettlement() {
    bool changed = false;
    for (final Transaction t in transactions) {
      if (t.isPaid == null && !t.isFuture) {
        t.isPaid = true;
        changed = true;
      }
    }
    if (changed) unawaited(_persistTransactions());
  }

  Future<void> makeRecurringFrom(
    Transaction anchor,
    RecurrencePeriod repeat, {
    int? repeatCount,
  }) async {
    final int index = transactions.indexWhere(
      (Transaction e) => e.id == anchor.id,
    );
    if (index < 0) return;
    final String groupId = newId();
    anchor.recurrenceId = groupId;
    anchor.recurrence = repeat;
    anchor.recurrenceCount = repeatCount;
    transactions[index] = anchor;
    transactions.addAll(
      _buildOccurrences(
        anchor,
        repeat,
        groupId,
        count: _extraOccurrences(repeatCount, 1),
      ),
    );
    await _persistTransactions();
    notifyListeners();
  }

  Future<void> updateTransactionSeries(
    Transaction anchor, {
    required bool includeFuture,
    RecurrencePeriod? repeat,
    int? repeatCount,
  }) async {
    final int index = transactions.indexWhere(
      (Transaction e) => e.id == anchor.id,
    );
    if (index < 0) return;
    final Transaction original = transactions[index];
    final String? groupId = original.recurrenceId;

    if (!includeFuture || groupId == null) {
      anchor.recurrenceId = original.recurrenceId;
      anchor.recurrence = original.recurrence;
      anchor.recurrenceCount = original.recurrenceCount;
      transactions[index] = anchor;
      _persistTransactions();
      notifyListeners();
      return;
    }

    transactions.removeWhere(
      (Transaction e) =>
          e.recurrenceId == groupId &&
          e.id != anchor.id &&
          e.date.isAfter(anchor.date),
    );

    if (repeat == null) {
      for (final Transaction e in transactions) {
        if (e.recurrenceId == groupId) {
          e.recurrenceId = null;
          e.recurrence = null;
          e.recurrenceCount = null;
        }
      }
      anchor.recurrenceId = null;
      anchor.recurrence = null;
      anchor.recurrenceCount = null;
    } else {
      anchor.recurrenceId = groupId;
      anchor.recurrence = repeat;
      anchor.recurrenceCount = repeatCount;
    }
    final int anchorIndex = transactions.indexWhere(
      (Transaction e) => e.id == anchor.id,
    );
    transactions[anchorIndex] = anchor;
    if (repeat != null) {
      // O número de repetições é do total da série: o que já ficou para trás
      // (incluindo o próprio lançamento) conta.
      final int existing =
          transactions
              .where(
                (Transaction e) =>
                    e.recurrenceId == groupId && !e.date.isAfter(anchor.date),
              )
              .length;
      transactions.addAll(
        _buildOccurrences(
          anchor,
          repeat,
          groupId,
          count: _extraOccurrences(repeatCount, existing),
        ),
      );
      for (final Transaction e in transactions) {
        if (e.recurrenceId == groupId) e.recurrenceCount = repeatCount;
      }
    }
    await _persistTransactions();
    notifyListeners();
  }

  Future<void> deleteTransactionSeries(String id, {required bool includeFuture}) async {
    final int index = transactions.indexWhere((Transaction e) => e.id == id);
    if (index < 0) return;
    final Transaction t = transactions[index];
    final Set<String> before = _ids(transactions.map((Transaction e) => e.id));
    if (!includeFuture || t.recurrenceId == null) {
      transactions.removeAt(index);
    } else {
      transactions.removeWhere(
        (Transaction e) =>
            e.recurrenceId == t.recurrenceId && !e.date.isBefore(t.date),
      );
    }
    await _persistTransactions(previousIds: before);
    notifyListeners();
  }

  DateTime _recurrenceEnd(DateTime start) =>
      addMonths(start, recurrenceHorizonMonths);

  /// Quantas ocorrências gerar além das [existing] já existentes para a série
  /// ficar com [total] lançamentos (nulo = horizonte padrão de 24 meses).
  int? _extraOccurrences(int? total, int existing) {
    if (total == null) return null;
    final int extra = total - existing;
    return extra < 0 ? 0 : extra;
  }

  List<Transaction> _buildOccurrences(
    Transaction base,
    RecurrencePeriod period,
    String groupId, {
    int? count,
  }) {
    final List<DateTime> dates = recurrenceDates(
      base.date,
      period,
      count: count,
      until: count == null ? _recurrenceEnd(base.date) : null,
    );
    return dates
        .map(
          (DateTime date) => Transaction(
            id: newId(),
            type: base.type,
            amount: base.amount,
            categoryId: base.categoryId,
            accountId: base.accountId,
            date: date,
            description: base.description,
            notes: base.notes,
            // Ocorrências futuras nascem pendentes: a efetivação é manual.
            isPaid: false,
            recurrenceId: groupId,
            recurrence: period,
            recurrenceCount: base.recurrenceCount,
          ),
        )
        .toList();
  }

  Future<void> addCategory(Category c) async {
    categories.add(c);
    await _persistCategories();
    notifyListeners();
  }

  /// Cria categorias e contas de fábrica somente na primeira utilização
  /// (conclusão do onboarding) e apenas se ainda não houver nenhuma.
  /// Nunca cria lançamentos, metas, orçamentos ou dados de exemplo.
  Future<void> seedInitialDefaults() async {
    if (!_store.canWrite) return;
    bool changed = false;
    if (categories.isEmpty) {
      categories = SeedData.defaultCategories();
      await _persistCategories();
      changed = true;
    }
    if (accounts.isEmpty) {
      accounts = SeedData.defaultAccounts();
      await _persistAccounts();
      changed = true;
    }
    if (changed) notifyListeners();
  }

  /// Reposição explícita ("Restaurar categorias padrão"): adiciona apenas as
  /// categorias de fábrica ausentes (mesmo nome e tipo), sem renomear, alterar
  /// ou remover nenhuma categoria existente. Retorna quantas foram adicionadas.
  Future<int> restoreDefaultCategories() async {
    final Set<String> beforeIds = _ids(categories.map((Category c) => c.id));
    final List<Category> missing =
        SeedData.missingDefaultCategories(categories);
    if (missing.isEmpty) return 0;
    categories.addAll(missing);
    await _persistCategories(previousIds: beforeIds);
    notifyListeners();
    return missing.length;
  }

  /// Reposição explícita ("Restaurar contas padrão"): adiciona apenas as
  /// contas de fábrica ausentes, sem alterar ou remover contas do usuário.
  Future<int> restoreDefaultAccounts() async {
    final Set<String> beforeIds = _ids(accounts.map((Account a) => a.id));
    final List<Account> missing = SeedData.missingDefaultAccounts(accounts);
    if (missing.isEmpty) return 0;
    accounts.addAll(missing);
    await _persistAccounts(previousIds: beforeIds);
    notifyListeners();
    return missing.length;
  }

  Future<void> updateCategory(Category c) async {
    final int index = categories.indexWhere((Category e) => e.id == c.id);
    if (index >= 0) {
      categories[index] = c;
      _persistCategories();
      notifyListeners();
    }
  }

  Future<void> deleteCategory(String id) async {
    final Set<String> beforeCategories = _ids(categories.map((Category c) => c.id));
    final Set<String> beforeBudgets = _ids(budgets.map((Budget b) => b.id));
    categories.removeWhere((Category c) => c.id == id);
    budgets.removeWhere((Budget b) => b.categoryId == id);
    await _persistCategories(previousIds: beforeCategories);
    await _persistBudgets(previousIds: beforeBudgets);
    notifyListeners();
  }

  int transactionCountForCategory(String categoryId) =>
      transactions.where((Transaction t) => t.categoryId == categoryId).length;

  double spentInCategory(String categoryId, DateTime month) {
    return sumFor(
      transactions.where(
        (Transaction t) =>
            t.categoryId == categoryId &&
            t.type == TransactionType.expense &&
            DateHelpers.isSameMonth(t.date, month),
      ),
      TransactionType.expense,
    );
  }

  static String monthKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  Budget? budgetFor(String categoryId, DateTime month) {
    final String key = monthKey(month);
    for (final Budget b in budgets) {
      if (b.categoryId == categoryId && b.monthKey == key) return b;
    }
    return null;
  }

  List<Budget> budgetsForMonth(DateTime month) {
    final String key = monthKey(month);
    return budgets.where((Budget b) => b.monthKey == key).toList();
  }

  Future<void> setBudget(String categoryId, double limit, DateTime month) async {
    final String key = monthKey(month);
    final int index = budgets.indexWhere(
      (Budget b) => b.categoryId == categoryId && b.monthKey == key,
    );
    if (limit <= 0) {
      if (index >= 0) budgets.removeAt(index);
    } else if (index >= 0) {
      budgets[index] = budgets[index].copyWith(limit: limit);
    } else {
      budgets.add(
        Budget(
          id: newId(),
          categoryId: categoryId,
          limit: limit,
          monthKey: key,
        ),
      );
    }
    await _persistBudgets();
    notifyListeners();
  }

  Future<void> addGoal(Goal g) async {
    goals.add(g);
    await _persistGoals();
    notifyListeners();
  }

  Future<void> updateGoal(Goal g) async {
    final int index = goals.indexWhere((Goal e) => e.id == g.id);
    if (index >= 0) {
      goals[index] = g;
      _persistGoals();
      notifyListeners();
    }
  }

  Future<void> deleteGoal(String id) async {
    final Set<String> beforeGoals = _ids(goals.map((Goal g) => g.id));
    final Set<String> beforeTransactions = _ids(transactions.map((Transaction t) => t.id));
    goals.removeWhere((Goal g) => g.id == id);
    transactions.removeWhere((Transaction t) => t.goalId == id);
    await _persistGoals(previousIds: beforeGoals);
    await _persistTransactions(previousIds: beforeTransactions);
    notifyListeners();
  }

  Future<void> addAccount(Account a) async {
    accounts.add(a);
    await _persistAccounts();
    notifyListeners();
  }

  Future<void> updateAccount(Account a) async {
    final int index = accounts.indexWhere((Account e) => e.id == a.id);
    if (index >= 0) {
      accounts[index] = a;
      _persistAccounts();
      notifyListeners();
    }
  }

  /// Remove uma conta movendo seus lançamentos e metas para a primeira conta
  /// restante. Não permite excluir a última conta.
  Future<void> deleteAccount(String id) async {
    if (accounts.length <= 1) return;
    final Set<String> beforeAccounts = _ids(accounts.map((Account a) => a.id));
    final Set<String> beforeTransactions = _ids(transactions.map((Transaction t) => t.id));
    final Set<String> beforeGoals = _ids(goals.map((Goal g) => g.id));
    accounts.removeWhere((Account a) => a.id == id);
    final String fallback = accounts.first.id;
    for (final Transaction t in transactions) {
      if (t.accountId == id) t.accountId = fallback;
      if (t.transferToAccountId == id) t.transferToAccountId = fallback;
    }
    transactions.removeWhere(
      (Transaction t) => t.isTransfer && t.accountId == t.transferToAccountId,
    );
    for (final Goal g in goals) {
      g.contributions =
          g.contributions
              .map(
                (GoalContribution c) =>
                    c.accountId == id
                        ? GoalContribution(
                          id: c.id,
                          accountId: fallback,
                          amount: c.amount,
                          date: c.date,
                        )
                        : c,
              )
              .toList();
    }
    await _persistTransactions(previousIds: beforeTransactions);
    await _persistAccounts(previousIds: beforeAccounts);
    await _persistGoals(previousIds: beforeGoals);
    notifyListeners();
  }

  Future<bool> transferBetweenAccounts({
    required String fromAccountId,
    required String toAccountId,
    required double amount,
    DateTime? date,
  }) async {
    final double roundedAmount = Money.round2(amount);
    final Account? from = accountById(fromAccountId);
    final Account? to = accountById(toAccountId);
    if (from == null ||
        to == null ||
        fromAccountId == toAccountId ||
        roundedAmount <= 0) {
      return false;
    }
    transactions.add(
      Transaction(
        id: newId(),
        type: TransactionType.expense,
        amount: roundedAmount,
        categoryId: accountTransferCategoryId,
        date: date ?? DateTime.now(),
        accountId: fromAccountId,
        description: 'Transferência: ${from.name} → ${to.name}',
        isPaid: true,
        transferToAccountId: toAccountId,
      ),
    );
    await _persistTransactions();
    notifyListeners();
    return true;
  }

  Future<bool> updateTransfer({
    required String id,
    required String fromAccountId,
    required String toAccountId,
    required double amount,
    required DateTime date,
  }) async {
    final double roundedAmount = Money.round2(amount);
    final Account? from = accountById(fromAccountId);
    final Account? to = accountById(toAccountId);
    final int index = transactions.indexWhere((Transaction t) => t.id == id);
    if (index < 0 ||
        from == null ||
        to == null ||
        fromAccountId == toAccountId ||
        roundedAmount <= 0) {
      return false;
    }
    final Transaction existing = transactions[index];
    if (!existing.isTransfer) return false;
    transactions[index] = existing.copyWith(
      type: TransactionType.expense,
      amount: roundedAmount,
      categoryId: accountTransferCategoryId,
      date: date,
      accountId: fromAccountId,
      description: 'Transferência: ${from.name} → ${to.name}',
      isPaid: true,
      transferToAccountId: toAccountId,
    );
    await _persistTransactions();
    notifyListeners();
    return true;
  }

  Future<void> contributeToGoal(String id, String accountId, double amount) async {
    final int index = goals.indexWhere((Goal g) => g.id == id);
    if (index < 0) return;
    final Goal g = goals[index];
    final GoalContribution contribution = GoalContribution(
      id: newId(),
      accountId: accountId,
      amount: Money.round2(amount),
    );
    g.contributions = <GoalContribution>[...g.contributions, contribution];
    goals[index] = g;
    transactions.add(_transactionForContribution(g, contribution));
    _persistGoals();
    await _persistTransactions();
    notifyListeners();
  }

  Future<bool> updateGoalContribution(Transaction transaction) async {
    if (!transaction.isGoalContribution ||
        transaction.amount <= 0 ||
        transaction.type != TransactionType.expense ||
        transaction.categoryId != goalContributionCategoryId) {
      return false;
    }
    final int goalIndex = goals.indexWhere(
      (Goal g) => g.id == transaction.goalId,
    );
    final int transactionIndex = transactions.indexWhere(
      (Transaction t) => t.id == transaction.id,
    );
    if (goalIndex < 0 || transactionIndex < 0) return false;
    final Goal goal = goals[goalIndex];
    final int contributionIndex = goal.contributions.indexWhere(
      (GoalContribution c) => c.id == transaction.goalContributionId,
    );
    if (contributionIndex < 0) return false;

    final GoalContribution contribution = goal.contributions[contributionIndex];
    final double amount = Money.round2(transaction.amount);
    goal.contributions[contributionIndex] = GoalContribution(
      id: contribution.id,
      accountId: contribution.accountId,
      amount: amount,
      date: contribution.date,
    );
    transactions[transactionIndex] = transaction.copyWith(amount: amount);
    _persistGoals();
    await _persistTransactions();
    notifyListeners();
    return true;
  }

  Future<void> _removeGoalContribution(Transaction transaction) async {
    transactions.removeWhere((Transaction t) => t.id == transaction.id);
    final int goalIndex = goals.indexWhere(
      (Goal g) => g.id == transaction.goalId,
    );
    if (goalIndex >= 0) {
      goals[goalIndex].contributions.removeWhere(
        (GoalContribution c) => c.id == transaction.goalContributionId,
      );
      _persistGoals();
    }
    await _persistTransactions();
    notifyListeners();
  }

  Transaction _transactionForContribution(
    Goal goal,
    GoalContribution contribution,
  ) => Transaction(
    id: 'goal_${goal.id}_${contribution.id}',
    type: TransactionType.expense,
    amount: contribution.amount,
    categoryId: goalContributionCategoryId,
    date: contribution.date,
    accountId: contribution.accountId,
    description: goal.name,
    isPaid: true,
    goalId: goal.id,
    goalContributionId: contribution.id,
  );

  void _migrateGoalContributions({bool notify = false, bool persist = true}) {
    bool changed = false;
    final Set<String> linkedContributions =
        transactions
            .where((Transaction t) => t.isGoalContribution)
            .map((Transaction t) => '${t.goalId}\u0000${t.goalContributionId}')
            .toSet();
    for (final Goal goal in goals) {
      for (final GoalContribution contribution in goal.contributions) {
        final String key = '${goal.id}\u0000${contribution.id}';
        if (!linkedContributions.add(key)) continue;
        transactions.add(_transactionForContribution(goal, contribution));
        changed = true;
      }
    }
    if (changed && persist) {
      // fire-and-forget during load; UI actions will await explicit saves.
      unawaited(_persistTransactions());
    }
    if (notify) notifyListeners();
  }

  Map<String, double> totalsByCategory(
    DateTime from,
    DateTime to, {
    TransactionType? type,
  }) {
    final DateTime inclusive = DateTime(to.year, to.month, to.day, 23, 59, 59);
    final Map<String, double> map = <String, double>{};
    for (final Transaction t in transactions) {
      if (t.isTransfer) continue;
      if (type != null && t.type != type) continue;
      if (t.date.isBefore(from) || t.date.isAfter(inclusive)) continue;
      map[t.categoryId] = (map[t.categoryId] ?? 0) + t.amount;
    }
    return map;
  }

  Map<String, double> expenseByCategory(DateTime from, DateTime to) =>
      totalsByCategory(from, to, type: TransactionType.expense);

  List<MapEntry<DateTime, double>> monthlySeries(
    int months, {
    TransactionType? type,
  }) {
    final DateTime now = DateTime.now();
    final List<MapEntry<DateTime, double>> series =
        <MapEntry<DateTime, double>>[];
    for (int i = months - 1; i >= 0; i--) {
      final DateTime month = DateTime(now.year, now.month - i);
      double total = 0;
      for (final Transaction t in transactions) {
        if (t.isTransfer) continue;
        if (type != null && t.type != type) continue;
        if (DateHelpers.isSameMonth(t.date, month)) total += t.amount;
      }
      series.add(MapEntry<DateTime, double>(month, total));
    }
    return series;
  }

  Future<void> replaceEverything({
    required List<Transaction> transactions,
    required List<Category> categories,
    required List<Budget> budgets,
    required List<Goal> goals,
    required List<Account> accounts,
  }) async {
    this.transactions = transactions;
    this.categories = categories;
    this.budgets = budgets;
    this.goals = goals;
    this.accounts = accounts;
    _migrateGoalContributions(notify: false, persist: false);
    for (final MapEntry<String, List<Map<String, dynamic>>> entry in <String, List<Map<String, dynamic>>>{
      DbKeys.accounts: accounts.map((Account e) => e.toJson()).toList(),
      DbKeys.categories: categories.map((Category e) => e.toJson()).toList(),
      DbKeys.budgets: budgets.map((Budget e) => e.toJson()).toList(),
      DbKeys.goals: goals.map((Goal e) => e.toJson()).toList(),
      DbKeys.transactions: transactions.map((Transaction e) => e.toJson()).toList(),
    }.entries) {
      await _store.replaceCollection(entry.key, entry.value);
    }
    notifyListeners();
  }

  Future<void> _persistTransactions({Set<String>? previousIds}) => _store.setListDiff(
        DbKeys.transactions,
        transactions.map((Transaction e) => e.toJson()).toList(),
        previousIds: previousIds ?? _ids(transactions.map((Transaction e) => e.id)),
      );
  Future<void> _persistCategories({Set<String>? previousIds}) => _store.setListDiff(
        DbKeys.categories,
        categories.map((Category e) => e.toJson()).toList(),
        previousIds: previousIds ?? _ids(categories.map((Category e) => e.id)),
      );
  Future<void> _persistBudgets({Set<String>? previousIds}) => _store.setListDiff(
        DbKeys.budgets,
        budgets.map((Budget e) => e.toJson()).toList(),
        previousIds: previousIds ?? _ids(budgets.map((Budget e) => e.id)),
      );
  Future<void> _persistGoals({Set<String>? previousIds}) =>
      _store.setListDiff(
        DbKeys.goals,
        goals.map((Goal e) => e.toJson()).toList(),
        previousIds: previousIds ?? _ids(goals.map((Goal e) => e.id)),
      );
  Future<void> _persistAccounts({Set<String>? previousIds}) => _store.setListDiff(
        DbKeys.accounts,
        accounts.map((Account e) => e.toJson()).toList(),
        previousIds: previousIds ?? _ids(accounts.map((Account e) => e.id)),
      );

  static Set<String> _ids(Iterable<String> values) => values.toSet();

  void reload() {
    _loadFromStore();
  }

  /// Usado quando o store sincronizado troca de usuário / recarrega do servidor.
  void reloadFromStore() => _loadFromStore();
}
