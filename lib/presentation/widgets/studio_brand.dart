import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'design_system.dart';

/// A marca no topo dos ecrãs de quem ainda não entrou: o logótipo do
/// estúdio quando a build o traz; sem ele, o nome em texto. Nunca o
/// `tenantId` — é um ID, não uma marca.
class StudioBrand extends ConsumerWidget {
  const StudioBrand({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(tenantAppConfigProvider);
    final logoAsset = config.logoAsset;
    if (logoAsset == null) return _StudioNameFallback(name: config.displayName);
    return Align(
      alignment: Alignment.centerLeft,
      child: Image.asset(
        logoAsset,
        height: 72,
        // Se o asset faltar numa build, isto não pode ser uma cruz
        // vermelha: cai no nome em texto.
        errorBuilder: (context, error, stack) =>
            _StudioNameFallback(name: config.displayName),
      ),
    );
  }
}

class _StudioNameFallback extends StatelessWidget {
  const _StudioNameFallback({required this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    if (name == null) return const IconBox(Icons.bolt);
    return Row(
      children: [
        const IconBox(Icons.bolt),
        const SizedBox(width: 10),
        // `Expanded` + ellipsis: um nome comprido de estúdio
        // transbordava a linha (apanhado pelos testes de widget, não à
        // vista).
        Expanded(
          child: Text(
            name!.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(fontSize: 13, color: AppColors.mute),
          ),
        ),
      ],
    );
  }
}
