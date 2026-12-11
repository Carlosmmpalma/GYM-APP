import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/firebase_error_text.dart';
import '../../application/providers/tenant_context_providers.dart';
import '../../domain/entities/app_user.dart';
import '../widgets/design_system.dart';
import '../widgets/studio_brand.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';

/// UC22 — "password inicial é temporária... obriga o utilizador a
/// definir uma password nova logo no primeiro login". O AuthGate só
/// mostra este ecrã quando `hasTemporaryPasswordProvider` é true —
/// nunca é uma opção, é obrigatório (sem botão de "saltar"/"agora não").
class ForcePasswordChangeScreen extends ConsumerStatefulWidget {
  const ForcePasswordChangeScreen({required this.user, super.key});

  final AppUser user;

  @override
  ConsumerState<ForcePasswordChangeScreen> createState() =>
      _ForcePasswordChangeScreenState();
}

class _ForcePasswordChangeScreenState
    extends ConsumerState<ForcePasswordChangeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final useCase = ref.read(completeTemporaryPasswordChangeUseCaseProvider);
      await useCase(
          user: widget.user, newPassword: _newPasswordController.text);
      // hasTemporaryPasswordProvider (autoDispose) é recalculado e o
      // AuthGate avança sozinho assim que a flag ficar false.
    } catch (e) {
      // O ecrã sai assim que a flag muda, e a resposta pode falhar depois.
      if (!mounted) return;
      setState(() => _errorMessage = userFacingError(e,
          fallback:
              'Não foi possível definir a nova password. Tenta outra vez.'));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Este é um formulário de password: o teclado está SEMPRE aberto
      // enquanto alguém o usa, e o teclado tira 291 dos 667 pontos de um
      // iPhone SE. Sem rolamento faltavam 52 px — e o que ficava de fora
      // era o botão de confirmar.
      //
      // É o primeiro ecrã de qualquer sócio novo, a seguir ao primeiro
      // login. Estar preso aqui é estar preso fora da app.
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const StudioBrand(),
                      const SizedBox(height: 26),
                      Text(
                        'ESCOLHE A TUA\nPASSWORD',
                        style: AppTheme.display(fontSize: 30, height: 1.15),
                      ),
                      const SizedBox(height: 9),
                      const Text(
                        'A password que o estúdio te deu é só para a primeira '
                        'vez. Escolhe uma tua, com pelo menos 8 caracteres.',
                        style: TextStyle(
                          color: AppColors.mute,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _newPasswordController,
                        decoration:
                            const InputDecoration(labelText: 'Nova password'),
                        obscureText: true,
                        validator: (value) =>
                            (value == null || value.length < 8)
                                ? 'Mínimo de 8 caracteres'
                                : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _confirmPasswordController,
                        decoration: const InputDecoration(
                            labelText: 'Escreve-a outra vez'),
                        obscureText: true,
                        validator: (value) =>
                            value != _newPasswordController.text
                                ? 'As passwords não coincidem'
                                : null,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _isSubmitting ? null : _submit,
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Guardar e continuar'),
                      ),
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 16),
                        AppBanner(text: _errorMessage!, tone: PillTone.danger),
                      ],
                      const SizedBox(height: 6),
                      // Quem entrou com o número de outra pessoa ficava aqui
                      // preso: o único botão era mudar-lhe a password.
                      TextButton(
                        onPressed: _isSubmitting
                            ? null
                            : () => ref.read(authRepositoryProvider).signOut(),
                        child: const Text('Entrar com outra conta'),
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
