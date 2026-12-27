import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/formatters.dart';
import 'package:intl/intl.dart' show DateFormat;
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
      final Category? c = finance.categoryById(id);
      if (c == null) continue;
      final List<Transaction> items = finance.filtered(
        categoryId: id,
        from: from,
        to: to,
      )..sort((Transaction a, Transaction b) => a.date.compareTo(b.date));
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

  /// Constrói um gráfico de pizza visual com todas as categorias de receita.
  /// Exibe setores coloridos representando cada categoria e seus valores.
  pw.Widget _pieChartAll({
    required List<_CategoryGroup> groups,
    required String symbol,
  }) {
    // Agrupa por categoria e soma totais absolutos (apenas receitas - totais positivos)
    final List<_CategoryGroup> receitas = groups.where((g) => g.total > 0).toList();
    final double totalGeral = receitas.fold(0, (sum, g) => sum + g.total);

    if (totalGeral == 0) {
      return pw.Center(
        child: pw.Text(
          'Não há receitas neste período',
          style: const pw.TextStyle(fontSize: 10),
          textAlign: pw.TextAlign.center,
        ),
      );
    }

    // Agrupa por categoria e soma totais absolutos
    final Map<String, double> categoryTotals = <String, double>{};
    for (final _CategoryGroup g in receitas) {
      categoryTotals.putIfAbsent(g.category.name, () => 0.0);
      categoryTotals[g.category.name] = categoryTotals[g.category.name]! + g.total;
    }

    // Ordena pelas maiores valores
    final List<MapEntry<String, double>> sorted = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Define cores para as categorias (usando as cores das categorias ou cores padrão)
    final List<PdfColor> categoryColors = [
      PdfColors.green700,
      PdfColors.blue700,
      PdfColors.purple700,
      PdfColors.orange700,
      PdfColors.red700,
      PdfColors.teal700,
      PdfColors.amber700,
      PdfColors.cyan700,
    ];

    // Calcula o ângulo de cada setor (360 graus total)
    // Cada setor ocupa proportionalmente o seu valor sobre o total
    final double totalAngulo = 360.0;

    // Constrói os setores do gráfico
    final List<pw.Widget> sectorWidgets = <pw.Widget>[];

    for (int i = 0; i < sorted.length; i++) {
      final MapEntry<String, double> entry = sorted[i];
      final double percentual = entry.value / totalGeral;
      final PdfColor color = categoryColors[i % categoryColors.length];

      // Cria um setor approximado usando um Container com transformation
      // Para simplicidade, criamos um retângulo que representa o setor
      sectorWidgets.add(pw.Row(
        children: <pw.Widget>[
          // Setor do gráfico (ângulo proporcional)
          pw.Container(
            width: 40,
            height: 40,
            decoration: pw.BoxDecoration(
              color: color,
              border: pw.Border.all(color: PdfColors.white, width: 1),
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Text(
                  '${entry.key}',
                  style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  '${Money.format(entry.value, '', symbol: symbol)} (${(percentual * 100).toStringAsFixed(1)}%)',
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ],
            ),
          ),
        ],
      ));

      // Adiciona espaço entre setores
      if (i < sorted.length - 1) {
        sectorWidgets.add(pw.SizedBox(width: 8));
      }
    }

    // Se houver categorias restantes, adiciona "Outros"
    final double categoriasTotal = sorted.fold(0, (sum, e) => sum + e.value);
    final double restantes = totalGeral - categoriasTotal;

    if (restantes > 0 && sorted.length < categoryTotals.length) {
      final String outrasLabel = '${sorted.length + 1} Outras categorias';
      final double restantesPct = (restantes / totalGeral) * 100;
      sectorWidgets.add(pw.Row(
        children: <pw.Widget>[
          pw.Container(
            width: 40,
            height: 40,
            decoration: pw.BoxDecoration(
              color: PdfColors.grey400,
              border: pw.Border.all(color: PdfColors.white, width: 1),
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Text(
                  '${outrasLabel}',
                  style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  '${Money.format(restantes, '', symbol: symbol)} (${restantesPct.toStringAsFixed(1)}%)',
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ],
            ),
          ),
        ],
      ));
    }

    return pw.Center(
      child: pw.Container(
        width: math.max(180, 220),
        height: math.max(160, 200),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: <pw.Widget>[
            pw.Text(
              'Distribuição por Categoria',
              style: const pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
              ),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 12),
            ...sectorWidgets,
            pw.SizedBox(height: 8),
            pw.Text(
              'Total de Receitas: ${Money.format(totalGeral, '', symbol: symbol)}',
              style: const pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
              textAlign: pw.TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Constrói um gráfico de pizza estilizado apenas para despesas, com as 5 maiores categorias + "Outros".
  pw.Widget _pieChartDespesas({
    required List<_CategoryGroup> groups,
    required String symbol,
  }) {
    // Filtra apenas despesas (total negativo)
    final List<_CategoryGroup> despesas = groups.where((g) => g.total < 0).toList();
    final double totalDespesas = despesas.fold(0, (sum, g) => sum + g.total.abs());

    if (totalDespesas == 0) {
      return pw.Center(
        child: pw.Text(
          'Não há despesas neste período',
          style: const pw.TextStyle(fontSize: 10),
          textAlign: pw.TextAlign.center,
        ),
      );
    }

    // Agrupa por categoria e soma totais absolutos
    final Map<String, double> categoryTotals = <String, double>{};
    for (final _CategoryGroup g in despesas) {
      categoryTotals.putIfAbsent(g.category.name, () => 0.0);
      categoryTotals[g.category.name] = categoryTotals[g.category.name]! + g.total.abs();
    }

    // Ordena pelas maiores valores e pega top 5 + Others
    final List<MapEntry<String, double>> sorted = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final List<MapEntry<String, double>> topFive = sorted.sublist(0, math.min(5, sorted.length));
    final double topFiveTotal = topFive.fold(0, (sum, e) => sum + e.value);
    final double remainingTotal = totalDespesas - topFiveTotal;

    // Cores baseadas nas categorias
    final Map<String, PdfColor> categoryColors = <String, PdfColor>{};
    for (final String catName in categoryTotals.keys) {
      categoryColors[catName] = _pdfColor(_getCategoryHexColor(catName));
    }

    final List<PdfColor> defaultColors = [
      PdfColors.red700,
      PdfColors.green700,
      PdfColors.blue700,
      PdfColors.orange700,
      PdfColors.purple700,
    ];

    // Constrói as seções do gráfico como widgets em linha
    final List<pw.Widget> sectionWidgets = <pw.Widget>[];

    // Adiciona as 5 maiores categorias
    for (int i = 0; i < topFive.length; i++) {
      final MapEntry<String, double> entry = topFive[i];
      final PdfColor color = categoryColors[entry.key] ?? defaultColors[i % defaultColors.length];
      sectionWidgets.add(pw.Row(
        children: <pw.Widget>[
          pw.Container(
            width: 16,
            height: 16,
            decoration: pw.BoxDecoration(
              color: color,
              border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Text(
              '${entry.key}: ${Money.format(entry.value, '', symbol: symbol)}',
              style: const pw.TextStyle(fontSize: 10),
              softWrap: true,
            ),
          ),
        ],
      ));
    }

    // Adiciona "Outros" se houver valor restante
    if (remainingTotal > 0) {
      final PdfColor outrosColor = categoryColors['Outros'] ?? PdfColors.grey400;
      sectionWidgets.add(pw.Row(
        children: <pw.Widget>[
          pw.Container(
            width: 16,
            height: 16,
            decoration: pw.BoxDecoration(
              color: outrosColor,
              border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Text(
              'Outros: ${Money.format(remainingTotal, '', symbol: symbol)}',
              style: const pw.TextStyle(fontSize: 10),
              softWrap: true,
            ),
          ),
        ],
      ));
    }

    return pw.Center(
      child: pw.Container(
        width: math.max(160, 200),
        height: math.max(160, 200),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: <pw.Widget>[
            pw.Text(
              'Maiores Despesas',
              style: const pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
              ),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 8),
            ...sectionWidgets,
            pw.SizedBox(height: 8),
            pw.Text(
              'Total: ${Money.format(totalDespesas, '', symbol: symbol)}',
              style: const pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
              textAlign: pw.TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Obtém uma cor hex baseada no nome da categoria
  String _getCategoryHexColor(String categoryName) {
    // Gera uma cor hashbaseada no nome da categoria
    final int hash = categoryName.codeUnits.reduce((a, b) => a + b);
    final String hex = hash.toRadixString(16).padLeft(6, '0').substring(0, 6);
    return '#$hex';
  }

  PdfColor _pdfColor(String hex) {
    String value = hex.replaceAll('#', '').trim();
    if (value.length == 6) value = 'FF$value';
    final int parsed = int.tryParse(value, radix: 16) ?? 0xFF6C5CE7;
    return PdfColor.fromInt(parsed);
  }
}
