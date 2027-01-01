import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/category.dart';
import '../../data/models/transaction.dart';
import '../../screens/transactions/transactions_screen.dart';
import '../../state/finance_controller.dart';
import '../../screens/transactions/transaction_editor_screen.dart';
import '../../state/settings_controller.dart';
import 'desktop_theme.dart';

/// Conteúdo do Painel Central no layout desktop/web.
/// Usa os dados reais do FinanceController; quando não há lançamentos,
/// exibe dados de exemplo em reais (sinalizados como exemplo).
class DesktopPanel extends StatelessWidget {
  const DesktopPanel({
    required this.month,
    required this.onMonthChanged,
    super.key,
  });

  final DateTime month;
  final ValueChanged<DateTime> onMonthChanged;

  @override
  Widget build(BuildContext context) {
    final FinanceController finance = context.watch<FinanceController>();
    final SettingsController settings = context.watch<SettingsController>();
    final String sym = settings.currencySymbol;
    final bool sample = finance.transactions.isEmpty;

    final DateTime from = DateHelpers.startOfMonth(month);
    final DateTime to = DateHelpers.endOfMonth(month);
    final List<Transaction> monthTx = finance
        .filtered(from: from, to: to)
        .where((Transaction t) => !t.isTransfer)
        .toList();

    final double income = sample
        ? 5200
        : finance.sumFor(monthTx, TransactionType.income);
    final double expense = sample
        ? 3180.40
        : finance.sumFor(monthTx, TransactionType.expense);
    final double balance = sample ? 8450 : finance.totalBalance;

    final List<_Slice> expenseSlices = sample
        ? const <_Slice>[
            _Slice('Moradia', 1350, DesktopPalette.purple),
            _Slice('Supermercado', 780.40, DesktopPalette.blue),
            _Slice('Transporte', 420, DesktopPalette.turquoise),
            _Slice('Lazer', 310, DesktopPalette.red),
            _Slice('Assinaturas', 320, DesktopPalette.green),
          ]
        : _group(
            monthTx
                .where((Transaction t) => t.type == TransactionType.expense)
                .toList(),
            finance,
          );
    final List<_Slice> incomeSlices = sample
        ? const <_Slice>[]
        : _group(
            monthTx
                .where((Transaction t) => t.type == TransactionType.income)
                .toList(),
            finance,
          );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        const double gap = 16;
        final int cardCols = width >= 760 ? 3 : (width >= 480 ? 2 : 1);
        final bool sideBySide = width >= 700;

        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: <Widget>[
            _PanelHeader(sample: sample),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: _MonthSelector(month: month, onChanged: onMonthChanged),
            ),
            const SizedBox(height: 20),
            _SummaryGrid(
              cols: cardCols,
              gap: gap,
              cards: <_SummaryCardData>[
                _SummaryCardData(
                  'Saldo atual',
                  Money.format(balance, '', symbol: sym),
                  Icons.account_balance_wallet_outlined,
                  DesktopPalette.purple,
                  'Disponível em todas as contas',
                  hidden: settings.settings.hideBalance,
                  hiddenText: '$sym••••••',
                ),
                _SummaryCardData(
                  'Receitas',
                  Money.format(income, '', symbol: sym),
                  Icons.arrow_downward_rounded,
                  DesktopPalette.green,
                  'Entradas de ${DateFormatMonth.label(month)}',
                  hidden: settings.settings.hideBalance,
                  hiddenText: '$sym••••••',
                ),
                _SummaryCardData(
                  'Despesas',
                  Money.format(expense, '', symbol: sym),
                  Icons.arrow_upward_rounded,
                  DesktopPalette.red,
                  'Saídas de ${DateFormatMonth.label(month)}',
                  hidden: settings.settings.hideBalance,
                  hiddenText: '$sym••••••',
                ),
              ],
            ),
            const SizedBox(height: 24),
            sideBySide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _CategoryPanel(
                          title: 'Receitas por categoria',
                          slices: incomeSlices,
                          emptyMessage: 'Nenhuma receita registrada neste mês',
                          emptyHint: 'Adicione uma receita para ver a divisão',
                          linkLabel: 'Ver mais',
                          onLink: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TransactionsScreen(
                                initialType: TransactionType.income,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: gap),
                      Expanded(
                        child: _CategoryPanel(
                          title: 'Despesas por categoria',
                          slices: expenseSlices,
                          emptyMessage: 'Nenhuma despesa neste mês',
                          linkLabel: 'Ver mais',
                          onLink: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TransactionsScreen(
                                initialType: TransactionType.expense,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: <Widget>[
                      _CategoryPanel(
                        title: 'Receitas por categoria',
                        slices: incomeSlices,
                        emptyMessage: 'Nenhuma receita registrada neste mês',
                        emptyHint: 'Adicione uma receita para ver a divisão',
                        linkLabel: 'Ver mais',
                        onLink: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const TransactionsScreen(
                              initialType: TransactionType.income,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: gap),
                      _CategoryPanel(
                        title: 'Despesas por categoria',
                        slices: expenseSlices,
                        emptyMessage: 'Nenhuma despesa neste mês',
                        linkLabel: 'Ver mais',
                        onLink: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const TransactionsScreen(
                              initialType: TransactionType.expense,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ],
        );
      },
    );
  }

  static List<_Slice> _group(
    List<Transaction> list,
    FinanceController finance,
  ) {
    final Map<String, double> totals = <String, double>{};
    for (final Transaction t in list) {
      totals[t.categoryId] = (totals[t.categoryId] ?? 0) + t.amount;
    }
    final List<MapEntry<String, double>> sorted = totals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
          b.value.compareTo(a.value));
    return <_Slice>[
      for (int i = 0; i < sorted.length; i++)
        _Slice(
          finance.categoryById(sorted[i].key)?.name ??
              (sorted[i].key == goalContributionCategoryId
                  ? 'Meta'
                  : 'Sem categoria'),
          sorted[i].value,
          finance.categoryById(sorted[i].key)?.color != null
              ? _safeColor(finance.categoryById(sorted[i].key)!.colorHex)
              : DesktopPalette.chart[i % DesktopPalette.chart.length],
        ),
    ];
  }

  static Color _safeColor(String hex) {
    try {
      return colorFromHex(hex);
    } catch (_) {
      return DesktopPalette.purple;
    }
  }
}

class DateFormatMonth {
  static String label(DateTime month) {
    const List<String> names = <String>[
      'janeiro',
      'fevereiro',
      'março',
      'abril',
      'maio',
      'junho',
      'julho',
      'agosto',
      'setembro',
      'outubro',
      'novembro',
      'dezembro',
    ];
    return names[(month.month - 1).clamp(0, 11)];
  }
}

class _Slice {
  const _Slice(this.name, this.value, this.color);
  final String name;
  final double value;
  final Color color;
}

class _SummaryCardData {
  const _SummaryCardData(
    this.label,
    this.value,
    this.icon,
    this.color,
    this.caption, {
    this.hidden = false,
    this.hiddenText = r'R$••••••',
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String caption;
  final bool hidden;
  final String hiddenText;
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({
    required this.cols,
    required this.gap,
    required this.cards,
  });

  final int cols;
  final double gap;
  final List<_SummaryCardData> cards;

  @override
  Widget build(BuildContext context) {
    final List<Widget> rows = <Widget>[];
    for (int start = 0; start < cards.length; start += cols) {
      final List<_SummaryCardData> slice = cards.skip(start).take(cols).toList();
      rows.add(
        Row(
          children: <Widget>[
            for (int i = 0; i < slice.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: gap),
              Expanded(child: _SummaryCard(data: slice[i])),
            ],
            if (slice.length < cols)
              for (int i = slice.length; i < cols; i++) ...<Widget>[
                SizedBox(width: gap),
                const Expanded(child: SizedBox()),
              ],
          ],
        ),
      );
      if (start + cols < cards.length) rows.add(SizedBox(height: gap));
    }
    return Column(children: rows);
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.data});

  final _SummaryCardData data;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(data.icon, size: 20, color: data.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  data.label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              data.hidden ? data.hiddenText : data.value,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: p.text,
                fontWeight: FontWeight.w700,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            data.caption,
            style: theme.textTheme.bodySmall?.copyWith(
              color: p.muted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _CategoryPanel extends StatelessWidget {
  const _CategoryPanel({
    required this.title,
    required this.slices,
    required this.emptyMessage,
    required this.linkLabel,
    required this.onLink,
    this.emptyHint,
  });

  final String title;
  final List<_Slice> slices;
  final String emptyMessage;
  final String? emptyHint;
  final String linkLabel;
  final VoidCallback onLink;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final double total = slices.fold<double>(
      0,
      (double sum, _Slice s) => sum + s.value,
    );
    final SettingsController settings = context.watch<SettingsController>();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: p.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: onLink,
                style: TextButton.styleFrom(
                  foregroundColor: DesktopPalette.purple,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(linkLabel),
                    const Icon(Icons.arrow_forward_rounded, size: 15),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (slices.isEmpty)
            _EmptyCategory(
              message: emptyMessage,
              hint: emptyHint,
            )
          else
            _DonutContent(
              slices: slices,
              total: total,
              symbol: settings.currencySymbol,
              hidden: settings.settings.hideBalance,
            ),
        ],
      ),
    );
  }
}

class _EmptyCategory extends StatelessWidget {
  const _EmptyCategory({
    required this.message,
    required this.hint,
  });

  final String message;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    return SizedBox(
      height: 250,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: p.sidebar,
                shape: BoxShape.circle,
                border: Border.all(color: p.border),
              ),
              child: Icon(
                Icons.pie_chart_outline_rounded,
                size: 28,
                color: p.muted.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: p.muted,
              ),
            ),
            if (hint != null) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: p.muted.withValues(alpha: 0.75),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DonutContent extends StatelessWidget {
  const _DonutContent({
    required this.slices,
    required this.total,
    required this.symbol,
    required this.hidden,
  });

  final List<_Slice> slices;
  final double total;
  final String symbol;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool stacked = constraints.maxWidth < 340;
        final Widget chart = SizedBox(
          width: 188,
          height: 188,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              PieChart(
                PieChartData(
                  sectionsSpace: 3,
                  centerSpaceRadius: 64,
                  startDegreeOffset: -90,
                  sections: <PieChartSectionData>[
                    for (final _Slice slice in slices)
                      PieChartSectionData(
                        value: slice.value,
                        color: slice.color,
                        title: '',
                        radius: 26,
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'Total',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: p.muted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      hidden
                          ? '$symbol••••'
                          : Money.format(total, '', symbol: symbol),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: p.text,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
        final Widget legend = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (final _Slice slice in slices.take(6)) ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: slice.color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        slice.name,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: p.muted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      hidden
                          ? '••••'
                          : Money.format(slice.value, '', symbol: symbol),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.text,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
        if (stacked) {
          return Column(
            children: <Widget>[
              chart,
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: legend),
            ],
          );
        }
        return Row(
          children: <Widget>[
            chart,
            const SizedBox(width: 16),
            Expanded(child: legend),
          ],
        );
      },
    );
  }
}

class _MonthSelector extends StatelessWidget {
  const _MonthSelector({required this.month, required this.onChanged});

  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  String _monthLabel(DateTime d) {
    const List<String> months = <String>[
      'janeiro',
      'fevereiro',
      'março',
      'abril',
      'maio',
      'junho',
      'julho',
      'agosto',
      'setembro',
      'outubro',
      'novembro',
      'dezembro',
    ];
    final String m = months[(d.month - 1).clamp(0, 11)];
    return '$m ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final String label = _monthLabel(month);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: p.sidebar,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: 'Mês anterior',
            onPressed: () => onChanged(DateTime(month.year, month.month - 1, 1)),
            icon: Icon(Icons.chevron_left, color: p.text),
            visualDensity: VisualDensity.compact,
          ),
          InkWell(
            onTap: () async {
              final DateTime? picked = await showDatePicker(
                context: context,
                initialDate: DateTime(month.year, month.month, 1),
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
                helpText: 'Selecionar mês',
                initialDatePickerMode: DatePickerMode.year,
              );
              if (picked != null) {
                onChanged(DateTime(picked.year, picked.month, 1));
              }
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(Icons.calendar_month_outlined, size: 18, color: p.muted),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Próximo mês',
            onPressed: () => onChanged(DateTime(month.year, month.month + 1, 1)),
            icon: Icon(Icons.chevron_right, color: p.text),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

/// Cabeçalho do Painel Central com controles de tema e privacidade de valores.
class _PanelHeader extends StatelessWidget {
  const _PanelHeader({required this.sample});

  final bool sample;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final SettingsController settings = context.watch<SettingsController>();
    final bool dark = theme.brightness == Brightness.dark;
    final bool hidden = settings.settings.hideBalance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Painel Central',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Visão geral das suas finanças',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: p.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (sample)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: DesktopPalette.purple.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: DesktopPalette.purple.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Dados de exemplo',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: DesktopPalette.purple,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: p.sidebar,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _ThemeChoice(
                    label: 'Claro',
                    icon: Icons.light_mode_rounded,
                    selected: !dark,
                    onTap: () => settings.setThemeMode(AppThemeMode.light),
                  ),
                  _ThemeChoice(
                    label: 'Escuro',
                    icon: Icons.dark_mode_rounded,
                    selected: dark,
                    onTap: () => settings.setThemeMode(AppThemeMode.dark),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Botão Ocultar/Mostrar valores
                  InkWell(
                    onTap: () => settings.setHideBalance(!hidden),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: hidden
                            ? DesktopPalette.purple.withValues(alpha: 0.16)
                            : p.sidebar,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: hidden
                              ? DesktopPalette.purple.withValues(alpha: 0.45)
                              : p.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            hidden
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            size: 18,
                            color: hidden ? DesktopPalette.purple : p.muted,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              hidden ? 'Mostrar valores' : 'Ocultar valores',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: hidden ? DesktopPalette.purple : p.text,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 44,
          child: FilledButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TransactionEditorScreen(),
                ),
              );
            },
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Novo Lançamento'),
            style: FilledButton.styleFrom(
              backgroundColor: DesktopPalette.purple,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    return Material(
      color: selected
          ? DesktopPalette.purple.withValues(alpha: 0.18)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 17,
                color: selected ? DesktopPalette.purple : p.muted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: selected ? DesktopPalette.purple : p.muted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
