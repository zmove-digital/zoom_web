import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/utils/external_browser.dart';
import 'web_entitlement_controller.dart';

/// Diálogo da assinatura mensal automática (R$ 9,90/mês, renovação automática)
/// no Mercado Pago.
///
/// Fluxo:
/// 1. Confirma o e-mail do Mercado Pago do comprador (evita recusa por e-mail
///    divergente na assinatura sem plano).
/// 2. Abre uma aba síncrona no clique (evita bloqueador de pop-ups) e chama a
///    Edge Function `create-subscription` para obter o `init_point`.
/// 3. Redireciona a aba para o checkout do Mercado Pago e faz polling a cada
///    10s via `pollPayment()` (que exige `isPurchased == true`).
/// 4. Fecha sozinho somente quando o pagamento for realmente confirmado.
class AutomaticSubscriptionDialog extends StatefulWidget {
  const AutomaticSubscriptionDialog({super.key});

  @override
  State<AutomaticSubscriptionDialog> createState() =>
      _AutomaticSubscriptionDialogState();
}

class _AutomaticSubscriptionDialogState
    extends State<AutomaticSubscriptionDialog> {
  late final TextEditingController _emailController;
  late final WebEntitlementController _web;
  Timer? _pollTimer;
  String? _initPoint;
  String? _localError;
  String? _infoMessage;
  bool _creating = false;
  bool _waiting = false;
  bool _checking = false;
  bool _paidHandled = false;

  @override
  void initState() {
    super.initState();
    _web = context.read<WebEntitlementController>();
    final String initialEmail = _web.user?.email ?? '';
    _emailController = TextEditingController(text: initialEmail);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _emailController.dispose();
    unawaited(_web.refresh(preserveStateOnError: true));
    super.dispose();
  }

  Future<void> _startSubscription() async {
    if (_creating) return;
    final String email = _emailController.text.trim();
    if (!email.contains('@')) {
      setState(() {
        _localError = 'Informe um e-mail válido para a conta do Mercado Pago.';
      });
      return;
    }

    // Abre a aba ANTES do await (gesto direto do usuário => sem pop-up blocker).
    final ExternalBrowserTab? tab = openExternalTabNow('about:blank');

    setState(() {
      _creating = true;
      _localError = null;
    });

    final WebEntitlementController web = _web;
    final String? initPoint =
        await web.createSubscriptionInitPoint(payerEmail: email);

    if (!mounted) {
      if (initPoint != null) {
        if (tab != null) {
          tab.redirect(initPoint);
        } else {
          openExternalUrl(initPoint);
        }
      } else {
        tab?.close();
      }
      return;
    }

    if (initPoint == null) {
      tab?.close();
      setState(() {
        _creating = false;
        _localError =
            web.errorMessage ?? 'Não foi possível iniciar a assinatura.';
      });
      return;
    }

    if (tab != null) {
      tab.redirect(initPoint);
    } else {
      openExternalUrl(initPoint);
    }

    setState(() {
      _initPoint = initPoint;
      _creating = false;
      _waiting = true;
    });
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (Timer timer) {
      unawaited(_checkPayment(silent: true));
    });
  }

  Future<void> _checkPayment({required bool silent}) async {
    if (!mounted || _paidHandled || _checking) return;
    setState(() {
      _checking = true;
      if (!silent) _infoMessage = null;
    });

    final WebEntitlementController web = _web;
    final bool paid = await web.pollPayment();

    if (!mounted || _paidHandled) return;
    setState(() => _checking = false);

    if (paid) {
      _paidHandled = true;
      _pollTimer?.cancel();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pagamento confirmado! Acesso liberado.')),
      );
      Navigator.of(context).pop(true);
      return;
    }

    if (!silent) {
      setState(() {
        _infoMessage = web.errorMessage ??
            'Pagamento ainda não confirmado. Se você acabou de concluir no '
                'Mercado Pago, aguarde alguns segundos: verificamos sozinhos '
                'a cada 10 segundos.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool dark = theme.brightness == Brightness.dark;
    final Color subtitleColor = dark ? Colors.white70 : Colors.black87;

    return AlertDialog(
      title: Row(
        children: <Widget>[
          Icon(Icons.autorenew, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Assinatura automática mensal'),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: !_waiting ? _buildEmailStep(theme, subtitleColor) : _buildWaitingStep(theme, subtitleColor),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
        if (!_waiting)
          FilledButton.icon(
            onPressed: _creating ? null : _startSubscription,
            icon: _creating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.open_in_new),
            label: Text(_creating ? 'Preparando...' : 'Ir para o Mercado Pago'),
          ),
      ],
    );
  }

  Widget _buildEmailStep(ThemeData theme, Color textColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'R\$ 9,90 por mês',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 12),
        _bullet(theme, 'Desconto automático a cada mês: você não precisa gerar nem pagar código manualmente.'),
        _bullet(theme, 'No Mercado Pago, a cobrança recorrente usa seu cartão de crédito ou saldo em conta do Mercado Pago.'),
        _bullet(theme, 'Cancele quando quiser direto na sua conta do Mercado Pago.'),
        const SizedBox(height: 16),
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          enabled: !_creating,
          decoration: const InputDecoration(
            labelText: 'E-mail da sua conta no Mercado Pago',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Importante: informe o e-mail que você usa para entrar no Mercado Pago. '
          'O Mercado Pago recusa a cobrança se o e-mail da conta de lá for diferente.',
          style: theme.textTheme.bodySmall?.copyWith(color: textColor),
        ),
        if (_localError != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            _localError!,
            style: const TextStyle(color: Colors.redAccent, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _buildWaitingStep(ThemeData theme, Color textColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Aguardando confirmação no Mercado Pago',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Abrimos o Mercado Pago em outra aba. Lá você escolhe o meio de '
          'pagamento (cartão de crédito ou saldo em conta) e confirma a '
          'assinatura de R\$ 9,90/mês.',
          style: theme.textTheme.bodyMedium?.copyWith(color: textColor),
        ),
        const SizedBox(height: 12),
        Text(
          'Assim que o pagamento for confirmado, esta janela fecha sozinha e '
          'seu acesso é liberado automaticamente.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Verificando automaticamente a cada 10 segundos...',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _checking ? null : () => _checkPayment(silent: false),
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: Text(_checking ? 'Verificando...' : 'Já concluí, verificar'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _initPoint == null
                    ? null
                    : () => openExternalUrl(_initPoint!),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Abrir Mercado Pago novamente'),
              ),
            ),
          ],
        ),
        if (_infoMessage != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            _infoMessage!,
            style: theme.textTheme.bodySmall?.copyWith(color: textColor),
          ),
        ],
      ],
    );
  }

  Widget _bullet(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.check_circle, size: 18, color: Colors.green.shade600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
