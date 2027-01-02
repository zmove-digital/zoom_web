import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../data/models/account.dart';
import '../../data/models/transaction.dart';
import '../../state/finance_controller.dart';
import '../../state/settings_controller.dart';
import '../../widgets/app_scaffold.dart';

class AccountTransferScreen extends StatefulWidget {
  const AccountTransferScreen({this.existing, super.key});

  final Transaction? existing;

  @override
  State<AccountTransferScreen> createState() => _AccountTransferScreenState();
}

class _AccountTransferScreenState extends State<AccountTransferScreen> {
  final TextEditingController _amount = TextEditingController();
  String? _fromAccountId;
  String? _toAccountId;
  late DateTime _date;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final Transaction? e = widget.existing;
    _date = e?.date ?? DateTime.now();
    _fromAccountId = e?.accountId;
    _toAccountId = e?.transferToAccountId;
    if (e != null) {
      _amount.text = e.amount.toStringAsFixed(2).replaceAll('.', ',');
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        );
      });
    }
  }

  Future<void> _save(FinanceController finance) async {
    final double amount = Money.round2(Money.parse(_amount.text));
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe um valor maior que zero')),
      );
      return;
    }
    final String? fromAccountId = _fromAccountId;
    final String? toAccountId = _toAccountId;
    if (fromAccountId == null ||
        toAccountId == null ||
        fromAccountId == toAccountId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escolha duas contas diferentes')),
      );
      return;
    }
    final bool ok = _isEditing
        ? await finance.updateTransfer(
            id: widget.existing!.id,
            fromAccountId: fromAccountId,
            toAccountId: toAccountId,
            amount: amount,
            date: _date,
          )
        : await finance.transferBetweenAccounts(
            fromAccountId: fromAccountId,
            toAccountId: toAccountId,
            amount: amount,
            date: _date,
          );
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar a transferência')),
      );
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _delete(FinanceController finance) async {
    final Transaction? existing = widget.existing;
    if (existing == null) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Excluir transferência?'),
        content: const Text(
          'Essa transferência será removida das contas de origem e destino. Essa ação não pode ser desfeita.',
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
    if (ok != true) return;
    await finance.deleteTransaction(existing.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final FinanceController finance = context.watch<FinanceController>();
    final String currencySymbol =
        context.watch<SettingsController>().currencySymbol;
    final ThemeData theme = Theme.of(context);
    final List<Account> accounts = finance.accounts;
    _fromAccountId ??= accounts.isNotEmpty ? accounts.first.id : null;
    _toAccountId ??= accounts.length > 1 ? accounts[1].id : null;

    return AppScaffold(
      title: _isEditing ? 'Editar transferência' : 'Transferir entre contas',
      actions: _isEditing
          ? <Widget>[
              IconButton(
                tooltip: 'Excluir',
                onPressed: () => _delete(finance),
                icon: const Icon(Icons.delete_outline),
              ),
            ]
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            _isEditing
                ? 'Corrija o valor, a data ou as contas desta transferência.'
                : 'Transfira um valor entre suas contas. O saldo total não muda.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            initialValue: _fromAccountId,
            decoration: const InputDecoration(
              labelText: 'De (origem)',
              prefixIcon: Icon(Icons.call_made_rounded),
            ),
            items: accounts
                .map(
                  (Account account) => DropdownMenuItem<String>(
                    value: account.id,
                    child: Text(account.name),
                  ),
                )
                .toList(),
            onChanged: (String? value) {
              setState(() {
                _fromAccountId = value;
                if (_toAccountId == value) {
                  final Account? other = accounts
                      .where((Account account) => account.id != value)
                      .cast<Account?>()
                      .firstOrNull;
                  _toAccountId = other?.id;
                }
              });
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _toAccountId,
            decoration: const InputDecoration(
              labelText: 'Para (destino)',
              prefixIcon: Icon(Icons.call_received_rounded),
            ),
            items: accounts
                .where((Account account) => account.id != _fromAccountId)
                .map(
                  (Account account) => DropdownMenuItem<String>(
                    value: account.id,
                    child: Text(account.name),
                  ),
                )
                .toList(),
            onChanged: (String? value) => setState(() => _toAccountId = value),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: InputDecoration(
              labelText: 'Valor',
              prefixText: currencySymbol,
              prefixIcon: const Icon(Icons.attach_money),
            ),
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: const Text('Data'),
            subtitle: Text(DateHelpers.full.format(_date)),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickDate,
          ),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: accounts.length < 2 ? null : () => _save(finance),
            icon: Icon(_isEditing ? Icons.save_outlined : Icons.swap_horiz_rounded),
            label: Text(_isEditing ? 'Salvar' : 'Transferir'),
          ),
        ],
      ),
    );
  }
}
