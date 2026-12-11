import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import '../../core/theme/app_colors.dart';
import '../widgets/design_system.dart';
import '../widgets/studio_brand.dart';
import '../widgets/studio_contacts.dart';

/// UC01 (fechado) — "conta bloqueada no próximo login" quando a
/// mensalidade do mês atual está `overdue` (ver
/// `isBlockedForOverduePaymentProvider`). Mostrado pelo `AuthGate` em
/// vez do `HomeScreen`, mesma cópia do mockup ("Login — exceções"):
/// título "Conta inativa", corpo "Mensalidade em atraso. Contacta o
/// estúdio para reativar o acesso."
///
/// Sem fluxo de auto-resolução — a decisão é sempre do Gestor
/// (`ManagePaymentsScreen`), nunca do próprio Aluno; o único botão aqui
/// é "Sair", para não deixar a pessoa presa numa sessão sem nada para
/// fazer.
class AccountBlockedScreen extends ConsumerWidget {
  /// Mensalidade em atraso.
  const AccountBlockedScreen({super.key}) : _deactivated = false;

  /// Alguém da equipa a quem o Gestor desligou a conta.
  const AccountBlockedScreen.deactivated({super.key}) : _deactivated = true;

  final bool _deactivated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      // `mainAxisSize: min` faz a coluna caber no que tem — mas se o
      // que ela tem for mais alto do que o ecrã, continua a estourar.
      // Com o texto a 2.0× faltavam 254 px, e o que ficava de fora era
      // a explicação de como desbloquear a conta: exatamente a
      // informação que traz alguém a este ecrã.
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const StudioBrand(),
                    const SizedBox(height: 26),
                    // O mockup mostra isto como o banner de aviso, com
                    // título e corpo dentro do mesmo bloco — não como um
                    // ícone gigante centrado.
                    AppBanner(
                      icon: Icons.lock_outline,
                      title:
                          _deactivated ? 'Conta desativada' : 'Conta inativa',
                      text: _deactivated
                          ? 'Já não tens acesso à app com esta conta.'
                          : 'Mensalidade em atraso. Contacta o estúdio para '
                              'reativar o acesso.',
                    ),
                    const SizedBox(height: 20),
                    // Sem passos que o Aluno possa dar sozinho, o mínimo é
                    // dizer-lhe o que acontece a seguir — senão o ecrã é só
                    // uma porta fechada.
                    Text(
                      _deactivated
                          ? 'Se achas que é um engano, fala com o estúdio. Só '
                              'um gestor a pode voltar a ativar.'
                          : 'Assim que o estúdio registar o pagamento, o '
                              'acesso volta a abrir sozinho no próximo login.',
                      style: const TextStyle(
                        color: AppColors.mute,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const StudioContactButtons(),
                    TextButton(
                      onPressed: () =>
                          ref.read(authRepositoryProvider).signOut(),
                      child: const Text('Sair'),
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
}
