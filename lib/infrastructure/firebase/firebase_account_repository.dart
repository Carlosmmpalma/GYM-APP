import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../domain/entities/app_user.dart';
import '../../repositories/account_repository.dart';

/// Um utilizador pode ter documento em `members/`, em `staff/`, ou em
/// ambos (Domain Model v1 §6 — instrutor que também é membro). Para a
/// flag de password temporária, basta que UM dos dois esteja marcado.
///
/// Implementação escolhe usar o Firebase `uid` como ID do documento em
/// `members/{uid}` / `staff/{uid}` (o Firestore Data Model v1 §7 permite
/// isto — "memberId não precisa obrigatoriamente de ser igual ao uid",
/// não proíbe que seja). Isto evita uma query por campo + índice
/// composto só para um lookup que a Cloud Function `createMember`/
/// `createStaff` já sabe fazer diretamente.
class FirebaseAccountRepository implements AccountRepository {
  FirebaseAccountRepository(this._firestore, this._functions);

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  DocumentReference<Map<String, dynamic>> _memberDoc(AppUser user) => _firestore
      .collection('tenants')
      .doc(user.tenantId)
      .collection('members')
      .doc(user.uid);

  DocumentReference<Map<String, dynamic>> _staffDoc(AppUser user) => _firestore
      .collection('tenants')
      .doc(user.tenantId)
      .collection('staff')
      .doc(user.uid);

  /// Os documentos desta pessoa — só onde ela pode mesmo existir.
  ///
  /// Lia sempre os DOIS. Para um aluno, a leitura de `staff/{uid}` nunca
  /// devolvia nada: uma ida ao servidor garantidamente falhada em cada
  /// arranque da app, num sítio onde o utilizador está a olhar para um
  /// ecrã de espera. Os roles vêm no token e dizem exatamente onde
  /// procurar.
  ///
  /// Se o token vier sem roles (não devia acontecer, mas um token velho
  /// ou uma conta meio criada chegam para isso), procura nos dois — mais
  /// vale pagar a leitura do que decidir com base em nada.
  List<DocumentReference<Map<String, dynamic>>> _refsFor(AppUser user) {
    final isStaff = user.isManager || user.isInstructor;
    return [
      if (user.isMember) _memberDoc(user),
      if (isStaff) _staffDoc(user),
      if (!user.isMember && !isStaff) ...[_memberDoc(user), _staffDoc(user)],
    ];
  }

  static bool _isFlagged(DocumentSnapshot<Map<String, dynamic>> doc) =>
      doc.data()?['passwordTemporaria'] == true;

  /// A resposta guardada no telemóvel, ou `null` se não chega para
  /// decidir.
  ///
  /// Só um "não" serve. Um "sim" guardado pode já não ser verdade (a
  /// password foi trocada noutro telemóvel) e mandaria a pessoa para um
  /// ecrã de onde só se sai trocando-a outra vez; um documento que não
  /// está em cache não diz nada. Nesses dois casos pergunta-se ao
  /// servidor, como sempre se fez.
  Future<bool?> _cachedAnswer(
    List<DocumentReference<Map<String, dynamic>>> refs,
  ) async {
    try {
      final docs = await Future.wait(
        refs.map((ref) => ref.get(const GetOptions(source: Source.cache))),
      );
      final known = docs.any((doc) => doc.exists);
      return known && !docs.any(_isFlagged) ? false : null;
    } on FirebaseException {
      return null;
    }
  }

  /// Versão 1.0.5 — era um `get()`, e um `get()` pergunta sempre ao
  /// servidor primeiro. Corre em TODOS os arranques, com a pessoa a olhar
  /// para um ecrã de espera: medido com a rede morta, dez segundos (e até
  /// um minuto, se a ligação morresse já com a app aberta) por uma
  /// resposta que estava no telemóvel e é "não" para toda a gente menos
  /// no primeiro dia.
  ///
  /// Continua a ouvir depois de responder. É o que faz a app pedir a
  /// troca se o estúdio repuser a password com a sessão aberta, e sair
  /// desse ecrã assim que ela é trocada. Para um aluno não custa nada: é
  /// o mesmo documento que o perfil já ouve.
  @override
  Stream<bool> watchHasTemporaryPassword(AppUser user) async* {
    final refs = _refsFor(user);

    final first = await _cachedAnswer(refs) ??
        (await Future.wait(refs.map((ref) => ref.get()))).any(_isFlagged);
    yield first;

    // `yield*` e não `await for`: um `await for` só repara que deixou de
    // haver quem ouça quando chega o valor SEGUINTE, e o listener do
    // Firestore ficava aberto depois de sair da sessão.
    var last = first;
    yield* _watchAny(refs).where((flagged) {
      if (flagged == last) return false;
      last = flagged;
      return true;
    });
  }

  /// Se algum dos documentos tem a flag, ao vivo. Só responde quando já
  /// ouviu todos.
  ///
  /// Os erros calam-se: nesta altura já há uma resposta, e o caso normal
  /// de erro é a sessão a fechar (as Rules cortam o listener). Subi-los
  /// trocava a app inteira por um ecrã de erro.
  static Stream<bool> _watchAny(
    List<DocumentReference<Map<String, dynamic>>> refs,
  ) {
    final flags = <int, bool>{};
    final subscriptions = <StreamSubscription<void>>[];
    late final StreamController<bool> controller;
    controller = StreamController<bool>(
      onListen: () {
        for (final (index, ref) in refs.indexed) {
          subscriptions.add(ref.snapshots().listen(
            (doc) {
              flags[index] = _isFlagged(doc);
              if (flags.length == refs.length) {
                controller.add(flags.values.any((flagged) => flagged));
              }
            },
            onError: (Object _) {},
          ));
        }
      },
      onCancel: () => Future.wait(subscriptions.map((s) => s.cancel())),
    );
    return controller.stream;
  }

  /// Um erro não decide nada: fica a última resposta, ou "não" se ainda
  /// não houve nenhuma. Sem isso, uma leitura falhada prendia a app no
  /// ecrã de espera.
  @override
  Stream<bool> watchIsDeactivated(AppUser user) {
    if (!user.isManager && !user.isInstructor) return Stream.value(false);

    var last = false;
    return _staffDoc(user)
        .snapshots()
        .transform(
          StreamTransformer<DocumentSnapshot<Map<String, dynamic>>,
              bool>.fromHandlers(
            handleData: (doc, sink) =>
                sink.add(last = doc.data()?['status'] == 'inactive'),
            handleError: (_, __, sink) => sink.add(last),
          ),
        )
        .distinct();
  }

  @override
  Future<void> completeTemporaryPasswordChange(String newPassword) async {
    await _functions
        .httpsCallable('completeTemporaryPasswordChange')
        .call<Map<String, dynamic>>({'newPassword': newPassword});
  }
}
