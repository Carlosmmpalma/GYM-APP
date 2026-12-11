import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import 'privacy_policy_link.dart';

/// Os botões para falar com o estúdio.
///
/// Havia ecrãs que acabavam em "contacta o estúdio" sem dizer como. Quem lá
/// chega está bloqueado, e é exatamente quem não tem mais nenhum sítio da
/// app onde ir procurar o número.
///
/// Não desenha nada enquanto os contactos não chegam, nem se o estúdio não
/// os preencheu em Gestão › Informação pública.
class StudioContactButtons extends ConsumerWidget {
  const StudioContactButtons({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(studioInfoProvider).valueOrNull;
    if (info == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (temValorReal(info.phone)) ...[
          FilledButton.icon(
            onPressed: () => abrirLigacaoExterna(
                context, 'tel:${info.phone.replaceAll(' ', '')}'),
            icon: const Icon(Icons.call_outlined, size: 18),
            label: Text('Ligar ${info.phone}'),
          ),
          const SizedBox(height: 8),
        ],
        if (temValorReal(info.email)) ...[
          OutlinedButton.icon(
            onPressed: () =>
                abrirLigacaoExterna(context, 'mailto:${info.email}'),
            icon: const Icon(Icons.mail_outline, size: 18),
            label: const Text('Enviar email'),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
