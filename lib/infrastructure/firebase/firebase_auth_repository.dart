import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;

import '../../core/config/login_identifier.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/role.dart';
import '../../repositories/auth_repository.dart';
import '../storage/last_session_store.dart';

/// Códigos do Firebase Auth que, no contexto do UC01, todos significam a
/// mesma coisa para o utilizador: "número de sócio ou password errados".
/// Não distinguimos entre eles na UI de propósito.
const _genericInvalidCredentialCodes = {
  'user-not-found',
  'wrong-password',
  'invalid-credential',
  'invalid-email',
};

/// Códigos que querem dizer "esta sessão acabou", e não "não consegui
/// perguntar". Só estes desmentem a última sessão conhecida.
const _sessionEndedCodes = {
  'user-disabled',
  'user-not-found',
  'user-token-expired',
  'user-token-revoked',
  'invalid-user-token',
};

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(
    this._auth,
    this._functions,
    this._tenantId, {
    LastSessionStore? lastSession,
  }) : _lastSession = lastSession ?? LastSessionStore();

  final fb_auth.FirebaseAuth _auth;
  final FirebaseFunctions _functions;
  final String _tenantId;
  final LastSessionStore _lastSession;

  /// Responde logo com a última sessão conhecida neste telemóvel, e
  /// depois com o que o token disser.
  ///
  /// Versão 1.0.5 — esperava sempre pelo token. Como ele dura uma hora,
  /// abrir a app no dia seguinte exigia ir buscar outro antes de mostrar
  /// fosse o que fosse: com rede fraca era mais uma espera, e sem rede
  /// nenhuma o erro subia e a app ficava num ecrã de erro, com tudo o que
  /// a pessoa queria ver já no telemóvel. Ver [LastSessionStore] sobre
  /// porque é que isto não dá acesso a nada.
  @override
  Stream<AppUser?> authStateChanges() {
    // `StreamController` e não `asyncMap`: este só passava ao evento
    // seguinte depois de acabar o anterior, e um "Sair" tocado enquanto o
    // token não chegava ficava à espera dele.
    late final StreamController<AppUser?> controller;
    StreamSubscription<fb_auth.User?>? subscription;
    var latest = 0;

    Future<void> resolve(fb_auth.User? user) async {
      final turn = ++latest;
      bool superseded() => turn != latest || controller.isClosed;

      if (user == null) {
        controller.add(null);
        await _lastSession.clear();
        return;
      }

      final remembered = await _lastSession.read(user.uid);
      if (superseded()) return;
      if (remembered != null) controller.add(remembered);

      try {
        final fresh = await _fromToken(user);
        if (superseded()) return;
        if (remembered == null || fresh != remembered) controller.add(fresh);
        if (fresh == null) {
          await _lastSession.clear();
        } else if (fresh != remembered) {
          await _lastSession.write(fresh);
        }
      } catch (error, stack) {
        if (superseded()) return;
        final ended = error is fb_auth.FirebaseAuthException &&
            _sessionEndedCodes.contains(error.code);
        // Sem resposta, fica a sessão que já se mostrou. O Firebase volta
        // a tentar sozinho e emite outra vez quando tiver token.
        if (remembered != null && !ended) return;
        controller.addError(error, stack);
      }
    }

    controller = StreamController<AppUser?>(
      onListen: () {
        // idTokenChanges (não authStateChanges) porque precisamos de
        // reagir também quando o token é refrescado com novos custom
        // claims (ex: imediatamente a seguir ao login, depois de
        // createMember ter atribuído tenantId/role).
        subscription = _auth.idTokenChanges().listen(
              resolve,
              onError: controller.addError,
              onDone: controller.close,
            );
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }

  /// `null` para uma conta autenticada mas sem claims de tenant/role
  /// ainda — tratada como sessão não utilizável (ver AuthRepository).
  Future<AppUser?> _fromToken(fb_auth.User user) async {
    final tokenResult = await user.getIdTokenResult();
    final tenantId = tokenResult.claims?['tenantId'] as String?;
    final roleClaims = tokenResult.claims?['roles'] as List<dynamic>?;
    if (tenantId == null || roleClaims == null || roleClaims.isEmpty) {
      return null;
    }
    return AppUser(
      uid: user.uid,
      tenantId: tenantId,
      roles: roleClaims.map((r) => Role.fromClaim(r as String)).toSet(),
    );
  }

  @override
  Future<void> signInWithMemberNumber({
    required String tenantId,
    required String memberNumber,
    required String password,
  }) async {
    // Fase 3: este era, até agora, só o caminho do Aluno (UC01) — mas a
    // Fase 3 introduziu os primeiros ecrãs que só um Gestor consegue
    // usar, e nunca tinha existido nenhuma forma de um Gestor entrar na
    // app (createStaff.ts usa o email real para login do staff, não um
    // nº gerado — ver comentário nesse ficheiro). Em vez de um segundo
    // ecrã de login, o mesmo campo passa a aceitar as duas coisas: um
    // identificador com '@' é tratado como email real de staff; sem
    // '@', continua a ser um nº de sócio, convertido no email sintético
    // de sempre. Não há ambiguidade possível — nenhum nº de sócio pode
    // conter '@'.
    final identifier = memberNumber.trim();
    final email = identifier.contains('@')
        ? identifier
        : buildSyntheticEmail(tenantId: tenantId, memberNumber: identifier);
    try {
      await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on fb_auth.FirebaseAuthException catch (e) {
      if (_genericInvalidCredentialCodes.contains(e.code)) {
        throw const InvalidCredentialsException();
      }
      if (e.code == 'user-disabled') throw const AccountDisabledException();
      rethrow;
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<void> updatePassword(String newPassword) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('updatePassword chamado sem sessão ativa.');
    }
    await user.updatePassword(newPassword);
  }

  @override
  Future<void> sendPasswordReset(String identifier) async {
    // Passa pelo servidor porque só ele sabe qual é o email da ficha de
    // um aluno. Ver `requestPasswordReset.ts`.
    final result = await _functions
        .httpsCallable('requestPasswordReset')
        .call<Map<String, dynamic>>({
      'tenantId': _tenantId,
      'identifier': identifier,
    });
    switch (result.data['outcome']) {
      case 'sent':
        return;
      case 'use_auth':
        // Staff, com o nosso envio em baixo: o email é mesmo o da conta,
        // e o Firebase sabe enviar para ele.
        await _auth.sendPasswordResetEmail(email: identifier);
      default:
        throw const NoPasswordResetEmailException();
    }
  }
}
