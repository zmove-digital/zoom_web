import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/id_generator.dart';
import '../../data/models/category.dart';
import '../../state/finance_controller.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/category_avatar.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/section_card.dart';

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final FinanceController finance = context.watch<FinanceController>();
    final ThemeData theme = Theme.of(context);
    final bool wide = MediaQuery.sizeOf(context).width >= 620;

    final List<Category> income =
        finance.categories.where((Category c) => c.supportsIncome).toList();
    final List<Category> expense =
        finance.categories.where((Category c) => c.supportsExpense).toList();

    final Widget newButton = FilledButton.icon(
      onPressed: () => _openEditor(context, null),
      icon: const Icon(Icons.add),
      label: const Text('Nova categoria'),
    );

    final Widget restoreButton = OutlinedButton.icon(
      onPressed: () => _restoreDefaults(context),
      icon: const Icon(Icons.restore_rounded),
      label: const Text('Restaurar categorias padrão'),
    );

    return AppScaffold(
      title: 'Categorias',
      actions: wide && finance.categories.isNotEmpty
          ? <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: newButton,
              ),
            ]
          : null,
      floatingActionButton: wide || finance.categories.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(context, null),
              icon: const Icon(Icons.add),
              label: const Text('Nova'),
            ),
      body: finance.categories.isEmpty
          ? EmptyState(
              icon: Icons.category_outlined,
              title: 'Sem categorias',
              message: 'Crie categorias de despesa, receita ou ambas para organizar seus lançamentos.',
              action: Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: <Widget>[newButton, restoreButton],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: <Widget>[
                if (income.isNotEmpty)
                  _group(context, theme, 'Receitas', income),
                if (expense.isNotEmpty)
                  _group(context, theme, 'Despesas', expense),
                Center(child: restoreButton),
              ],
            ),
    );
  }

  Future<void> _restoreDefaults(BuildContext context) async {
    final FinanceController finance = context.read<FinanceController>();
    final int added = await finance.restoreDefaultCategories();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'As categorias padrão já estão na sua lista.'
              : added == 1
                  ? '1 categoria padrão adicionada.'
                  : '$added categorias padrão adicionadas.',
        ),
      ),
    );
  }

  Widget _group(BuildContext context, ThemeData theme, String label,
      List<Category> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            label,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: items
                .map(
                  (Category c) => ListTile(
                    leading: CategoryAvatar(category: c),
                    title: Text(c.name),
                    subtitle: Text(_kindLabel(c.kind)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openEditor(context, c),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  String _kindLabel(CategoryKind kind) {
    switch (kind) {
      case CategoryKind.income:
        return 'Somente receitas';
      case CategoryKind.expense:
        return 'Somente despesas';
      case CategoryKind.both:
        return 'Receitas e despesas';
    }
  }

  void _openEditor(BuildContext context, Category? category) {
    final bool dialog = MediaQuery.sizeOf(context).width >= 620;
    if (dialog) {
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: _CategoryEditor(category: category, dialog: true),
          ),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _CategoryEditor(category: category, dialog: false),
    );
  }
}

class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({this.category, required this.dialog});

  final Category? category;
  final bool dialog;

  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  late TextEditingController _name;
  late CategoryKind _kind;
  late int _icon;
  late String _colorHex;
  late String _sticker;

  @override
  void initState() {
    super.initState();
    final Category? c = widget.category;
    _name = TextEditingController(text: c?.name ?? '');
    _kind = c?.kind ?? CategoryKind.expense;
    _icon = c?.iconCodePoint ?? kCategoryIconChoices.first;
    _colorHex = c?.colorHex ?? kPaletteHex.first;
    _sticker = c?.sticker ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final FinanceController finance = context.read<FinanceController>();
    final String name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dê um nome para a categoria')),
      );
      return;
    }
    if (widget.category == null) {
      await finance.addCategory(
        Category(
          id: newId(),
          name: name,
          kind: _kind,
          colorHex: _colorHex,
          iconCodePoint: _icon,
          sticker: _sticker,
        ),
      );
    } else {
      await finance.updateCategory(
        widget.category!.copyWith(
          name: name,
          kind: _kind,
          colorHex: _colorHex,
          iconCodePoint: _icon,
          sticker: _sticker,
        ),
      );
    }
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final FinanceController finance = context.read<FinanceController>();
    final int count =
        finance.transactionCountForCategory(widget.category!.id);
    if (count > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Não é possível excluir: $count lançamento(s) usam esta categoria.'),
        ),
      );
      return;
    }
    await finance.deleteCategory(widget.category!.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color accent = colorFromHex(_colorHex);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        22,
        widget.dialog ? 24 : 16,
        22,
        MediaQuery.of(context).viewInsets.bottom + 22,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (!widget.dialog) ...<Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.outline.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
            ],
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.category == null
                        ? 'Nova categoria'
                        : 'Editar categoria',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                if (widget.dialog)
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Fechar',
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: _sticker.isEmpty
                      ? Icon(
                          kIconsByCodePoint[_icon] ?? Icons.help_outline,
                          color: accent,
                          size: 28,
                        )
                      : Text(_sticker, style: const TextStyle(fontSize: 28)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Nome'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Tipo', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<CategoryKind>(
              segments: const <ButtonSegment<CategoryKind>>[
                ButtonSegment<CategoryKind>(
                    value: CategoryKind.expense, label: Text('Despesa')),
                ButtonSegment<CategoryKind>(
                    value: CategoryKind.income, label: Text('Receita')),
                ButtonSegment<CategoryKind>(
                    value: CategoryKind.both, label: Text('Ambas')),
              ],
              selected: <CategoryKind>{_kind},
              onSelectionChanged: (Set<CategoryKind> v) =>
                  setState(() => _kind = v.first),
            ),
            const SizedBox(height: 18),
            Text('Figurinha', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Escolha uma figurinha para identificar a categoria. Toque na selecionada para voltar ao ícone.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kCategoryStickers.map((String emoji) {
                final bool selected = emoji == _sticker;
                return Tooltip(
                  message: selected ? 'Remover figurinha' : 'Figurinha $emoji',
                  child: GestureDetector(
                    onTap: () => setState(
                      () => _sticker = selected ? '' : emoji,
                    ),
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.2)
                            : theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                        border: selected
                            ? Border.all(color: accent, width: 2)
                            : null,
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Text('Ícone', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Escolha um ícone (usado quando não há figurinha selecionada).',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kCategoryIconChoices.map((int code) {
                final bool selected = code == _icon && _sticker.isEmpty;
                return Tooltip(
                  message: kCategoryIconLabels[code] ?? 'Ícone',
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _icon = code;
                      _sticker = '';
                    }),
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.2)
                            : theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                        border: selected
                            ? Border.all(color: accent, width: 2)
                            : null,
                      ),
                      child: Icon(
                        kIconsByCodePoint[code] ?? Icons.help_outline,
                        color: selected
                            ? accent
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Text('Cor', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'A cor escolhida define a fatia desta categoria no gráfico de pizza em Relatórios.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: kPaletteHex.map((String hex) {
                final bool selected = hex == _colorHex;
                return GestureDetector(
                  onTap: () => setState(() => _colorHex = hex),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colorFromHex(hex),
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(
                              color: theme.colorScheme.onSurface, width: 3)
                          : null,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                if (widget.category != null) ...<Widget>[
                  IconButton.filledTonal(
                    onPressed: () { _delete(); },
                    icon: const Icon(Icons.delete_outline),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: () { _save(); },
                    child: const Text('Salvar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
