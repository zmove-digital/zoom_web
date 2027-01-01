import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/formatters.dart';
import '../data/models/category.dart';
import '../data/models/transaction.dart';
import '../state/finance_controller.dart';

class _CategoryGroup {
  _CategoryGroup(this.category, this.items, this.total);

  final Category category;
  final List<Transaction> items;
  final double total;
}

class PdfReportService {
  Future<List<int>> buildCategoryReport({
    required FinanceController finance,
    required List<String> categoryIds,
    required DateTime from,
    required DateTime to,
    required String periodLabel,
    required String symbol,
  }) async {
    final List<_CategoryGroup> groups = _groups(finance, categoryIds, from, to);

    // Carrega o logo antecipadamente para uso no header
    final Uint8List logoBytes = (await rootBundle.load('assets/branding/logo.png'))
        .buffer
        .asUint8List();

    double grandTotal = 0;
    for (final _CategoryGroup g in groups) {
      grandTotal += g.total;
    }
    double incomeTotal = 0;
    for (final Transaction t in finance.filtered(
      type: TransactionType.income,
      from: from,
      to: to,
    )) {
      incomeTotal += t.amount;
    }
    double expenseTotal = 0;
    for (final Transaction t in finance.filtered(
      type: TransactionType.expense,
      from: from,
      to: to,
    )) {
      expenseTotal += t.amount;
    }

    final pw.Document doc = pw.Document();
    pw.ThemeData? theme;
    try {
      final pw.Font base = pw.Font.ttf(
        await rootBundle.load('assets/fonts/Poppins-400.ttf'),
      );
      final pw.Font bold = pw.Font.ttf(
        await rootBundle.load('assets/fonts/Poppins-700.ttf'),
      );
      theme = pw.ThemeData.withFont(base: base, bold: bold);
    } catch (_) {
      theme = null;
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        theme: theme,
        header:
            (pw.Context ctx) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Container(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Image(
                    pw.MemoryImage(logoBytes),
                    height: 28,
                    width: 28,
                  ),
                ),
                pw.Text(
                  'Relatório por categoria',
                  style: const pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'Período: $periodLabel',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.Text(
                  'Gerado em ${DateHelpers.dateTime.format(DateTime.now())}',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Divider(),
              ],
            ),
        footer:
            (pw.Context ctx) => pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                '${ctx.pageNumber}/${ctx.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey600,
                ),
              ),
            ),
        build:
            (pw.Context ctx) => <pw.Widget>[
              if (groups.isEmpty)
                pw.Text('Nenhum lançamento encontrado neste período.'),
              ...groups.map((_CategoryGroup g) => _groupBlock(g, symbol)),
              pw.SizedBox(height: 8),
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: <pw.Widget>[
                  pw.Text(
                    'Total geral',
                    style: const pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    Money.format(grandTotal, '', symbol: symbol),
                    style: const pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
              pw.NewPage(),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  _fichaT(
                    income: incomeTotal,
                    expense: expenseTotal,
                    periodLabel: periodLabel,
                    symbol: symbol,
                  ),
                  pw.SizedBox(height: 16),
                  _pieChartAll(
                    groups: groups,
                    symbol: symbol,
                  ),
                  pw.SizedBox(height: 16),
                  _pieChartDespesas(
                    groups: groups,
                    symbol: symbol,
                  ),
                ],
              ),
            ],
      ),
    );

    return doc.save();
  }

  List<_CategoryGroup> _groups(
    FinanceController finance,
    List<String> categoryIds,
    DateTime from,
    DateTime to,
  ) {
    final List<_CategoryGroup> groups = <_CategoryGroup>[];
    for (final String id in categoryIds) {
      if (id == accountTransferCategoryId) continue;
      final Category? c = finance.categoryById(id);
      if (c == null) continue;
      final List<Transaction> items = finance.filtered(
        categoryId: id,
        from: from,
        to: to,
      ).where((Transaction t) => !t.isTransfer).toList()
        ..sort((Transaction a, Transaction b) => a.date.compareTo(b.date));
      if (items.isEmpty) continue;
      double total = 0;
      for (final Transaction t in items) {
        total += t.signedAmount;
      }
      groups.add(_CategoryGroup(c, items, total));
    }
    groups.sort(
      (_CategoryGroup a, _CategoryGroup b) => a.category.name
          .toLowerCase()
          .compareTo(b.category.name.toLowerCase()),
    );
    return groups;
  }

  pw.Widget _groupBlock(_CategoryGroup g, String symbol) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                g.category.name,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: _pdfColor(g.category.colorHex),
                ),
              ),
              pw.Text(
                Money.format(g.total, '', symbol: symbol),
                style: const pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 4),
        ...g.items.map(
          (Transaction t) => pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              children: <pw.Widget>[
                pw.SizedBox(
                  width: 70,
                  child: pw.Text(
                    DateHelpers.full.format(t.date),
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ),
                pw.Expanded(
                  child: pw.Text(
                    <String>[
                      t.description.trim().isEmpty
                          ? g.category.name
                          : t.description,
                      if (!t.isSettled) '(pendente)',
                    ].join(' '),
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ),
                pw.Text(
                  '${t.type == TransactionType.income ? '+' : '-'} '
                  '${Money.format(t.amount.abs(), '', symbol: symbol)}',
                  style: pw.TextStyle(
                    fontSize: 10,
                    color:
                        t.type == TransactionType.income
                            ? PdfColors.green700
                            : PdfColors.red700,
                  ),
                ),
              ],
            ),
          ),
        ),
        pw.SizedBox(height: 10),
      ],
    );
  }

  pw.Widget _fichaT({
    required double income,
    required double expense,
    required String periodLabel,
    required String symbol,
  }) {
    pw.Widget cell(String label, double value, PdfColor color,
        {bool right = false}) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        alignment: right ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
        child: pw.Column(
          crossAxisAlignment:
              right ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: color,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              Money.format(value, '', symbol: symbol),
              style: pw.TextStyle(
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.SizedBox(height: 2),
        pw.Text(
          'Totais de receitas e despesas do período: $periodLabel',
          style: const pw.TextStyle(
            fontSize: 10,
            color: PdfColors.grey700,
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey500, width: 0.8),
          ),
          child: pw.Column(
            children: <pw.Widget>[
              pw.Container(
                width: double.infinity,
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.grey500, width: 0.8),
                  ),
                  color: PdfColors.grey100,
                ),
                child: pw.Center(
                  child: pw.Text(
                    'Resumo do período',
                    style: const pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Expanded(
                    child: pw.Container(
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(
                          right: pw.BorderSide(
                            color: PdfColors.grey500,
                            width: 0.8,
                          ),
                        ),
                      ),
                      child: cell('Receitas', income, PdfColors.green700),
                    ),
                  ),
                  pw.Expanded(
                    child: cell('Despesas', expense, PdfColors.red700,
                        right: true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Gráfico em pizza das receitas do período (origem das receitas).
  pw.Widget _pieChartAll({
    required List<_CategoryGroup> groups,
    required String symbol,
  }) {
    final List<_CategoryGroup> receitas =
        groups.where((_CategoryGroup g) => g.total > 0).toList();
    final double totalGeral =
        receitas.fold(0.0, (double sum, _CategoryGroup g) => sum + g.total);

    final Map<String, double> categoryTotals = <String, double>{};
    final Map<String, PdfColor> colorByName = <String, PdfColor>{};
    for (final _CategoryGroup g in receitas) {
      categoryTotals[g.category.name] =
          (categoryTotals[g.category.name] ?? 0.0) + g.total;
      colorByName.putIfAbsent(g.category.name, () => _pdfColor(g.category.colorHex));
    }

    final List<MapEntry<String, double>> sorted = categoryTotals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
          b.value.compareTo(a.value));

    final List<PdfColor> palette = <PdfColor>[
      PdfColors.green700,
      PdfColors.blue700,
      PdfColors.teal700,
      PdfColors.purple700,
      PdfColors.orange700,
      PdfColors.cyan700,
      PdfColors.amber700,
      PdfColors.indigo700,
      PdfColors.lime700,
      PdfColors.pink700,
    ];

    final List<PdfColor> colors = <PdfColor>[];
    for (int i = 0; i < sorted.length; i++) {
      colors.add(colorByName[sorted[i].key] ?? palette[i % palette.length]);
    }

    return _pieSection(
      title: 'Origem das Receitas',
      emptyLabel: 'Não há receitas neste período.',
      totalLabel: 'Total de Receitas',
      total: totalGeral,
      symbol: symbol,
      entries: sorted,
      colors: colors,
      totalColor: PdfColors.green700,
    );
  }

  /// Gráfico em pizza das despesas do período (origem das despesas).
  pw.Widget _pieChartDespesas({
    required List<_CategoryGroup> groups,
    required String symbol,
  }) {
    final List<_CategoryGroup> despesas =
        groups.where((_CategoryGroup g) => g.total < 0).toList();
    final double totalDespesas = despesas.fold(
      0.0,
      (double sum, _CategoryGroup g) => sum + g.total.abs(),
    );

    final Map<String, double> categoryTotals = <String, double>{};
    final Map<String, PdfColor> colorByName = <String, PdfColor>{};
    for (final _CategoryGroup g in despesas) {
      final double value = g.total.abs();
      categoryTotals[g.category.name] =
          (categoryTotals[g.category.name] ?? 0.0) + value;
      colorByName.putIfAbsent(g.category.name, () => _pdfColor(g.category.colorHex));
    }

    final List<MapEntry<String, double>> sorted = categoryTotals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
          b.value.compareTo(a.value));

    final List<PdfColor> palette = <PdfColor>[
      PdfColors.red700,
      PdfColors.orange700,
      PdfColors.amber700,
      PdfColors.deepOrange700,
      PdfColors.pink700,
      PdfColors.purple700,
      PdfColors.brown700,
      PdfColors.blueGrey700,
      PdfColors.indigo700,
      PdfColors.grey700,
    ];

    final List<PdfColor> colors = <PdfColor>[];
    for (int i = 0; i < sorted.length; i++) {
      colors.add(colorByName[sorted[i].key] ?? palette[i % palette.length]);
    }

    final List<MapEntry<String, double>> top3 = sorted.take(3).toList();

    return _pieSection(
      title: 'Origem das Despesas',
      emptyLabel: 'Não há despesas neste período.',
      totalLabel: 'Total de Despesas',
      total: totalDespesas,
      symbol: symbol,
      entries: sorted,
      colors: colors,
      totalColor: PdfColors.red700,
      footer: top3.isEmpty
          ? null
          : pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.SizedBox(height: 10),
                pw.Text(
                  'As três maiores despesas',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey800,
                  ),
                ),
                pw.SizedBox(height: 4),
                ...top3.asMap().entries.map((MapEntry<int, MapEntry<String, double>> e) {
                  final int idx = e.key + 1;
                  final MapEntry<String, double> item = e.value;
                  final double pct = totalDespesas == 0 ? 0 : (item.value / totalDespesas) * 100;
                  return pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 2),
                    child: pw.Text(
                      '$idx. ${item.key}: ${Money.format(item.value, '', symbol: symbol)} (${pct.toStringAsFixed(1)}%)',
                      style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
                    ),
                  );
                }),
              ],
            ),
    );
  }

  pw.Widget _pieSection({
    required String title,
    required String emptyLabel,
    required String totalLabel,
    required double total,
    required String symbol,
    required List<MapEntry<String, double>> entries,
    required List<PdfColor> colors,
    required PdfColor totalColor,
    pw.Widget? footer,
  }) {
    if (total <= 0 || entries.isEmpty) {
      return pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(
              title,
              style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              emptyLabel,
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
          ],
        ),
      );
    }

    final List<MapEntry<String, double>> legendEntries = entries.take(6).toList();
    final double legendTotal =
        legendEntries.fold(0.0, (double s, MapEntry<String, double> e) => s + e.value);
    final double others = total - legendTotal;

    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Text(
            title,
            style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.SizedBox(
                width: 150,
                height: 150,
                child: pw.Chart(
                  grid: pw.PieGrid(),
                  datasets: List<pw.Dataset>.generate(entries.length, (int i) {
                    return pw.PieDataSet(
                      drawSurface: true,
                      drawBorder: false,
                      offset: 0,
                      color: colors[i % colors.length],
                      value: entries[i].value,
                      legend: entries[i].key,
                    );
                  }),
                ),
              ),
              pw.SizedBox(width: 16),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    ...legendEntries.asMap().entries.map(
                      (MapEntry<int, MapEntry<String, double>> e) {
                        final int i = e.key;
                        final MapEntry<String, double> item = e.value;
                        final double pct = (item.value / total) * 100;
                        return pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 4),
                          child: pw.Row(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: <pw.Widget>[
                              pw.Container(
                                width: 9,
                                height: 9,
                                margin: const pw.EdgeInsets.only(top: 2),
                                decoration: pw.BoxDecoration(
                                  color: colors[i % colors.length],
                                  shape: pw.BoxShape.circle,
                                ),
                              ),
                              pw.SizedBox(width: 6),
                              pw.Expanded(
                                child: pw.Text(
                                  '${item.key}  ${Money.format(item.value, '', symbol: symbol)} (${pct.toStringAsFixed(1)}%)',
                                  style: const pw.TextStyle(fontSize: 8.5),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (others > 0.01)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 4),
                        child: pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: <pw.Widget>[
                            pw.Container(
                              width: 9,
                              height: 9,
                              margin: const pw.EdgeInsets.only(top: 2),
                              decoration: const pw.BoxDecoration(
                                color: PdfColors.grey400,
                                shape: pw.BoxShape.circle,
                              ),
                            ),
                            pw.SizedBox(width: 6),
                            pw.Expanded(
                              child: pw.Text(
                                'Outros  ${Money.format(others, '', symbol: symbol)} (${((others / total) * 100).toStringAsFixed(1)}%)',
                                style: const pw.TextStyle(fontSize: 8.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            '$totalLabel: ${Money.format(total, '', symbol: symbol)}',
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: totalColor,
            ),
          ),
          if (footer != null) footer,
        ],
      ),
    );
  }

  PdfColor _pdfColor(String hex) {
    String value = hex.replaceAll('#', '').trim();
    if (value.length == 6) value = 'FF$value';
    final int parsed = int.tryParse(value, radix: 16) ?? 0xFF6C5CE7;
    return PdfColor.fromInt(parsed);
  }
}
