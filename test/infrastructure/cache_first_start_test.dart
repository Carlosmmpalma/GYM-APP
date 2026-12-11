import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/domain/entities/app_user.dart';
import 'package:gym_saas/domain/entities/role.dart';
import 'package:gym_saas/infrastructure/firebase/firebase_account_repository.dart';
import 'package:gym_saas/infrastructure/firebase/firebase_auth_repository.dart';
import 'package:gym_saas/infrastructure/storage/last_session_store.dart';
import 'package:mocktail/mocktail.dart';

/// Abrir a app com a rede em baixo.
///
/// As duas perguntas que se fazem antes de mostrar o primeiro ecrã — quem
/// és e tens de trocar a password — esperavam pelo servidor. Aqui o
/// servidor nunca responde, e a resposta tem de vir do telemóvel.
class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDocument extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockAuth extends Mock implements fb_auth.FirebaseAuth {}

class _MockUser extends Mock implements fb_auth.User {}

class _MockToken extends Mock implements fb_auth.IdTokenResult {}

const _aluno = AppUser(uid: 'u1', tenantId: 't1', roles: {Role.member});

_MockSnapshot _doc({required bool flagged}) {
  final snapshot = _MockSnapshot();
  when(() => snapshot.exists).thenReturn(true);
  when(() => snapshot.data()).thenReturn({'passwordTemporaria': flagged});
  return snapshot;
}

void main() {
  setUpAll(() => registerFallbackValue(const GetOptions()));

  group('password temporária', () {
    late _MockDocument ref;
    late StreamController<DocumentSnapshot<Map<String, dynamic>>> live;
    late Completer<DocumentSnapshot<Map<String, dynamic>>> server;
    late FirebaseAccountRepository repository;

    void cacheHas(DocumentSnapshot<Map<String, dynamic>>? doc) {
      when(() => ref.get(any())).thenAnswer((call) async {
        final options = call.positionalArguments.firstOrNull as GetOptions?;
        if (options?.source != Source.cache) return server.future;
        if (doc == null) {
          throw FirebaseException(
              plugin: 'cloud_firestore', code: 'unavailable');
        }
        return doc;
      });
    }

    setUp(() {
      final firestore = _MockFirestore();
      final collection = _MockCollection();
      ref = _MockDocument();
      live = StreamController.broadcast();
      server = Completer();
      when(() => firestore.collection(any())).thenReturn(collection);
      when(() => collection.doc(any())).thenReturn(ref);
      when(() => ref.collection(any())).thenReturn(collection);
      when(() => ref.snapshots()).thenAnswer((_) => live.stream);
      repository = FirebaseAccountRepository(firestore, _MockFunctions());
      addTearDown(live.close);
    });

    test('um "não" guardado chega, com o servidor calado', () async {
      cacheHas(_doc(flagged: false));

      expect(await repository.watchHasTemporaryPassword(_aluno).first, isFalse);
    });

    test('se o servidor disser outra coisa depois, corrige-se', () async {
      cacheHas(_doc(flagged: false));
      final answers = <bool>[];
      final subscription =
          repository.watchHasTemporaryPassword(_aluno).listen(answers.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      live.add(_doc(flagged: false));
      await pumpEventQueue();
      // Repetir a resposta fazia o AuthGate desenhar tudo outra vez.
      expect(answers, [false]);

      live.add(_doc(flagged: true));
      await pumpEventQueue();
      expect(answers, [false, true]);
    });

    test('um "sim" guardado NÃO chega: confirma-se com o servidor', () async {
      cacheHas(_doc(flagged: true));
      final answers = <bool>[];
      final subscription =
          repository.watchHasTemporaryPassword(_aluno).listen(answers.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(answers, isEmpty);

      server.complete(_doc(flagged: false));
      await pumpEventQueue();
      expect(answers, [false]);
    });

    test('sem nada guardado, espera pelo servidor e vê a troca feita',
        () async {
      cacheHas(null);
      final answers = <bool>[];
      final subscription =
          repository.watchHasTemporaryPassword(_aluno).listen(answers.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(answers, isEmpty);

      server.complete(_doc(flagged: true));
      await pumpEventQueue();
      live.add(_doc(flagged: false));
      await pumpEventQueue();
      expect(answers, [true, false]);
    });

    test('deixar de ouvir fecha o listener do Firestore', () async {
      cacheHas(_doc(flagged: false));
      final subscription =
          repository.watchHasTemporaryPassword(_aluno).listen((_) {});
      await pumpEventQueue();
      expect(live.hasListener, isTrue);

      await subscription.cancel();
      expect(live.hasListener, isFalse);
    });

    test('a sessão a fechar não rebenta a app', () async {
      cacheHas(_doc(flagged: false));
      final errors = <Object>[];
      final subscription = repository
          .watchHasTemporaryPassword(_aluno)
          .listen((_) {}, onError: errors.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      live.addError(FirebaseException(
          plugin: 'cloud_firestore', code: 'permission-denied'));
      await pumpEventQueue();
      expect(errors, isEmpty);
    });
  });

  group('sessão', () {
    late Directory directory;
    late LastSessionStore store;
    late StreamController<fb_auth.User?> tokens;
    late _MockUser user;
    late FirebaseAuthRepository repository;
    late List<Object?> seen;

    _MockToken token(List<String> roles) {
      final result = _MockToken();
      when(() => result.claims).thenReturn({'tenantId': 't1', 'roles': roles});
      return result;
    }

    /// O suficiente para o disco responder, que `pumpEventQueue` não garante.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 80));

    void listen() {
      final subscription = repository
          .authStateChanges()
          .listen(seen.add, onError: (Object e) => seen.add(e));
      addTearDown(subscription.cancel);
    }

    setUp(() {
      directory = Directory.systemTemp.createTempSync('last_session');
      addTearDown(() => directory.deleteSync(recursive: true));
      store = LastSessionStore(directory: () async => directory);
      tokens = StreamController();
      user = _MockUser();
      seen = [];
      when(() => user.uid).thenReturn('u1');
      final auth = _MockAuth();
      when(auth.idTokenChanges).thenAnswer((_) => tokens.stream);
      repository = FirebaseAuthRepository(auth, _MockFunctions(), 't1',
          lastSession: store);
    });

    test('sem rede, entra com a última sessão em vez de dar erro', () async {
      await store.write(_aluno);
      when(() => user.getIdTokenResult()).thenThrow(
          fb_auth.FirebaseAuthException(code: 'network-request-failed'));

      listen();
      tokens.add(user);
      await settle();

      expect(seen, [_aluno]);
    });

    test('não espera pelo token para mostrar a app', () async {
      await store.write(_aluno);
      when(() => user.getIdTokenResult())
          .thenAnswer((_) => Completer<fb_auth.IdTokenResult>().future);

      listen();
      tokens.add(user);
      await settle();
      expect(seen, [_aluno]);

      // E "Sair" funciona mesmo com o token por chegar.
      tokens.add(null);
      await settle();
      expect(seen, [_aluno, null]);
      expect(await store.read('u1'), isNull);
    });

    test('o token manda: um papel novo substitui o guardado', () async {
      await store.write(_aluno);
      final result = token(['member', 'instructor']);
      when(() => user.getIdTokenResult()).thenAnswer((_) async => result);

      listen();
      tokens.add(user);
      await settle();

      const instrutor = AppUser(
          uid: 'u1', tenantId: 't1', roles: {Role.member, Role.instructor});
      expect(seen, [_aluno, instrutor]);
      expect(await store.read('u1'), instrutor);
    });

    test('a sessão guardada de outra pessoa não serve', () async {
      await store.write(
          const AppUser(uid: 'outra', tenantId: 't1', roles: {Role.manager}));
      when(() => user.getIdTokenResult()).thenThrow(
          fb_auth.FirebaseAuthException(code: 'network-request-failed'));

      listen();
      tokens.add(user);
      await settle();

      expect(seen.single, isA<fb_auth.FirebaseAuthException>());
    });

    test('uma conta desativada não fica a usar a sessão guardada', () async {
      await store.write(_aluno);
      when(() => user.getIdTokenResult())
          .thenThrow(fb_auth.FirebaseAuthException(code: 'user-disabled'));

      listen();
      tokens.add(user);
      await settle();

      expect(seen.last, isA<fb_auth.FirebaseAuthException>());
    });
  });
}
