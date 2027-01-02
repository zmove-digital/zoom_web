import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../services/entitlement_service.dart';
import '../../services/notification_service.dart';
import '../../state/finance_controller.dart';
import '../../state/settings_controller.dart';
import '../../web/desktop/desktop_theme.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  int _page = 0;
  String _currency = 'BRL';

  @override
  void dispose() {
    _controller.dispose();
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < 2) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    final SettingsController settings = context.read<SettingsController>();
    final FinanceController finance = context.read<FinanceController>();
    final NotificationService notifications =
        context.read<NotificationService>();
    final EntitlementService entitlement = context.read<EntitlementService>();
    await notifications.requestPermissions();
    if (!mounted) return;
    // Primeira utilização: cria apenas categorias e contas iniciais, nenhum
    // lançamento ou dado de exemplo. Depois disso a lista é 100% do usuário.
    await finance.seedInitialDefaults();
    await settings.completeOnboarding(
      name: _name.text,
      currencyCode: _currency,
      backupEmail: _email.text,
    );
    // O contador dos 7 dias começa no primeiro uso, sem depender de internet.
    entitlement.startTrial();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      backgroundColor: DesktopPalette.background,
      body: Stack(
        children: <Widget>[
          const _OnboardingBackdrop(),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                      child: _StepIndicator(current: _page, total: 3),
                    ),
                    Expanded(
                      child: PageView(
                        controller: _controller,
                        onPageChanged: (int i) => setState(() => _page = i),
                        children: <Widget>[
                          _welcome(theme),
                          _profile(theme),
                          _backup(theme),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      child: SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: FilledButton(
                          onPressed: _next,
                          style: FilledButton.styleFrom(
                            backgroundColor: DesktopPalette.purple,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: Text(_page == 2 ? 'Começar' : 'Continuar'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _welcome(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  DesktopPalette.purple,
                  DesktopPalette.blue,
                  DesktopPalette.turquoise,
                ],
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: DesktopPalette.purple.withValues(alpha: 0.45),
                  blurRadius: 36,
                  spreadRadius: 2,
                ),
                BoxShadow(
                  color: DesktopPalette.blue.withValues(alpha: 0.25),
                  blurRadius: 60,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(
                color: Color(0xFF151822),
                shape: BoxShape.circle,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image.asset(
                  'assets/branding/logo.png',
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          Text(
            'Bem-vindo ao ${AppInfo.appName}',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: DesktopPalette.text,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            AppInfo.tagline,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: DesktopPalette.turquoise,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Controle suas receitas e despesas, organize categorias, veja relatórios, escreva na sua agenda pessoal e deixe tudo com a sua cara.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: DesktopPalette.muted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _profile(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SizedBox(height: 24),
          Text(
            'Como podemos te chamar?',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: DesktopPalette.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Personalize sua experiência no ZOOM.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: DesktopPalette.muted,
            ),
          ),
          const SizedBox(height: 24),
          _OnboardingCard(
            icon: Icons.person_outline_rounded,
            accent: DesktopPalette.purple,
            title: 'Seu nome',
            subtitle: 'Como você quer ser chamado no app',
            child: TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: const TextStyle(color: DesktopPalette.text),
              decoration: _inputDecoration(
                hint: 'Digite seu nome',
                icon: Icons.badge_outlined,
              ),
            ),
          ),
          const SizedBox(height: 16),
          _OnboardingCard(
            icon: Icons.paid_outlined,
            accent: DesktopPalette.turquoise,
            title: 'Moeda',
            subtitle: 'Escolha a moeda usada nos seus lançamentos',
            child: DropdownButtonFormField<String>(
              initialValue: _currency,
              dropdownColor: DesktopPalette.card,
              iconEnabledColor: DesktopPalette.turquoise,
              style: const TextStyle(
                color: DesktopPalette.text,
                fontSize: 15,
              ),
              decoration: _inputDecoration(
                hint: 'Selecione a moeda',
                icon: Icons.attach_money_rounded,
              ),
              items: kCurrencyOptions
                  .map(
                    (String c) => DropdownMenuItem<String>(
                      value: c,
                      child: Text('$c (${kCurrencySymbols[c]})'),
                    ),
                  )
                  .toList(),
              onChanged: (String? v) => setState(() => _currency = v ?? 'BRL'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _backup(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SizedBox(height: 24),
          Text(
            'Backup dos seus dados',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: DesktopPalette.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Mantenha seus dados seguros e sob seu controle.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: DesktopPalette.muted,
            ),
          ),
          const SizedBox(height: 24),
          _OnboardingCard(
            icon: Icons.shield_outlined,
            accent: DesktopPalette.blue,
            title: 'Proteção dos dados',
            subtitle: kIsWeb
                ? 'Seus dados ficam salvos na nuvem, na sua conta. Você também pode gerar um arquivo de backup JSON quando quiser.'
                : 'Seus dados ficam só no seu aparelho. Para não perdê-los, você pode gerar um arquivo de backup e enviar para o seu e-mail quando quiser.',
            child: kIsWeb
                ? null
                : TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    style: const TextStyle(color: DesktopPalette.text),
                    decoration: _inputDecoration(
                      hint: 'E-mail para backup (opcional)',
                      icon: Icons.mail_outline_rounded,
                    ),
                  ),
          ),
          if (!kIsWeb) ...<Widget>[
            const SizedBox(height: 16),
            const _OnboardingCard(
              icon: Icons.notifications_active_outlined,
              accent: DesktopPalette.orange,
              title: 'Lembretes e alarmes',
              subtitle:
                  'Vamos pedir permissão para enviar lembretes e alarmes. Você pode mudar isso depois nas configurações.',
            ),
          ],
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: DesktopPalette.muted),
      prefixIcon: Icon(icon, color: DesktopPalette.muted),
      filled: true,
      fillColor: DesktopPalette.sidebar,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: DesktopPalette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: DesktopPalette.purple, width: 1.4),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: DesktopPalette.border),
      ),
    );
  }
}

class _OnboardingBackdrop extends StatelessWidget {
  const _OnboardingBackdrop();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned(
          top: -120,
          left: -80,
          child: _GlowOrb(
            color: DesktopPalette.purple.withValues(alpha: 0.35),
            size: 280,
          ),
        ),
        Positioned(
          top: 140,
          right: -100,
          child: _GlowOrb(
            color: DesktopPalette.blue.withValues(alpha: 0.22),
            size: 260,
          ),
        ),
        Positioned(
          bottom: -60,
          left: 40,
          child: _GlowOrb(
            color: DesktopPalette.turquoise.withValues(alpha: 0.18),
            size: 220,
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0xFF12131B),
                DesktopPalette.background,
                Color(0xFF0C0D13),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.current, required this.total});

  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List<Widget>.generate(total, (int i) {
        final bool active = i == current;
        final bool done = i < current;
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: EdgeInsets.only(right: i == total - 1 ? 0 : 8),
            height: 4,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: active || done
                  ? const LinearGradient(
                      colors: <Color>[
                        DesktopPalette.purple,
                        DesktopPalette.blue,
                        DesktopPalette.turquoise,
                      ],
                    )
                  : null,
              color: active || done ? null : DesktopPalette.border,
            ),
          ),
        );
      }),
    );
  }
}

class _OnboardingCard extends StatelessWidget {
  const _OnboardingCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    this.child,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: DesktopPalette.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.10),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        accent.withValues(alpha: 0.95),
                        accent.withValues(alpha: 0.45),
                      ],
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: accent.withValues(alpha: 0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: DesktopPalette.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: DesktopPalette.muted,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (child != null) ...<Widget>[
              const SizedBox(height: 16),
              child!,
            ],
          ],
        ),
      ),
    );
  }
}
