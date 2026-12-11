import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/firebase_error_text.dart';
import '../../repositories/auth_repository.dart';
import '../widgets/design_system.dart';
import '../widgets/studio_brand.dart';

/// UC01-A — pedir o link para escolher uma password nova.
///
/// O link vai para o email da ficha (aluno) ou do login (staff). Sem email
/// não há para onde o mandar, e dizê-lo é melhor do que deixar a pessoa à
/// espera.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialIdentifier = ''});

  final String initialIdentifier;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _identifierController =
      TextEditingController(text: widget.initialIdentifier);

  bool _isSubmitting = false;
  String? _errorMessage;

  /// Para quem seguiu o link. Enquanto for nulo, mostra-se o formulário.
  String? _sentTo;

  @override
  void dispose() {
    _identifierController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    final identifier = _identifierController.text.trim();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendPasswordReset(identifier);
      if (!mounted) return;
      setState(() => _sentTo = identifier);
    } on NoPasswordResetEmailException {
      if (!mounted) return;
      // Sem `await`: o botão não pode ficar a rodar por trás do diálogo.
      unawaited(showDialog<void>(
        context: context,
        builder: (_) => _NoResetEmailDialog(
          reason: identifier.contains('@')
              ? 'Não há nenhuma conta associada a $identifier, por isso não '
                  'foi enviado nenhum email.'
              : 'Não há um email associado ao nº de sócio $identifier, por '
                  'isso não temos para onde enviar a recuperação.',
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      // Sem tradução, isto mostrava `[firebase_auth/invalid-email] …` a
      // quem só quer recuperar a password.
      setState(() => _errorMessage = describeFirebaseError(e) ??
          'Não foi possível enviar o email. Tenta outra vez, ou contacta o '
              'estúdio.');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const StudioBrand(),
                    const SizedBox(height: 26),
                    if (_sentTo == null) ..._form() else ..._sent(_sentTo!),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _form() => [
        _title('RECUPERAR\nA PASSWORD'),
        const SizedBox(height: 9),
        _body('Escreve o teu nº de sócio ou email. Enviamos um link para '
            'escolheres uma password nova.'),
        const SizedBox(height: 28),
        Form(
          key: _formKey,
          child: TextFormField(
            controller: _identifierController,
            autofocus: widget.initialIdentifier.isEmpty,
            decoration:
                const InputDecoration(labelText: 'Nº de sócio ou email'),
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.send,
            validator: (value) => (value == null || value.trim().isEmpty)
                ? 'Introduz o teu nº de sócio ou email'
                : null,
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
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
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Enviar link'),
        ),
      ];

  // Fica no ecrã em vez de uma mensagem que desaparece: quem vai ao email
  // e volta tem de reencontrar o que fazer, e o spam é mesmo onde muitas
  // destas mensagens vão parar.
  List<Widget> _sent(String identifier) => [
        _title('VÊ O TEU\nEMAIL'),
        const SizedBox(height: 9),
        _body('Enviámos um link para '
            '${identifier.contains('@') ? identifier : 'o email da tua ficha'}. '
            'Abre-o e escolhe a password nova.'),
        const SizedBox(height: 20),
        const AppBanner(
          text: 'Não chegou? Procura na pasta de spam ou lixo e marca a '
              'mensagem como "não é spam".',
          tone: PillTone.warn,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Voltar ao login'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => setState(() => _sentTo = null),
          child: const Text('Enviar outra vez'),
        ),
      ];

  Widget _title(String text) =>
      Text(text, style: AppTheme.display(fontSize: 30, height: 1.15));

  Widget _body(String text) => Text(
        text,
        style: const TextStyle(
          color: AppColors.mute,
          fontSize: 13,
          height: 1.4,
        ),
      );
}

/// "Não há para onde enviar" — e com quem falar, já que é essa a saída.
class _NoResetEmailDialog extends ConsumerWidget {
  const _NoResetEmailDialog({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Os contactos são um extra: se não chegarem (sem rede, ou o estúdio
    // não os preencheu), a frase continua completa sem eles.
    final info = ref.watch(studioInfoProvider).valueOrNull;
    final contacts = [
      if (info != null && info.phone.trim().isNotEmpty) info.phone.trim(),
      if (info != null && info.email.trim().isNotEmpty) info.email.trim(),
    ];

    return AlertDialog(
      title: const Text('Contacta o estúdio'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reason, style: const TextStyle(height: 1.45)),
            const SizedBox(height: 12),
            const Text(
              'Fala com o estúdio: dão-te uma password nova na hora.',
              style: TextStyle(height: 1.45),
            ),
            for (final contact in contacts) ...[
              const SizedBox(height: 8),
              SelectableText(
                contact,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Ok'),
        ),
      ],
    );
  }
}
