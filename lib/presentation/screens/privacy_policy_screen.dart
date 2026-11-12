import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/tenant_context_providers.dart';
import '../../core/legal/privacy_policy_text.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/entities/consent.dart';
import '../widgets/design_system.dart';
import '../widgets/privacy_policy_link.dart';

/// A política de privacidade, dentro da app.
///
/// ## Porque está aqui em código e não num URL
///
/// Pela mesma razão que o resumo do [ConsentScreen]: é a versão que ESTA
/// build mostrou, e é a que [kPrivacyPolicyVersion] identifica no registo
/// de consentimento. Um texto que muda no servidor sem mudar a versão
/// tornaria esse registo inútil como prova — o artigo 7.º, n.º 1 exige
/// poder demonstrar a que a pessoa consentiu, não apenas que consentiu.
///
/// Também resolve um problema prático: sem isto, a app só tinha política
/// se alguém se lembrasse de publicar uma noutro sítio e colar o
/// endereço. Enquanto isso não acontecesse, o ecrã de consentimento
/// pedia aceitação de um documento que não existia em lado nenhum.
///
/// ## ⚠️ Este texto ainda não passou por um advogado
///
/// Foi escrito a partir do que o código faz mesmo — cada afirmação aqui
/// corresponde a algo verificável nas Security Rules, nas Cloud Functions
/// ou nos ecrãs. Isso torna-o exato, não torna-o suficiente: descrever
/// bem o tratamento não é o mesmo que ter as bases legais e os prazos
/// revistos por quem responde por eles.
///
/// Ao contrário do que possa parecer tentador, **não leva aviso nenhum
/// de "rascunho" para o utilizador**: uma política que se anuncia como
/// provisória não serve como política. Quem tem de saber que falta a
/// revisão é o estúdio, e isso está dito em Gestão › Informação pública.
///
/// Quando a versão revista existir, substitui-se o texto **e sobe-se a
/// [kPrivacyPolicyVersion]** — senão ninguém volta a ser perguntado
/// sobre um documento que mudou.
///
/// ## O URL opcional
///
/// Se o estúdio publicar a política num site (o App Store Connect exige
/// um endereço público para a ficha da loja), esse endereço aparece no
/// fim, como "versão publicada". A do ecrã continua a ser a que conta
/// para o consentimento.
class PrivacyPolicyScreen extends ConsumerWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estudio =
        ref.watch(tenantAppConfigProvider).displayName ?? 'o estúdio';
    final info = ref.watch(studioInfoProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Política de privacidade')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          const Text(
            'Versão $kPrivacyPolicyVersion',
            style: TextStyle(color: AppColors.dim, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            'Como $estudio trata os teus dados',
            style: const TextStyle(
              color: AppColors.bone,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 18),
          for (final seccao
              in politicaDePrivacidade(estudio, info?.email ?? '')) ...[
            _Seccao(titulo: seccao.$1, paragrafos: seccao.$2),
            const SizedBox(height: 20),
          ],
          if (temValorReal(info?.privacyPolicyUrl)) ...[
            const SlashDivider(),
            const SizedBox(height: 12),
            const Text(
              'Esta é a versão que a app te mostrou e sobre a qual foi '
              'registada a tua aceitação. O estúdio publica também uma '
              'cópia em linha:',
              style: TextStyle(color: AppColors.dim, fontSize: 11, height: 1.5),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => abrirLigacaoExterna(
                  context,
                  info!.privacyPolicyUrl,
                ),
                icon: const Icon(Icons.open_in_new,
                    size: 14, color: AppColors.mute),
                label: const Text(
                  'Abrir a versão publicada',
                  style: TextStyle(fontSize: 12, color: AppColors.mute),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Seccao extends StatelessWidget {
  const _Seccao({required this.titulo, required this.paragrafos});

  final String titulo;
  final List<String> paragrafos;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            color: AppColors.red,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        for (final paragrafo in paragrafos)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TextoComDestaques(paragrafo),
          ),
      ],
    );
  }
}

/// Os `**assim**` do texto passam a negrito.
///
/// Uma dependência de markdown para negritar meia dúzia de expressões
/// seria pagar um pacote inteiro por isto — e escrever o texto já
/// partido em `TextSpan` tornava-o impossível de rever por quem não
/// programa, que é precisamente quem o vai rever.
class _TextoComDestaques extends StatelessWidget {
  const _TextoComDestaques(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    const base = TextStyle(color: AppColors.mute, fontSize: 13, height: 1.6);
    final partes = texto.split('**');
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < partes.length; i++)
            TextSpan(
              text: partes[i],
              style: i.isOdd
                  ? const TextStyle(
                      color: AppColors.bone,
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
        ],
      ),
      style: base,
    );
  }
}
