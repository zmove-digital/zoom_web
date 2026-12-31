import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'web_entitlement_controller.dart';

/// Tela de login/cadastro do ZOOM Web (Supabase Auth).
/// Nenhum dado financeiro é enviado: serve apenas para autenticar e conferir
/// o trial de 7 dias / assinatura mensal via PIX.
class WebAuthScreen extends StatefulWidget {
  const WebAuthScreen({super.key});

  @override
  State<WebAuthScreen> createState() => _WebAuthScreenState();
}

class _WebAuthScreenState extends State<WebAuthScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _register = false;
  bool _obscure = true;
  bool _submitting = false;
  String? _message;
  bool _messageIsError = true;
  bool showedControllerError = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _message = null;
      _messageIsError = true;
    });
    final WebEntitlementController controller =
        context.read<WebEntitlementController>();
    final String? error = _register
        ? await controller.signUp(
            email: _email.text,
            password: _password.text,
          )
        : await controller.signIn(
            email: _email.text,
            password: _password.text,
          );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _message = error;
      _messageIsError = error != null;
    });
  }

  Future<void> _forgotPassword() async {
    final String initialEmail = _email.text.trim();
    final TextEditingController emailController =
        TextEditingController(text: initialEmail);
    final GlobalKey<FormState> formKey = GlobalKey<FormState>();
    String? localError;
    bool sending = false;

    final bool? sent = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocal) {
            return AlertDialog(
              backgroundColor: const Color(0xFF141622),
              title: const Text('Recuperar senha'),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Informe seu e-mail. Vamos enviar um link para você criar uma nova senha.',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      autofocus: true,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'E-mail',
                        prefixIcon: Icon(Icons.mail_outline),
                      ),
                      validator: (String? value) {
                        if (value == null || !value.contains('@')) {
                          return 'Informe um e-mail válido';
                        }
                        return null;
                      },
                    ),
                    if (localError != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        localError!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed:
                      sending ? null : () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: sending
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setLocal(() {
                            sending = true;
                            localError = null;
                          });
                          final String? error = await this
                              .context
                              .read<WebEntitlementController>()
                              .resetPassword(email: emailController.text);
                          if (!dialogContext.mounted) return;
                          if (error != null) {
                            setLocal(() {
                              sending = false;
                              localError = error;
                            });
                            return;
                          }
                          Navigator.of(dialogContext).pop(true);
                        },
                  child: sending
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Enviar link'),
                ),
              ],
            );
          },
        );
      },
    );

    emailController.dispose();
    if (!mounted || sent != true) return;
    setState(() {
      _messageIsError = false;
      _message =
          'Enviamos um link de recuperação para o seu e-mail. Abra o link para definir uma nova senha.';
    });
  }


  Future<void> _google() async {
    setState(() {
      _message = null;
      _messageIsError = true;
    });
    final String? error =
        await context.read<WebEntitlementController>().signInWithGoogle();
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _message = error;
        _messageIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final WebEntitlementController controller =
        context.watch<WebEntitlementController>();

    // Mostrar erro do controller (ex.: link de recuperação expirado) como
    // mensagem não-bloqueante; limpar ao interagir.
    final String? controllerError = controller.errorMessage;
    if (controllerError != null && !showedControllerError) {
      showedControllerError = true;
      _message = controllerError;
      _messageIsError = true;
    }
    // Limpar mensagem do controller ao digitar nos campos.
    void clearControllerError() {
      if (showedControllerError) {
        showedControllerError = false;
        controller.clearErrorMessage();
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFF080911),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Card(
              color: const Color(0xFF141622),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: colors.primary.withValues(alpha: 0.2)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Image.asset(
                        'assets/branding/logo.png',
                        height: 72,
                        errorBuilder:
                            (_, __, ___) => Text(
                              'Z',
                              style: TextStyle(
                                fontSize: 56,
                                fontWeight: FontWeight.w900,
                                color: colors.primary,
                              ),
                            ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '7 dias grátis para testar. Depois, R\$ 9,90/mês via PIX.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'E-mail',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                        validator: (String? value) {
                          if (value == null || !value.contains('@')) {
                            return 'Informe um e-mail válido';
                          }
                          return null;
                        },
                        onChanged: (_) => clearControllerError(),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _password,
                        obscureText: _obscure,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed:
                                () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (String? value) {
                          if (value == null || value.length < 6) {
                            return 'A senha deve ter pelo menos 6 caracteres';
                          }
                          return null;
                        },
                        onFieldSubmitted: (_) => _submit(),
                        onChanged: (_) => clearControllerError(),
                      ),
                      if (!_register)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _submitting ? null : _forgotPassword,
                            child: const Text('Esqueci minha senha!'),
                          ),
                        ),
                      if (_message != null) ...<Widget>[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: (_messageIsError ? Colors.red : Colors.green)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _message!,
                            style: TextStyle(
                              color: _messageIsError
                                  ? Colors.redAccent
                                  : Colors.greenAccent,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _submitting ? null : _submit,
                        child:
                            _submitting
                                ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                                : Text(_register ? 'Criar conta' : 'Entrar'),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _submitting ? null : _google,
                        icon: const Icon(Icons.g_mobiledata, size: 22),
                        label: const Text('Continuar com Google'),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () => setState(() => _register = !_register),
                        child: Text(
                          _register
                              ? 'Já tem conta? Entrar'
                              : 'Ainda não tem conta? Criar conta',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Seus dados ficam salvos com segurança na sua conta.\n'
                        'O login sincroniza seus dados e valida sua assinatura.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
