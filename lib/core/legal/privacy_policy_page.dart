// A página pública da política de privacidade, em HTML estático.
//
// ## Porque existe
//
// As lojas exigem um ENDEREÇO público para a política. A política já
// existia — dentro da app, em `PrivacyPolicyScreen` — mas a app é
// Flutter em WebAssembly: quem abre `/privacidade` na web recebe uma
// app a arrancar, e um revisor da Google (ou um rastreador) não lê
// isso. Foi o que a Play recusou:
//
//   "A Política de Privacidade não identifica claramente o app, o nome
//    do desenvolvedor ou a pessoa jurídica associada à página de
//    detalhes do app."
//
// Duas coisas estavam em falta. Uma página que se leia sem executar
// nada, e, nela, a identificação que a ficha da loja mostra: o nome da
// app, o identificador, e o programador ("PayRise"). O texto dentro da
// app só dizia "o estúdio".
//
// ## Fonte única
//
// O corpo vem de `politicaDePrivacidade()`, o mesmo que o ecrã usa.
// Só o BLOCO DE IDENTIFICAÇÃO é próprio desta página — não altera o
// tratamento descrito, apenas diz quem publica a app.
//
// Gera-se com `dart run tool/gerar_politica.dart`, e o teste
// `privacy_policy_page_test.dart` falha se o ficheiro em `web/` deixar
// de ser igual ao que isto produz.

import 'dart:convert';

import '../../domain/entities/consent.dart';
import 'privacy_policy_text.dart';

/// Os dados que a ficha da loja mostra e que a política tem de repetir.
///
/// A Google compara estes valores com a página de detalhes da app. Se
/// um deles mudar na Play Console, muda aqui — e o teste lembra.
const kNomeDaApp = 'NXT Performance Studio';
const kIdentificadorDaApp = 'pt.nxtperformancestudio.app';

/// O programador como aparece na ficha da Google Play.
const kProgramador = 'PayRise';

/// O contacto público do programador.
///
/// É do programador e não do estúdio: por isso aparece no bloco de
/// identificação e não nas frases "fala com o estúdio para…", que o
/// atribuiriam ao estúdio.
const kContactoDoProgramador = 'payrise2026@gmail.com';

/// Escapa o texto para HTML e passa os `**assim**` a negrito.
String _html(String texto) {
  final escapado = const HtmlEscape().convert(texto);
  final partes = escapado.split('**');
  final b = StringBuffer();
  for (var i = 0; i < partes.length; i++) {
    b.write(i.isOdd ? '<strong>${partes[i]}</strong>' : partes[i]);
  }
  return b.toString();
}

String paginaDePrivacidade() {
  // O endereço do estúdio não está em lado nenhum que esta página
  // consiga ler, e o `email` público do estúdio ainda não existe em
  // produção. Vazio dá a frase "pelos contactos do estúdio", igual à da
  // app quando o estúdio não preencheu o contacto.
  final seccoes = politicaDePrivacidade(kNomeDaApp, '');

  final corpo = StringBuffer();
  for (final (titulo, paragrafos) in seccoes) {
    corpo.writeln('    <h2>${_html(titulo)}</h2>');
    for (final p in paragrafos) {
      corpo.writeln('    <p>${_html(p)}</p>');
    }
  }

  return '''<!DOCTYPE html>
<!--
  GERADO por `dart run tool/gerar_politica.dart` — não editar à mão.
  A fonte do texto é lib/core/legal/privacy_policy_text.dart.
-->
<html lang="pt-PT">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Política de Privacidade — $kNomeDaApp</title>
<meta name="description" content="Como a aplicação $kNomeDaApp, publicada por $kProgramador, trata os dados pessoais.">
<meta name="theme-color" content="#0B0B0C">
<meta name="color-scheme" content="dark">
<link rel="icon" type="image/png" href="/favicon.png">
<style>
  /* A mesma cara da app e do resto das páginas, sempre escura. Havia uma
     versão clara e uma escura, e na escura o cartão da identificação ficava
     branco com letras brancas: ninguém lia quem publica a app. */
  @font-face { font-family: Oswald; font-weight: 600; font-display: swap;
    src: url(/assets/assets/fonts/Oswald-SemiBold.ttf); }
  @font-face { font-family: Inter; font-display: swap;
    src: url(/assets/assets/fonts/Inter-Regular.ttf); }
  body {
    margin: 0;
    font: 17px/1.65 Inter, -apple-system, "Segoe UI", Roboto, sans-serif;
    color: #F3F1EC;
    background: #0B0B0C;
  }
  main { max-width: 720px; margin: 0 auto; padding: 32px 20px 80px; }
  .logo { display: block; height: 64px; margin-bottom: 26px; }
  h1, h2 { font-family: Oswald, Impact, sans-serif; font-style: italic; font-weight: 600; }
  h1 { font-size: 32px; line-height: 1.15; margin: 0 0 6px; text-transform: uppercase; }
  h2 { font-size: 21px; line-height: 1.3; margin: 36px 0 8px; padding-top: 22px; border-top: 1px solid #2B2B30; }
  .versao { color: #9A9AA2; font-size: 14px; margin: 0 0 22px; }
  .ident {
    border: 1px solid #2B2B30;
    border-radius: 12px;
    background: #17171A;
    padding: 6px 20px;
    margin: 18px 0 22px;
  }
  .ident dl { margin: 0; }
  .ident div { padding: 10px 0; }
  .ident div + div { border-top: 1px solid #2B2B30; }
  .ident dt { font-size: 13px; color: #9A9AA2; margin: 0 0 2px; }
  .ident dd { margin: 0; overflow-wrap: anywhere; }
  a { color: #FF6B78; }
  p { margin: 0 0 12px; }
</style>
</head>
<body>
<main>
  <img class="logo" src="/assets/assets/branding/logo_wordmark.png" alt="NXT Performance Studio">
  <h1>Política de Privacidade</h1>
  <p class="versao">$kNomeDaApp · versão $kPrivacyPolicyVersion</p>

  <section class="ident" aria-label="Identificação da aplicação e do programador">
    <dl>
      <div><dt>Aplicação</dt><dd>${_html(kNomeDaApp)}</dd></div>
      <div><dt>Identificador da aplicação</dt><dd>$kIdentificadorDaApp</dd></div>
      <div><dt>Disponível em</dt><dd>Google Play (Android) e App Store (iPhone)</dd></div>
      <div><dt>Programador e editor da aplicação</dt><dd>${_html(kProgramador)}</dd></div>
      <div><dt>Responsável pelo tratamento dos dados dos alunos</dt><dd>${_html(kNomeDaApp)} (o estúdio)</dd></div>
      <div><dt>Contacto do programador</dt><dd><a href="mailto:$kContactoDoProgramador">$kContactoDoProgramador</a></dd></div>
    </dl>
  </section>

  <p>Esta política aplica-se à aplicação <strong>${_html(kNomeDaApp)}</strong>,
  desenvolvida e publicada por <strong>${_html(kProgramador)}</strong> para uso dos
  alunos e da equipa do estúdio com o mesmo nome. Se não conseguires falar com
  o estúdio sobre os teus dados, podes escrever a ${_html(kProgramador)} para
  <a href="mailto:$kContactoDoProgramador">$kContactoDoProgramador</a>, que
  encaminha o pedido.</p>

${corpo.toString().trimRight()}
</main>
</body>
</html>
''';
}
