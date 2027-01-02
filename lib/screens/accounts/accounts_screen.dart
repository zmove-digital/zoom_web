import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/id_generator.dart';
import '../../data/models/account.dart';
import '../../data/models/category.dart';
import '../../state/finance_controller.dart';
import '../../state/settings_controller.dart';
import '../../web/desktop/desktop_theme.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/empty_state.dart';
import 'account_transfer_screen.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final FinanceController finance = context.watch<FinanceController>();
    final SettingsController settings = context.watch<SettingsController>();
    final ThemeData theme = Theme.of(context);
    final String sym = settings.currencySymbol;
    final bool isDesktop = DesktopPalette.isDesktopShell(context);
    final DesktopPaletteData p = DesktopPalette.of(context);

    Widget body;
    if (finance.accounts.isEmpty) {
      body = EmptyState(
        icon: Icons.account_balance_wallet_outlined,
        title: 'Nenhuma conta ainda',
        message:
            'Crie contas como Carteira, Banco ou Poupança e acompanhe o saldo de cada uma.',
        action: Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: <Widget>[
            FilledButton.icon(
              onPressed: () => _openEditor(context, null),
              icon: const Icon(Icons.add),
              label: const Text('Criar conta'),
            ),
            OutlinedButton.icon(
              onPressed: () => _restoreDefaults(context),
              icon: const Icon(Icons.restore_rounded),
              label: const Text('Restaurar contas padrão'),
            ),
          ],
        ),
      );
    } else if (isDesktop) {
      body = LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double w = constraints.maxWidth;
          final int columns = w >= 1100 ? 3 : w >= 700 ? 2 : 1;
          return CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _totalCard(context, finance, sym, theme, true),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: <Widget>[
                          OutlinedButton.icon(
                            onPressed: finance.accounts.length < 2
                                ? null
                                : () => _openTransfer(context),
                            icon: const Icon(Icons.swap_horiz_rounded),
                            label: const Text('Transferir entre contas'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.text,
                              side: BorderSide(color: p.border),
                              backgroundColor: p.card,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _restoreDefaults(context),
                            icon: const Icon(Icons.restore_rounded),
                            label: const Text('Restaurar contas padrão'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.text,
                              side: BorderSide(color: p.border),
                              backgroundColor: p.card,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    mainAxisExtent: 154,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (BuildContext context, int index) {
                      final Account a = finance.accounts[index];
                      return _accountCard(
                        context,
                        finance,
                        a,
                        sym,
                        theme,
                        true,
                        () => _openEditor(context, a),
                      );
                    },
                    childCount: finance.accounts.length,
                  ),
                ),
              ),
            ],
          );
        },
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: <Widget>[
          _totalCard(context, finance, sym, theme, false),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: finance.accounts.length < 2
                    ? null
                    : () => _openTransfer(context),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Transferir entre contas'),
              ),
              OutlinedButton.icon(
                onPressed: () => _restoreDefaults(context),
                icon: const Icon(Icons.restore_rounded),
                label: const Text('Restaurar contas padrão'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...finance.accounts.map(
            (Account a) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _accountCard(
                context,
                finance,
                a,
                sym,
                theme,
                false,
                () => _openEditor(context, a),
              ),
            ),
          ),
        ],
      );
    }

    return AppScaffold(
      title: 'Contas',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Nova conta'),
        backgroundColor: isDesktop ? DesktopPalette.purple : null,
        foregroundColor: isDesktop ? Colors.white : null,
      ),
      body: body,
    );
  }

  Future<void> _restoreDefaults(BuildContext context) async {
    final FinanceController finance = context.read<FinanceController>();
    final int added = await finance.restoreDefaultAccounts();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'As contas padrão já estão na sua lista.'
              : added == 1
                  ? '1 conta padrão adicionada.'
                  : '$added contas padrão adicionadas.',
        ),
      ),
    );
  }

  Widget _totalCard(
    BuildContext context,
    FinanceController finance,
    String sym,
    ThemeData theme,
    bool isDesktop,
  ) {
    final DesktopPaletteData p = DesktopPalette.of(context);
    final double total = finance.totalBalance;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDesktop ? p.card : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDesktop
              ? DesktopPalette.purple.withValues(alpha: 0.32)
              : theme.colorScheme.outline.withValues(alpha: 0.18),
        ),
        boxShadow: isDesktop
            ? <BoxShadow>[
                BoxShadow(
                  color: DesktopPalette.purple.withValues(alpha: 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Row(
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
                  DesktopPalette.purple.withValues(alpha: 0.95),
                  DesktopPalette.blue.withValues(alpha: 0.55),
                ],
              ),
              boxShadow: isDesktop
                  ? <BoxShadow>[
                      BoxShadow(
                        color: DesktopPalette.purple.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: const Icon(
              Icons.account_balance_wallet_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Saldo total',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isDesktop
                        ? p.muted
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Money.format(total, '', symbol: sym),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: isDesktop
                          ? p.text
                          : theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountCard(
    BuildContext context,
    FinanceController finance,
    Account a,
    String sym,
    ThemeData theme,
    bool isDesktop,
    VoidCallback onTap,
  ) {
    final DesktopPaletteData p = DesktopPalette.of(context);
    final double balance = finance.accountBalance(a.id);
    final Color accent = a.color;
    final Color titleColor =
        isDesktop ? p.text : theme.colorScheme.onSurface;
    final Color subColor = isDesktop
        ? p.muted
        : theme.colorScheme.onSurfaceVariant;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            color: isDesktop ? p.card : theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDesktop
                  ? accent.withValues(alpha: 0.30)
                  : theme.colorScheme.outline.withValues(alpha: 0.18),
            ),
            boxShadow: isDesktop
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.08),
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
                      child: Icon(a.icon, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: titleColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: isDesktop ? p.muted : subColor,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  a.type.label,
                  style: theme.textTheme.bodySmall?.copyWith(color: subColor),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const Spacer(),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Money.format(balance, '', symbol: sym),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: balance < 0
                          ? (isDesktop ? DesktopPalette.red : theme.colorScheme.error)
                          : titleColor,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openEditor(BuildContext context, Account? account) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _AccountEditor(account: account),
    );
  }

  void _openTransfer(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AccountTransferScreen()),
    );
  }
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor({this.account});

  final Account? account;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late TextEditingController _name;
  late TextEditingController _initial;
  late TextEditingController _override;
  late AccountType _type;
  late String _colorHex;

  bool get _isEditing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final Account? a = widget.account;
    _name = TextEditingController(text: a?.name ?? '');
    _initial = TextEditingController(
      text:
          a == null || a.initialBalance == 0
              ? ''
              : a.initialBalance.toStringAsFixed(2).replaceAll('.', ','),
    );
    _override = TextEditingController(
      text:
          a == null || a.balanceOverride == null
              ? ''
              : a.balanceOverride!.toStringAsFixed(2).replaceAll('.', ','),
    );
    _type = a?.type ?? AccountType.checking;
    _colorHex = a?.colorHex ?? _type.defaultColorHex;
  }

  @override
  void dispose() {
    _name.dispose();
    _initial.dispose();
    _override.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final FinanceController finance = context.read<FinanceController>();
    final String name = _name.text.trim();
    final double initial = Money.round2(Money.parse(_initial.text));
    final double? override = _override.text.trim().isEmpty
        ? null
        : Money.round2(Money.parse(_override.text));
    if (name.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Informe o nome da conta')));
      return;
    }
    if (_isEditing) {
      await finance.updateAccount(
        widget.account!.copyWith(
          name: name,
          type: _type,
          initialBalance: initial,
          balanceOverride: override,
          colorHex: _colorHex,
        ),
      );
    } else {
      await finance.addAccount(
        Account(
          id: newId(),
          name: name,
          type: _type,
          initialBalance: initial,
          balanceOverride: override,
          colorHex: _colorHex,
        ),
      );
    }
    Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final FinanceController finance = context.read<FinanceController>();
    if (finance.accounts.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Você precisa de pelo menos uma conta')),
      );
      return;
    }
    final String fallback =
        finance.accounts
            .firstWhere((Account a) => a.id != widget.account!.id)
            .name;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder:
          (BuildContext context) => AlertDialog(
            title: const Text('Excluir conta?'),
            content: Text(
              'Os lançamentos e valores guardados desta conta serão movidos para "$fallback".',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Excluir'),
              ),
            ],
          ),
    );
    if (ok == true && mounted) {
      await finance.deleteAccount(widget.account!.id);
      Navigator.of(context).pop();
    }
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
              _isEditing ? 'Editar conta' : 'Nova conta',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nome da conta',
                prefixIcon: Icon(Icons.edit_outlined),
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Tipo de conta',
                prefixIcon: Icon(Icons.account_balance_wallet_outlined),
              ),
              items:
                  AccountType.values
                      .map(
                        (AccountType t) => DropdownMenuItem<AccountType>(
                          value: t,
                          child: Row(
                            children: <Widget>[
                              Icon(t.icon, size: 18),
                              const SizedBox(width: 8),
                              Text(t.label),
                            ],
                          ),
                        ),
                      )
                      .toList(),
              onChanged: (AccountType? v) {
                if (v == null) return;
                setState(() {
                  _type = v;
                  _colorHex = v.defaultColorHex;
                });
              },
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _initial,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Saldo inicial',
                prefixIcon: Icon(Icons.attach_money),
                helperText: 'Quanto já existe nesta conta hoje (opcional)',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _override,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Saldo atual (sobrescreve cálculo)',
                prefixIcon: Icon(Icons.edit_outlined),
                helperText: 'Força este valor como saldo atual, ignorando lançamentos (opcional)',
              ),
            ),
            const SizedBox(height: 18),
            Text('Cor', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children:
                  kPaletteHex.map((String hex) {
                    final bool selected = hex == _colorHex;
                    return GestureDetector(
                      onTap: () => setState(() => _colorHex = hex),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: colorFromHex(hex),
                          shape: BoxShape.circle,
                          border:
                              selected
                                  ? Border.all(
                                    color: theme.colorScheme.onSurface,
                                    width: 3,
                                  )
                                  : null,
                        ),
                      ),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                if (_isEditing)
                  IconButton.filledTonal(
                    onPressed: _confirmDelete,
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
