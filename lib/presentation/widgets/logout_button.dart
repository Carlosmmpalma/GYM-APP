import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import '../../domain/entities/app_user.dart';

/// Terminar sessão, no canto da AppBar, para qualquer papel.
///
/// Até aqui o `signOut` só existia em dois sítios de emergência — o
/// ecrã de conta bloqueada e o estado de erro do `AuthGate`. Em uso
/// normal não havia saída nenhuma: nem Gestor, nem Instrutor, nem
/// Aluno. Quem entrasse num telemóvel emprestado ficava lá.
///
/// É um widget partilhado e não três botões iguais porque são três
/// shells diferentes em `HomeScreen`, e a saída tem de estar sempre no
/// mesmo sítio — último da direita, em todos.
///
/// ## Porque pergunta antes
///
/// Um toque acidental no canto obrigava a ir buscar o número de sócio e a
/// password, que quase ninguém sabe de cor. O aviso diz à pessoa com que
/// é que volta a entrar — e a um aluno lembra que a password se recupera
/// sozinho. (Dizia o contrário, "só o estúdio a pode repor", o que deixou
/// de ser verdade quando a recuperação por email passou a existir.)
class LogoutButton extends ConsumerWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `watch` e não um `read` dentro do onPressed: um `read` de um
    // StreamProvider que ninguém observa devolve `AsyncLoading`, e o
    // aviso saía sempre na versão genérica. Na app funcionava por
    // acaso — o `HomeScreen` observa o mesmo provider — e um widget
    // que depende de outro estar subscrito parte no dia em que for
    // usado noutro sítio.
    final appUser = ref.watch(currentAppUserProvider).valueOrNull;

    return IconButton(
      tooltip: 'Terminar sessão',
      icon: const Icon(Icons.logout_outlined),
      onPressed: () => _confirmar(context, ref, appUser),
    );
  }

  Future<void> _confirmar(
    BuildContext context,
    WidgetRef ref,
    AppUser? appUser,
  ) async {
    // Staff entra por email e repõe a password sozinho; o aluno não.
    final precisaDoEstudio = appUser != null &&
        appUser.isMember &&
        !appUser.isManager &&
        !appUser.isInstructor;

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Terminar sessão?'),
        content: Text(
          precisaDoEstudio
              ? 'Para voltar a entrar precisas do teu número de sócio e da '
                  'password. Se não a souberes, toca em "Esqueci-me da '
                  'password" no ecrã de entrada.'
              : 'Para voltar a entrar precisas do teu email e password.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Ficar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Terminar sessão'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;

    // Sem navegação a seguir: o `AuthGate` observa o estado de
    // autenticação e troca para o login sozinho. Empurrar um ecrã
    // daqui dava dois caminhos para o mesmo sítio, e eles acabariam por
    // divergir.
    await ref.read(authRepositoryProvider).signOut();
  }
}
