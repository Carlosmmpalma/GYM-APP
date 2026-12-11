import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/application/providers/firebase_providers.dart';
import 'package:gym_saas/application/providers/payment_providers.dart';
import 'package:gym_saas/application/providers/privacy_providers.dart';
import 'package:gym_saas/application/providers/tenant_context_providers.dart';
import 'package:gym_saas/core/config/environment.dart';
import 'package:gym_saas/core/config/tenant_app_config.dart';
import 'package:gym_saas/domain/entities/app_user.dart';
import 'package:gym_saas/domain/entities/public_schedule.dart';
import 'package:gym_saas/domain/entities/role.dart';
import 'package:gym_saas/presentation/widgets/auth_gate.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:gym_saas/domain/entities/studio_info.dart';
import 'package:gym_saas/repositories/auth_repository.dart';

// Fase 7 — `HomeScreen` ganhou um 3º tab (`FreeTrainingScreen`); como
// os três tabs vivem num `IndexedStack`, TODOS constroem mesmo só o
// primeiro estar visível, e `FreeTrainingScreen` formata uma data logo
// no primeiro build (cabeçalho da semana) — precisa do locale.
class _MockFirebaseFunctions extends Mock implements FirebaseFunctions {}

/// Um login que aceita tudo. O que interessa provar não é a
/// autenticação — é o que acontece ao ECRÃ depois de ela correr bem.
class _FakeLoginRepository implements AuthRepository {
  @override
  Stream<AppUser?> authStateChanges() => const Stream.empty();

  @override
  Future<void> signInWithMemberNumber({
    required String tenantId,
    required String memberNumber,
    required String password,
  }) async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<void> updatePassword(String newPassword) async {}

  @override
  Future<void> sendPasswordReset(String email) async {}
}

/// Testa só a decisão de routing do AuthGate — os ecrãs individuais
/// (LoginScreen, ForcePasswordChangeScreen, HelloWorldScreen) já têm
/// os seus próprios testes/serão testados à parte quando ganharem lógica
/// própria maior.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_PT');
  });

  testWidgets('sem sessão abre a VITRINA, com o login a um toque',
      (tester) async {
    // Mudou na preparação para a App Store: a porta de entrada era o
    // formulário de password, e quem instalasse a app antes de se
    // inscrever não conseguia saber nada sobre o estúdio. Agora abre na
    // vitrina — ver `StudioShowcaseScreen`.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentConfigProvider
              .overrideWithValue(EnvironmentConfig.development),
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          currentAppUserProvider.overrideWith((ref) => Stream.value(null)),
          publicScheduleProvider
              .overrideWith((ref) async => const PublicSchedule(entries: [])),
        ],
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Já sou membro — entrar'), findsOneWidget);
    expect(find.text('Nº de sócio ou email'), findsNothing);

    // E o login continua a um toque de distância.
    await tester.tap(find.text('Já sou membro — entrar'));
    await tester.pumpAndSettle();

    expect(find.text('Nº de sócio ou email'), findsOneWidget);
  });

  testWidgets('sessão com password temporária força a troca (UC22)',
      (tester) async {
    const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentConfigProvider
              .overrideWithValue(EnvironmentConfig.development),
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
          hasTemporaryPasswordProvider
              .overrideWith((ref) => Stream.value(true)),
        ],
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ESCOLHE A TUA\nPASSWORD'), findsOneWidget);
  });

  testWidgets(
      'password temporária ganha mesmo que a verificação da mensalidade falhe',
      (tester) async {
    // As três verificações do arranque passaram a correr em PARALELO
    // (ver `gateScreenProvider`). Encadeadas, as que vinham depois nunca
    // chegavam a correr quando uma anterior já tinha decidido; em
    // paralelo correm sempre — e sem cuidado, um erro numa delas ia
    // bloquear um caminho a que não pertence.
    //
    // O caso concreto: alguém com password temporária ficava preso num
    // ecrã de erro, sem forma nenhuma de a trocar, porque a leitura da
    // mensalidade tinha falhado. Este teste é o que impede isso de
    // voltar.
    const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentConfigProvider
              .overrideWithValue(EnvironmentConfig.development),
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
          hasTemporaryPasswordProvider
              .overrideWith((ref) => Stream.value(true)),
          isBlockedForOverduePaymentProvider.overrideWith(
            (ref) async => throw Exception('sem rede'),
          ),
          needsConsentProvider.overrideWith(
            (ref) async => throw Exception('sem rede'),
          ),
        ],
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ESCOLHE A TUA\nPASSWORD'), findsOneWidget);
  });

  testWidgets('sem password temporária, um erro na mensalidade é mostrado',
      (tester) async {
    // O outro lado da moeda: quando a decisão CHEGA mesmo à mensalidade,
    // um erro não pode ser engolido em silêncio e deixar entrar quem
    // devia estar bloqueado.
    const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentConfigProvider
              .overrideWithValue(EnvironmentConfig.development),
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
          hasTemporaryPasswordProvider
              .overrideWith((ref) => Stream.value(false)),
          needsConsentProvider.overrideWith((ref) async => false),
          isBlockedForOverduePaymentProvider.overrideWith(
            (ref) async => throw Exception('sem rede'),
          ),
        ],
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sair'), findsOneWidget);
  });

  testWidgets('sessão normal mostra o ecrã principal', (tester) async {
    const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});
    final fakeFirestore = FakeFirebaseFirestore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentConfigProvider
              .overrideWithValue(EnvironmentConfig.development),
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
          hasTemporaryPasswordProvider
              .overrideWith((ref) => Stream.value(false)),
          firestoreProvider.overrideWithValue(fakeFirestore),
          functionsProvider.overrideWithValue(_MockFirebaseFunctions()),
        ],
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    // Fase 10 — o separador inicial de um Aluno passou a ser "Início"
    // (`MemberHomeScreen`), não o das aulas. "Início" aparece duas
    // vezes de propósito (título da AppBar + rótulo do destino na barra
    // inferior); o separador das aulas deixou de servir como asserção porque
    // também é o rótulo de um card de atalho do dashboard — passaria
    // pela razão errada.
    expect(find.text('Início'), findsNWidgets(2));
    // Dois: o atalho no início e o separador. Passaram a ter o mesmo
    // nome de propósito — levam ao mesmo sítio, e antes um dizia
    // "Marcar treino" e o outro "Marcar".
    expect(find.text('Aulas'), findsWidgets);
    expect(find.text('Treino livre'), findsOneWidget);
    expect(find.text('Marcações'), findsOneWidget);
  });

  group('shell por papel (Fase 10)', () {
    testWidgets(
        'Gestor abre em "Visão global" e NÃO vê separadores de marcação',
        (tester) async {
      const manager = AppUser(uid: 'm1', tenantId: 't1', roles: {Role.manager});
      final fakeFirestore = FakeFirebaseFirestore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(manager)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => false),
            firestoreProvider.overrideWithValue(fakeFirestore),
            functionsProvider.overrideWithValue(_MockFirebaseFunctions()),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      // Título + destino da barra inferior.
      expect(find.text('Visão global'), findsNWidgets(2));
      expect(find.text('Gestão'), findsOneWidget);

      // O pedido explícito: um Gestor não tem nada que ver ecrãs de
      // marcação de treino.
      expect(find.text('Aulas'), findsNothing);
      expect(find.text('Livre'), findsNothing);
      expect(find.text('Marcações'), findsNothing);
    });

    testWidgets('Gestor sem conta de membro não vê o separador "Treino"',
        (tester) async {
      const manager = AppUser(uid: 'm1', tenantId: 't1', roles: {Role.manager});
      final fakeFirestore = FakeFirebaseFirestore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(manager)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => false),
            firestoreProvider.overrideWithValue(fakeFirestore),
            functionsProvider.overrideWithValue(_MockFirebaseFunctions()),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Treino'), findsNothing);
    });
  });

  group('consentimento RGPD (Fase 11)', () {
    testWidgets('membro sem consentimento registado vai para o ConsentScreen',
        (tester) async {
      // O ConsentScreen é mais alto do que os 800x600 por omissão do
      // ambiente de teste (é um aviso de privacidade inteiro): sem
      // aumentar a superfície, o botão "Continuar" fica fora do
      // viewport e o finder não o encontra.
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            needsConsentProvider.overrideWith((ref) async => true),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => false),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OS TEUS DADOS'), findsOneWidget);
      expect(find.text('Continuar'), findsOneWidget);
      // Não entra na app enquanto não decidir.
      expect(find.text('Início'), findsNothing);
    });

    testWidgets('a autorização de dados de saúde começa DESLIGADA',
        (tester) async {
      // O ConsentScreen é mais alto do que os 800x600 por omissão do
      // ambiente de teste (é um aviso de privacidade inteiro): sem
      // aumentar a superfície, o botão "Continuar" fica fora do
      // viewport e o finder não o encontra.
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Artigo 7.º, n.º 4 — o consentimento não é livre se vier
      // pré-dado, nem se for condição para usar a app. Tem de ser um
      // ato do titular, e "Continuar" tem de funcionar sem ele.
      const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            needsConsentProvider.overrideWith((ref) async => true),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => false),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      final switchWidget = tester.widget<SwitchListTile>(
        find.byType(SwitchListTile),
      );
      expect(switchWidget.value, isFalse);
    });

    testWidgets('com consentimento em dia, entra na app normalmente',
        (tester) async {
      const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});
      final fakeFirestore = FakeFirebaseFirestore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            needsConsentProvider.overrideWith((ref) async => false),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => false),
            firestoreProvider.overrideWithValue(fakeFirestore),
            functionsProvider.overrideWithValue(_MockFirebaseFunctions()),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OS TEUS DADOS'), findsNothing);
      expect(find.text('Início'), findsNWidgets(2));
    });
  });

  group('mensalidade em atraso (Fase 9, UC01 fechado)', () {
    testWidgets('bloqueia o login e mostra o ecrã de conta inativa',
        (tester) async {
      const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => true),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Mensalidade em atraso'), findsOneWidget);
      expect(find.text('Sair'), findsOneWidget);
      // Nunca os dois ao mesmo tempo — bloqueado é bloqueado.
      expect(find.text('Aulas'), findsNothing);
    });

    testWidgets('sem bloqueio, mostra o ecrã principal normalmente',
        (tester) async {
      const appUser = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});
      final fakeFirestore = FakeFirebaseFirestore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider.overrideWith((ref) => Stream.value(appUser)),
            hasTemporaryPasswordProvider
                .overrideWith((ref) => Stream.value(false)),
            isBlockedForOverduePaymentProvider
                .overrideWith((ref) async => false),
            firestoreProvider.overrideWithValue(fakeFirestore),
            functionsProvider.overrideWithValue(_MockFirebaseFunctions()),
          ],
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aulas'), findsWidgets);
      expect(find.textContaining('Mensalidade em atraso'), findsNothing);
    });
  });

  group('equipa com a conta desligada', () {
    const instrutor =
        AppUser(uid: 'i1', tenantId: 't1', roles: {Role.instructor});

    Widget app(FakeFirebaseFirestore firestore) => ProviderScope(
          overrides: [
            environmentConfigProvider
                .overrideWithValue(EnvironmentConfig.development),
            tenantAppConfigProvider
                .overrideWithValue(TenantAppConfig.development),
            currentAppUserProvider
                .overrideWith((ref) => Stream.value(instrutor)),
            studioInfoProvider.overrideWith((ref) async => const StudioInfo()),
            firestoreProvider.overrideWithValue(firestore),
            functionsProvider.overrideWithValue(_MockFirebaseFunctions()),
          ],
          child: const MaterialApp(home: AuthGate()),
        );

    testWidgets('vê a explicação, e não a app', (tester) async {
      final firestore = FakeFirebaseFirestore();
      await firestore
          .doc('tenants/t1/staff/i1')
          .set({'name': 'Rui', 'status': 'inactive'});

      await tester.pumpWidget(app(firestore));
      await tester.pumpAndSettle();

      expect(find.text('Conta desativada'), findsOneWidget);
      expect(find.text('Sair'), findsOneWidget);
      expect(find.textContaining('Mensalidade'), findsNothing);
    });

    testWidgets('desligada com a app aberta, sai de qualquer ecrã',
        (tester) async {
      final firestore = FakeFirebaseFirestore();
      final ficha = firestore.doc('tenants/t1/staff/i1');
      await ficha.set({'name': 'Rui', 'status': 'active'});

      await tester.pumpWidget(app(firestore));
      await tester.pumpAndSettle();
      expect(find.text('Conta desativada'), findsNothing);

      unawaited(
        tester.state<NavigatorState>(find.byType(Navigator).first).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('Lista de alunos')),
              ),
            ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lista de alunos'), findsOneWidget);

      await ficha.update({'status': 'inactive'});
      await tester.pumpAndSettle();

      expect(find.text('Lista de alunos'), findsNothing);
      expect(find.text('Conta desativada'), findsOneWidget);
    });
  });

  testWidgets('depois de autenticar, o login sai da frente', (tester) async {
    // Desde que a app abre na vitrina, o formulário de login é
    // EMPILHADO por cima do gate. O gate troca o que está por baixo
    // quando a sessão aparece — e sem alguém tirar o login de cima, o
    // utilizador ficava a olhar para o formulário preenchido, com o
    // aspeto exato de um login que não funcionou. Aconteceu a sério, a
    // testar contra o emulador.
    final controlador = StreamController<AppUser?>();
    addTearDown(controlador.close);
    controlador.add(null);

    final authRepo = _FakeLoginRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentConfigProvider
              .overrideWithValue(EnvironmentConfig.development),
          tenantAppConfigProvider
              .overrideWithValue(TenantAppConfig.development),
          currentAppUserProvider.overrideWith((ref) => controlador.stream),
          authRepositoryProvider.overrideWithValue(authRepo),
          publicScheduleProvider
              .overrideWith((ref) async => const PublicSchedule(entries: [])),
          studioInfoProvider.overrideWith((ref) async => const StudioInfo()),
          hasTemporaryPasswordProvider
              .overrideWith((ref) => Stream.value(false)),
          needsConsentProvider.overrideWith((ref) async => false),
          isBlockedForOverduePaymentProvider.overrideWith((ref) async => false),
        ],
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Já sou membro — entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Nº de sócio ou email'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nº de sócio ou email'),
      '000001',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'seja-o-que-for',
    );

    // A sessão aparece, como aparece na vida real: pelo stream.
    controlador.add(
      const AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member}),
    );
    await tester.tap(find.text('Entrar'));
    // `pump` e não `pumpAndSettle`: o ecrã principal por baixo fica a
    // girar (não tem aqui os fakes de que precisa), e `pumpAndSettle`
    // esperava por um sossego que nunca chega. O que interessa é o
    // formulário ter saído de cima, e para isso bastam alguns frames.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Nº de sócio ou email'), findsNothing);
  });
}
