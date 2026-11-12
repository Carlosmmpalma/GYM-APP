import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/core/legal/privacy_policy_page.dart';
import 'package:gym_saas/core/legal/privacy_policy_text.dart';

/// A página pública da política de privacidade.
///
/// A Google Play recusou a política com:
///
///   "A Política de Privacidade não identifica claramente o app, o nome
///    do desenvolvedor ou a pessoa jurídica associada à página de
///    detalhes do app."
///
/// O texto existia, mas só dentro da app (Flutter em WebAssembly, que um
/// revisor não executa) e só dizia "o estúdio". Estes testes fixam as
/// duas correções: a página lê-se sem executar nada, e identifica a app
/// e o programador tal como a ficha da loja os mostra.

String _lerPaginaPublicada() => File('web/privacidade/index.html')
    .readAsStringSync()
    .replaceAll('\r\n', '\n');

void main() {
  test('o ficheiro publicado é exatamente o que o gerador produz', () {
    // É o que impede o texto da app e o da página de divergirem: quem
    // mexe em `privacy_policy_text.dart` e se esquece de regenerar
    // (`dart run tool/gerar_politica.dart`) falha aqui, em vez de a
    // loja continuar a ler uma política que já não é a da app.
    expect(
      _lerPaginaPublicada(),
      paginaDePrivacidade(),
      reason: 'Corre: dart run tool/gerar_politica.dart',
    );
  });

  group('identifica o que a ficha da loja mostra', () {
    final pagina = paginaDePrivacidade();

    test('o nome da aplicação', () {
      expect(pagina, contains('NXT Performance Studio'));
    });

    test('o identificador da aplicação, igual ao da Play Console', () {
      expect(pagina, contains('pt.nxtperformancestudio.app'));
    });

    test('o programador, tal como aparece na ficha da Google Play', () {
      // "PayRise" é o que a ficha mostra por baixo do nome da app. Era
      // a ausência disto que a verificação apontava.
      expect(pagina, contains('PayRise'));
      expect(pagina, contains('Programador e editor da aplicação'));
    });

    test('o responsável pelo tratamento é o estúdio, não o programador', () {
      expect(
        pagina,
        contains('Responsável pelo tratamento dos dados dos alunos'),
      );
    });

    test('um contacto direto do programador', () {
      expect(pagina, contains('payrise2026@gmail.com'));
    });
  });

  group('é uma página, não uma app', () {
    final pagina = paginaDePrivacidade();

    test('lê-se sem executar JavaScript', () {
      // A app é Flutter em WebAssembly: quem abre `/privacidade` sem a
      // página estática recebe uma app a arrancar, que um revisor ou um
      // rastreador não lê.
      expect(pagina, isNot(contains('<script')));
    });

    test('tem todas as secções do texto que a app mostra', () {
      for (final (titulo, paragrafos)
          in politicaDePrivacidade('NXT Performance Studio', '')) {
        expect(pagina, contains(titulo), reason: titulo);
        expect(paragrafos, isNotEmpty);
      }
    });
  });

  test('o contacto do programador não é atribuído ao estúdio', () {
    // O email é da PayRise. Se entrasse nas frases "fala com o estúdio
    // para…", a página diria que o estúdio tem aquele email.
    final texto = politicaDePrivacidade('NXT Performance Studio', '')
        .expand((s) => s.$2)
        .join(' ');
    expect(texto, isNot(contains('payrise2026@gmail.com')));
  });
}
