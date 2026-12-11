import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/application/providers/tenant_context_providers.dart';
import 'package:gym_saas/core/config/tenant_app_config.dart';
import 'package:gym_saas/domain/entities/studio_info.dart';
import 'package:gym_saas/domain/entities/app_user.dart';
import 'package:gym_saas/presentation/screens/login_screen.dart';
import 'package:gym_saas/repositories/auth_repository.dart';

class _FakeAuthRepository implements AuthRepository {
  String? lastMemberNumber;
  String? lastPassword;
  bool throwInvalidCredentials = false;

  @override
  Future<void> signInWithMemberNumber({
    required String tenantId,
    required String memberNumber,
    required String password,
  }) async {
    lastMemberNumber = memberNumber;
    lastPassword = password;
    if (throwInvalidCredentials) {
      throw const InvalidCredentialsException();
    }
  }

  @override
  Stream<AppUser?> authStateChanges() => const Stream.empty();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> updatePassword(String newPassword) async {}

  String? lastPasswordResetEmail;
  Object? resetError;

  @override
  Future<void> sendPasswordReset(String email) async {
    if (resetError != null) throw resetError!;
    lastPasswordResetEmail = email;
  }
}

void main() {
  testWidgets(
      'submeter vazio mostra erros de validação sem chamar o repository',
      (tester) async {
    final authRepo = _FakeAuthRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          authRepositoryProvider.overrideWithValue(authRepo),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    await tester.tap(find.text('Entrar'));
    await tester.pump();

    expect(find.text('Introduz o teu nº de sócio ou email'), findsOneWidget);
    expect(find.text('Introduz a tua password'), findsOneWidget);
    expect(authRepo.lastMemberNumber, isNull);
  });

  testWidgets(
      'preenchido corretamente chama o repository com os valores certos',
      (tester) async {
    final authRepo = _FakeAuthRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          authRepositoryProvider.overrideWithValue(authRepo),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    await tester.enterText(find.byType(TextFormField).at(0), '000123');
    await tester.enterText(find.byType(TextFormField).at(1), 'segredo123');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(authRepo.lastMemberNumber, '000123');
    expect(authRepo.lastPassword, 'segredo123');
  });

  testWidgets('credenciais inválidas mostram mensagem genérica (UC01)',
      (tester) async {
    final authRepo = _FakeAuthRepository()..throwInvalidCredentials = true;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          authRepositoryProvider.overrideWithValue(authRepo),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    await tester.enterText(find.byType(TextFormField).at(0), '999999');
    await tester.enterText(find.byType(TextFormField).at(1), 'errada');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(find.text('Número de sócio ou password inválidos.'), findsOneWidget);
  });

  testWidgets('mostra a política de privacidade', (tester) async {
    // Este é o ecrã onde quem revê a app na App Store procura a
    // política — e quem hesita antes de entrar não devia ter de voltar
    // à vitrina para a ler.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepository()),
          studioInfoProvider.overrideWith(
            (ref) async => const StudioInfo(
              privacyPolicyUrl: 'https://exemplo.test/privacidade',
            ),
          ),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ler a política de privacidade'), findsOneWidget);
  });

  testWidgets('a política está lá mesmo sem o estúdio publicar nenhuma',
      (tester) async {
    // A política vive dentro da app, versionada — não depende de alguém
    // ter publicado o documento noutro sítio e colado o endereço. Antes
    // dependia, e até lá não havia política nenhuma para ler.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepository()),
          studioInfoProvider.overrideWith((ref) async => const StudioInfo()),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ler a política de privacidade'), findsOneWidget);
  });

  group('"Esqueci-me da password"', () {
    Future<_FakeAuthRepository> pedir(
      WidgetTester tester,
      String identifier, {
      Object? error,
    }) async {
      final authRepo = _FakeAuthRepository()..resetError = error;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            authRepositoryProvider.overrideWithValue(authRepo),
            studioInfoProvider.overrideWith(
              (ref) async => const StudioInfo(phone: '210 000 000'),
            ),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.enterText(find.byType(TextFormField).at(0), identifier);
      final botao = find.text('Esqueci-me da password');
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pumpAndSettle();

      // Num ecrã próprio, com o que já estava escrito, e sem pedir a
      // password que a pessoa acabou de dizer que não sabe.
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('Password'), findsNothing);
      await tester.ensureVisible(find.text('Enviar link'));
      await tester.tap(find.text('Enviar link'));
      await tester.pumpAndSettle();
      return authRepo;
    }

    testWidgets('com nº de sócio e email na ficha, envia', (tester) async {
      // O aluno não escreve o email: o servidor é que o vai buscar.
      final repo = await pedir(tester, '000123');

      expect(repo.lastPasswordResetEmail, '000123');
      expect(find.textContaining('o email da tua ficha'), findsOneWidget);
      expect(find.textContaining('spam'), findsOneWidget);
      expect(find.text('Contacta o estúdio'), findsNothing);

      await tester.ensureVisible(find.text('Voltar ao login'));
      await tester.tap(find.text('Voltar ao login'));
      await tester.pumpAndSettle();
      expect(find.text('Entrar'), findsOneWidget);
    });

    testWidgets('sem email associado, di-lo e dá o contacto do estúdio',
        (tester) async {
      final repo = await pedir(tester, '000123',
          error: const NoPasswordResetEmailException());

      expect(find.text('Contacta o estúdio'), findsOneWidget);
      expect(find.textContaining('Não há um email associado'), findsOneWidget);
      expect(find.text('210 000 000'), findsOneWidget);
      expect(repo.lastPasswordResetEmail, isNull);
    });

    testWidgets('com um email que não é de conta nenhuma, NÃO diz "enviado"',
        (tester) async {
      // O bug reportado: a app dizia "Email enviado" e não chegava nada.
      await pedir(tester, 'rita@exemplo.test',
          error: const NoPasswordResetEmailException());

      expect(find.text('Contacta o estúdio'), findsOneWidget);
      expect(find.textContaining('rita@exemplo.test'), findsWidgets);
      expect(find.textContaining('Enviámos um link'), findsNothing);
    });

    testWidgets('com o email de acesso do staff, envia', (tester) async {
      final repo = await pedir(tester, 'ana@exemplo.test');

      expect(repo.lastPasswordResetEmail, 'ana@exemplo.test');
      expect(find.textContaining('Enviámos um link'), findsOneWidget);
      expect(find.text('Contacta o estúdio'), findsNothing);
    });

    testWidgets('com o campo vazio, pede o identificador', (tester) async {
      final repo = await pedir(tester, '');

      expect(find.text('Introduz o teu nº de sócio ou email'), findsOneWidget);
      expect(repo.lastPasswordResetEmail, isNull);
    });

    testWidgets('se o servidor falhar, não finge que enviou', (tester) async {
      await pedir(tester, 'ana@exemplo.test', error: StateError('rebentou'));

      expect(find.textContaining('Não foi possível enviar'), findsOneWidget);
      expect(find.textContaining('Enviámos um link'), findsNothing);
    });
  });
}
