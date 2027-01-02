import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'web_entitlement_controller.dart';
import 'web_subscription_dialog.dart';

/// Paywall do ZOOM Web: assinatura mensal de R$ 9,90 com renovação automática
/// (Mercado Pago) ou pagamento manual via PIX.
/// O PIX usa a Edge Function `create-pix-payment` e a assinatura automática usa
/// `create-subscription`. Um polling verifica a confirmação real do pagamento.
class WebPaywallScreen extends StatefulWidget {
  const WebPaywallScreen({super.key});

  @override
  State<WebPaywallScreen> createState() => _WebPaywallScreenState();
}

class _WebPaywallScreenState extends State<WebPaywallScreen> {
  Timer? _pollTimer;
  bool _copied = false;
  bool _pollInFlight = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _startPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (
      Timer timer,
    ) async {
      if (!mounted || _pollInFlight) return;
      _pollInFlight = true;
      try {
        final WebEntitlementController controller =
            context.read<WebEntitlementController>();
        final bool ok = await controller.pollPayment();
        if (ok && mounted) timer.cancel();
      } finally {
        _pollInFlight = false;
      }
    });
  }

  Future<void> _startAutomaticSubscription() async {
    setState(() => _localError = null);
    await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const AutomaticSubscriptionDialog(),
    );
    if (!mounted) return;
    _startPolling();
    await context.read<WebEntitlementController>().pollPayment();
  }

  Future<void> _generatePix() async {
    setState(() => _localError = null);
    final WebEntitlementController controller =
        context.read<WebEntitlementController>();
    final PixPayment? pix = await controller.generatePix();
    if (!mounted) return;
    if (pix == null) {
      setState(() => _localError = controller.errorMessage);
      return;
    }
    _startPolling();
  }

  Future<void> _checkNow() async {
    setState(() => _localError = null);
    final WebEntitlementController controller =
        context.read<WebEntitlementController>();
    final bool ok = await controller.pollPayment();
    if (!mounted || ok) return;
    if (controller.errorMessage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pagamento ainda não confirmado. Você também pode aguardar: '
            'a tela verifica automaticamente a cada 10 segundos.',
          ),
        ),
      );
    }
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Código PIX copiado!')));
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WebEntitlementController controller =
        context.watch<WebEntitlementController>();
    final PixPayment? pix = controller.currentPix;
    final WebEntitlement? ent = controller.entitlement;

    return Scaffold(
      backgroundColor: const Color(0xFF080911),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              color: const Color(0xFF141622),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(
                  color: theme.colorScheme.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Icon(
                      Icons.lock_open_rounded,
                      size: 56,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Seu teste de 7 dias terminou',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Assine o ZOOM por R\$ 9,90/mês e continue no controle '
                      'das suas finanças. Escolha a renovação automática ou '
                      'pague por PIX quando quiser.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: <Widget>[
                          Text(
                            'R\$ 9,90',
                            style: theme.textTheme.displaySmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '/ mês',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._benefits(theme),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _startAutomaticSubscription,
                      icon: const Icon(Icons.autorenew),
                      label: const Text('Assinatura automática mensal'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Cobrança todo mês no cartão de crédito ou saldo do '
                      'Mercado Pago. Cancele quando quiser.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white60,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: Divider(color: Colors.white24),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'ou via PIX (30 dias)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white60,
                            ),
                          ),
                        ),
                        const Expanded(
                          child: Divider(color: Colors.white24),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (pix == null) ...<Widget>[
                      OutlinedButton.icon(
                        onPressed: controller.busy ? null : _generatePix,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                        ),
                        icon:
                            controller.busy
                                ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                                : const Icon(Icons.qr_code_2),
                        label: Text(
                          controller.busy
                              ? 'Gerando PIX...'
                              : 'Gerar PIX de R\$ 9,90',
                        ),
                      ),
                    ] else ...<Widget>[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child:
                            pix.qrCodeBase64.isNotEmpty
                                ? Image.memory(
                                  base64Decode(pix.qrCodeBase64),
                                  height: 200,
                                  errorBuilder:
                                      (_, __, ___) => const Icon(
                                        Icons.qr_code_2,
                                        size: 180,
                                        color: Colors.black,
                                      ),
                                )
                                : const Icon(
                                  Icons.qr_code_2,
                                  size: 180,
                                  color: Colors.black,
                                ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Escaneie o QR code no app do seu banco ou copie o código:',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => _copy(pix.copiaECola),
                        icon: Icon(_copied ? Icons.check : Icons.content_copy),
                        label: Text(
                          _copied ? 'Código copiado!' : 'Copiar código PIX',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Aguardando confirmação do pagamento...',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: controller.busy ? null : _generatePix,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Gerar novo PIX'),
                      ),
                      TextButton.icon(
                        onPressed: controller.busy ? null : _checkNow,
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Já paguei — verificar agora'),
                      ),
                    ],
                    if (_localError != null || controller.errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(
                          _localError ?? controller.errorMessage!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    if (ent != null)
                      Text(
                        'Status: ${ent.subscriptionStatus}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white54,
                        ),
                      ),
                    TextButton.icon(
                      onPressed:
                          () =>
                              context
                                  .read<WebEntitlementController>()
                                  .signOut(),
                      icon: const Icon(Icons.logout),
                      label: const Text('Sair da conta'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _benefits(ThemeData theme) => <Widget>[
    _benefit(Icons.check, 'Todos os recursos do ZOOM liberados'),
    _benefit(Icons.check, 'Seus dados sincronizados com segurança na nuvem'),
    _benefit(Icons.check, 'Backup criptografado'),
  ];

  Widget _benefit(IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: <Widget>[
        Icon(icon, size: 18, color: Colors.greenAccent),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 13,
            ),
          ),
        ),
      ],
    ),
  );
}
