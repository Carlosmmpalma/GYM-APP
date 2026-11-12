// Gera `web/privacidade/index.html` a partir do texto da política.
//
//   dart run tool/gerar_politica.dart
//
// Corre-se sempre que se mexe em `lib/core/legal/`. O teste
// `test/legal/privacy_policy_page_test.dart` falha se o ficheiro
// publicado deixar de ser igual ao que isto produz — por isso esquecer
// este passo não passa despercebido.

import 'dart:io';

import 'package:gym_saas/core/legal/privacy_policy_page.dart';

void main() {
  final ficheiro = File('web/privacidade/index.html');
  ficheiro.parent.createSync(recursive: true);
  ficheiro.writeAsStringSync(paginaDePrivacidade());
  stdout.writeln('Escrito ${ficheiro.path}');
}
