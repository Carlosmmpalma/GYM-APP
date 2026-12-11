import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../repositories/auth_repository.dart';
import '../widgets/design_system.dart';
import '../widgets/privacy_policy_link.dart';
import '../widgets/studio_brand.dart';
import 'forgot_password_screen.dart';

/// UC01 — login por nº de sócio + password (não email) para o Aluno,
/// tal como o mockup (nxt-studio-screens.html) mostra. Staff faz login
/// com o email real (ver assunção documentada em
/// firebase/functions/src/createStaff.ts) — desde a Fase 3, o MESMO
/// campo/ecrã aceita as duas coisas (ver
/// `firebase_auth_repository.dart`): quem digita um email entra como
/// staff, quem digita um número entra como Aluno. Continua a não haver
/// um ecrã de login separado para staff — deixou de ser necessário.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _memberNumberController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _memberNumberController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final tenantId = ref.read(tenantAppConfigProvider).tenantId;
      final useCase = ref.read(signInWithMemberNumberUseCaseProvider);
      await useCase(
        tenantId: tenantId,
        memberNumber: _memberNumberController.text,
        password: _passwordController.text,
      );
      // O `AuthGate` troca de ecrã sozinho quando o
      // `currentAppUserProvider` emitir — mas só troca o que está DEBAIXO
      // deste ecrã.
      //
      // Desde que a app passou a abrir na vitrina, este formulário é
      // EMPILHADO por cima do gate em vez de ser o conteúdo dele. Sem
      // esta linha, autenticar com sucesso deixava o utilizador a olhar
      // para o formulário preenchido: o gate já mostrava o ecrã
      // principal, por baixo, e ninguém tirava o login de cima. Ficava
      // com o aspeto exato de um login que não funcionou.
      //
      // `canPop` porque este ecrã também é usado sem estar empilhado
      // (fluxos antigos e testes) — aí não há nada para tirar.
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on InvalidCredentialsException catch (e) {
      setState(() => _errorMessage = e.toString());
    } on AccountDisabledException catch (e) {
      setState(() => _errorMessage = e.toString());
    } catch (e) {
      setState(() =>
          _errorMessage = 'Não foi possível iniciar sessão. Tenta novamente.');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // UC01-A — num ecrã próprio: ficar neste, com o campo da password à
  // frente, parecia pedir a password que a pessoa acabou de dizer que não
  // sabe. Leva o que já estiver escrito, para não se escrever duas vezes.
  void _forgotPassword() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ForgotPasswordScreen(
          initialIdentifier: _memberNumberController.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // O mockup abre com a marca em cima e o claim em
                      // Oswald itálico maiúsculas, não com um título
                      // Material centrado.
                      const StudioBrand(),
                      const SizedBox(height: 26),
                      Text(
                        'TREINA AO\nTEU RITMO',
                        style: AppTheme.display(fontSize: 30, height: 1.15),
                      ),
                      const SizedBox(height: 9),
                      const Text(
                        'Entra com o teu número de sócio para aceder ao '
                        'estúdio.',
                        style: TextStyle(
                          color: AppColors.mute,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _memberNumberController,
                        decoration: const InputDecoration(
                          labelText: 'Nº de sócio ou email',
                        ),
                        // Não restrito a números: staff entra com o email
                        // real neste mesmo campo (Fase 3) — ver
                        // firebase_auth_repository.dart.
                        keyboardType: TextInputType.text,
                        autofillHints: const [AutofillHints.username],
                        validator: (value) =>
                            (value == null || value.trim().isEmpty)
                                ? 'Introduz o teu nº de sócio ou email'
                                : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        decoration:
                            const InputDecoration(labelText: 'Password'),
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        validator: (value) => (value == null || value.isEmpty)
                            ? 'Introduz a tua password'
                            : null,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      // O erro vem ANTES do botão, como no mockup ("Login —
                      // exceções"): quem falha o login olha para o botão que
                      // acabou de premir, não para o fundo do ecrã. Mensagem
                      // genérica de propósito — nunca diz qual dos dois
                      // campos falhou.
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 16),
                        AppBanner(text: _errorMessage!, tone: PillTone.danger),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _isSubmitting ? null : _submit,
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Entrar'),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: _isSubmitting ? null : _forgotPassword,
                        child: const Text('Esqueci-me da password'),
                      ),
                      // Esta linha existe para responder à pergunta que o
                      // ecrã de login de uma app fechada levanta sempre — e
                      // que não tinha resposta em lado nenhum: não há
                      // registo, as contas são criadas pelo estúdio.
                      const Text(
                        'Sem conta? Só o estúdio pode criar o teu acesso.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.dim, fontSize: 12),
                      ),
                      // Também aqui, e não só na vitrina: este é o ecrã
                      // onde quem revê a app na App Store procura a
                      // política, e quem hesita antes de entrar não devia
                      // ter de voltar atrás para a ler.
                      const PrivacyPolicyLink(),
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
