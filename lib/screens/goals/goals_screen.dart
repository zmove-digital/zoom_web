import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/id_generator.dart';
import '../../data/models/account.dart';
import '../../data/models/category.dart';
import '../../data/models/goal.dart';
import '../../state/finance_controller.dart';
import '../../state/settings_controller.dart';
import '../../web/desktop/desktop_theme.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/empty_state.dart';

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final FinanceController finance = context.watch<FinanceController>();
    final SettingsController settings = context.watch<SettingsController>();
    final String sym = settings.currencySymbol;
    final bool isDesktop = DesktopPalette.isDesktopShell(context);

    Widget body;
    if (finance.goals.isEmpty) {
      body = EmptyState(
        icon: Icons.flag_outlined,
        title: 'Nenhuma meta ainda',
        message:
            'Crie metas como "viagem", "celular novo" e acompanhe o progresso.',
        action: FilledButton.icon(
          onPressed: () => _openEditor(context, null),
          icon: const Icon(Icons.add),
          label: const Text('Criar meta'),
        ),
      );
    } else if (isDesktop) {
      body = LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double w = constraints.maxWidth;
          final int columns = w >= 1100 ? 3 : w >= 700 ? 2 : 1;
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              mainAxisExtent: 232,
            ),
            itemCount: finance.goals.length,
            itemBuilder: (BuildContext context, int index) {
              final Goal g = finance.goals[index];
              return _GoalCard(
                goal: g,
                sym: sym,
                isDesktop: true,
                onEdit: () => _openEditor(context, g),
                onContribute: () => _contribute(context, g, sym),
              );
            },
          );
        },
      );
    } else {
      body = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        itemCount: finance.goals.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (BuildContext context, int index) {
          final Goal g = finance.goals[index];
          return _GoalCard(
            goal: g,
            sym: sym,
            isDesktop: false,
            onEdit: () => _openEditor(context, g),
            onContribute: () => _contribute(context, g, sym),
          );
        },
      );
    }

    return AppScaffold(
      title: 'Metas',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Nova meta'),
        backgroundColor: isDesktop ? DesktopPalette.purple : null,
        foregroundColor: isDesktop ? Colors.white : null,
      ),
      body: body,
    );
  }

  Future<void> _contribute(
      BuildContext context, Goal goal, String sym) async {
    final FinanceController finance = context.read<FinanceController>();
    final List<Account> accounts = finance.accounts;
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Crie uma conta primeiro')),
      );
      return;
    }
    final (double, String)? result =
        await showDialog<(double, String)>(
      context: context,
      builder: (_) => _ContributeDialog(
        goal: goal,
        accounts: accounts,
        sym: sym,
      ),
    );
    if (result != null && result.$1 > 0 && context.mounted) {
      await finance.contributeToGoal(goal.id, result.$2, result.$1);
    }
  }

  void _openEditor(BuildContext context, Goal? goal) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _GoalEditor(goal: goal),
    );
  }
}

class _ContributeDialog extends StatefulWidget {
  const _ContributeDialog({
    required this.goal,
    required this.accounts,
    required this.sym,
  });

  final Goal goal;
  final List<Account> accounts;
  final String sym;

  @override
  State<_ContributeDialog> createState() => _ContributeDialogState();
}

class _ContributeDialogState extends State<_ContributeDialog> {
  final TextEditingController _amount = TextEditingController();
  late String _accountId = widget.accounts.first.id;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Guardar em "${widget.goal.name}"',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _amount,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Valor',
                    prefixText: widget.sym,
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _accountId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Conta de origem',
                    prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                  ),
                  items: widget.accounts
                      .map(
                        (Account a) => DropdownMenuItem<String>(
                          value: a.id,
                          child: Row(
                            children: <Widget>[
                              Icon(a.icon, size: 18, color: a.color),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(a.name,
                                    overflow: TextOverflow.ellipsis),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (String? v) {
                    if (v != null) setState(() => _accountId = v);
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(
                        (Money.parse(_amount.text), _accountId),
                      ),
                      child: const Text('Guardar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({this.goal});

  final Goal? goal;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  late TextEditingController _name;
  late TextEditingController _target;
  late String _colorHex;
  late int _icon;
  DateTime? _deadline;

  @override
  void initState() {
    super.initState();
    final Goal? g = widget.goal;
    _name = TextEditingController(text: g?.name ?? '');
    _target = TextEditingController(
      text: g == null ? '' : g.targetAmount.toStringAsFixed(2).replaceAll('.', ','),
    );
    _colorHex = g?.colorHex ?? kPaletteHex[2];
    _icon = g?.iconCodePoint ?? kCategoryIconChoices.first;
    _deadline = g?.deadline;
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _deadline ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime.now(),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _deadline = picked);
  }

  Future<void> _save() async {
    final FinanceController finance = context.read<FinanceController>();
    final String name = _name.text.trim();
    final double target = Money.round2(Money.parse(_target.text));
    if (name.isEmpty || target <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preencha nome e valor da meta')),
      );
      return;
    }
    if (widget.goal == null) {
      await finance.addGoal(
        Goal(
          id: newId(),
          name: name,
          targetAmount: target,
          deadline: _deadline,
          colorHex: _colorHex,
          iconCodePoint: _icon,
        ),
      );
    } else {
      await finance.updateGoal(
        widget.goal!.copyWith(
          name: name,
          targetAmount: target,
          deadline: _deadline,
          colorHex: _colorHex,
          iconCodePoint: _icon,
        ),
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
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
            Text(
              widget.goal == null ? 'Nova meta' : 'Editar meta',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nome da meta'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _target,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Valor alvo'),
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                    color: theme.colorScheme.outline.withValues(alpha: 0.3)),
              ),
              leading: const Icon(Icons.event_outlined),
              title: const Text('Prazo'),
              subtitle: Text(_deadline == null
                  ? 'Sem prazo'
                  : DateHelpers.full.format(_deadline!)),
              trailing: _deadline == null
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _deadline = null),
                    ),
              onTap: _pickDeadline,
            ),
            const SizedBox(height: 18),
            Text('Cor', style: theme.textTheme.titleSmall),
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
                if (widget.goal != null)
                  IconButton.filledTonal(
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      await context.read<FinanceController>().deleteGoal(
                        widget.goal!.id,
                      );
                      if (mounted) navigator.pop();
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () { _save(); },
                    child: const Text('Salvar'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.goal,
    required this.sym,
    required this.isDesktop,
    required this.onEdit,
    required this.onContribute,
  });

  final Goal goal;
  final String sym;
  final bool isDesktop;
  final VoidCallback onEdit;
  final VoidCallback onContribute;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DesktopPaletteData p = DesktopPalette.of(context);
    final Color accent = colorFromHex(goal.colorHex);
    final Color bg = isDesktop ? p.card : theme.colorScheme.surface;
    final Color border = isDesktop
        ? accent.withValues(alpha: 0.32)
        : theme.colorScheme.outline.withValues(alpha: 0.18);
    final Color titleColor =
        isDesktop ? p.text : theme.colorScheme.onSurface;
    final Color subColor = isDesktop
        ? p.muted
        : theme.colorScheme.onSurfaceVariant;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        boxShadow: isDesktop
            ? <BoxShadow>[
                BoxShadow(
                  color: accent.withValues(alpha: 0.09),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        accent.withValues(alpha: 0.95),
                        accent.withValues(alpha: 0.35),
                      ],
                    ),
                    boxShadow: isDesktop
                        ? <BoxShadow>[
                            BoxShadow(
                              color: accent.withValues(alpha: 0.30),
                              blurRadius: 12,
                              offset: const Offset(0, 5),
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    kIconsByCodePoint[goal.iconCodePoint] ?? Icons.flag,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    goal.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: titleColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.edit_outlined,
                    color: isDesktop ? p.muted : null,
                  ),
                  onPressed: onEdit,
                  splashRadius: 20,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${Money.format(goal.savedAmount, '', symbol: sym)} de ${Money.format(goal.targetAmount, '', symbol: sym)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: subColor,
              ),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: goal.progress.toDouble(),
                minHeight: 10,
                color: accent,
                backgroundColor: isDesktop
                    ? p.sidebar
                    : theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    '${(goal.progress * 100).toStringAsFixed(0)}%',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isDesktop ? accent : titleColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    goal.deadline != null
                        ? 'até ${DateHelpers.full.format(goal.deadline!)}'
                        : '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: subColor,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onContribute,
                icon: const Icon(Icons.add),
                label: const Text('Guardar'),
                style: isDesktop
                    ? OutlinedButton.styleFrom(
                        foregroundColor: p.text,
                        side: BorderSide(
                          color: accent.withValues(alpha: 0.45),
                        ),
                        backgroundColor: accent.withValues(alpha: 0.08),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
