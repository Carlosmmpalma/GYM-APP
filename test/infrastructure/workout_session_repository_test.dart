import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/domain/entities/workout_session.dart';
import 'package:gym_saas/infrastructure/firebase/firebase_load_history_repository.dart';
import 'package:gym_saas/infrastructure/firebase/firebase_workout_session_repository.dart';

/// Registar, corrigir e anular séries — o que fica mesmo guardado.
///
/// Estas operações deixaram de correr em transação (ver a nota no
/// repositório). O que aqui se prende é que continuam a acertar na série
/// certa e a levar atrás o registo de carga. O que NÃO se prova aqui é a
/// fila offline: o `fake_cloud_firestore` não tem servidor de que se
/// separar.
const _tenant = 'tenant_test';
const _member = 'member_rita';
const _session = 'sessao_1';
const _agachamento = 'ex_agachamento';
const _supino = 'ex_supino';

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseWorkoutSessionRepository repository;

  DocumentReference<Map<String, dynamic>> memberDoc() =>
      firestore.doc('tenants/$_tenant/members/$_member');

  Future<List<SetLog>> setsOf(String exerciseId) async =>
      (await repository.watchActiveSession(_member).first)!.setsFor(exerciseId);

  Future<List<double>> loads() async {
    final docs = await memberDoc().collection('loadHistory').get();
    return docs.docs.map((d) => (d['load'] as num).toDouble()).toList()..sort();
  }

  Future<void> log(String exerciseId, int number, double? load) =>
      repository.logSet(
        memberId: _member,
        sessionId: _session,
        exerciseId: exerciseId,
        setNumber: number,
        reps: 8,
        load: load,
        performedBy: 'staff_1',
      );

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    repository = FirebaseWorkoutSessionRepository(firestore, _tenant);
    await memberDoc().collection('workoutSessions').doc(_session).set({
      'workoutName': 'Treino A',
      'startedAt': Timestamp.now(),
      'finishedAt': null,
      'performedBy': _member,
      'sets': <Map<String, dynamic>>[],
    });
  });

  test('anular tira a última série DAQUELE exercício, e a carga dela',
      () async {
    await log(_agachamento, 1, 60);
    await log(_agachamento, 2, 70);
    await log(_supino, 1, 40);

    await repository.undoLastSet(
        memberId: _member, sessionId: _session, exerciseId: _agachamento);

    expect((await setsOf(_agachamento)).map((s) => s.load), [60]);
    expect((await setsOf(_supino)).map((s) => s.load), [40]);
    expect(await loads(), [40, 60]);
  });

  test('corrigir muda o valor e o histórico, e mantém número e hora', () async {
    await log(_agachamento, 1, 6);
    await log(_agachamento, 2, 70);
    final antes = (await setsOf(_agachamento)).first;

    await repository.updateSet(
      memberId: _member,
      sessionId: _session,
      exerciseId: _agachamento,
      setNumber: 1,
      reps: 10,
      load: 60,
      performedBy: 'staff_1',
    );

    final sets = await setsOf(_agachamento);
    expect(sets.map((s) => s.setNumber), [1, 2]);
    expect(sets.first.load, 60);
    expect(sets.first.reps, 10);
    expect(sets.first.completedAt, antes.completedAt);
    expect(await loads(), [60, 70]);
  });

  test('anular depois de corrigir a 1.ª continua a tirar a 2.ª', () async {
    // Corrigir põe a série no fim do array. Escolher "a última" pela
    // posição apagava a que se acabou de corrigir.
    await log(_agachamento, 1, 6);
    await log(_agachamento, 2, 70);
    await repository.updateSet(
      memberId: _member,
      sessionId: _session,
      exerciseId: _agachamento,
      setNumber: 1,
      reps: 8,
      load: 60,
      performedBy: 'staff_1',
    );

    await repository.undoLastSet(
        memberId: _member, sessionId: _session, exerciseId: _agachamento);

    expect((await setsOf(_agachamento)).map((s) => s.load), [60]);
  });

  test('apagar a do meio não renumera as outras', () async {
    await log(_agachamento, 1, 60);
    await log(_agachamento, 2, 65);
    await log(_agachamento, 3, 70);

    await repository.deleteSet(
      memberId: _member,
      sessionId: _session,
      exerciseId: _agachamento,
      setNumber: 2,
    );

    expect((await setsOf(_agachamento)).map((s) => s.setNumber), [1, 3]);
    expect(await loads(), [60, 70]);
  });

  test('uma série antiga, sem `loadHistoryId`, também se apaga', () async {
    // `arrayRemove` só tira um elemento igual ao guardado. Reconstruí-lo
    // a partir do `SetLog` acrescentava o campo e não tirava nada.
    await memberDoc().collection('workoutSessions').doc(_session).update({
      'sets': [
        {
          'exerciseId': _supino,
          'setNumber': 1,
          'reps': 8,
          'load': 40,
          'completedAt': Timestamp.now(),
        },
      ],
    });

    await repository.undoLastSet(
        memberId: _member, sessionId: _session, exerciseId: _supino);

    expect(await setsOf(_supino), isEmpty);
  });

  test('anular sem séries não faz nada', () async {
    await repository.undoLastSet(
        memberId: _member, sessionId: _session, exerciseId: _supino);

    expect(await setsOf(_supino), isEmpty);
  });

  test('a última carga é só um registo, o mais recente daquele exercício',
      () async {
    await log(_agachamento, 1, 60);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await log(_agachamento, 2, 70);
    await log(_supino, 1, 40);

    final last = await FirebaseLoadHistoryRepository(firestore, _tenant)
        .watchLatest(memberId: _member, exerciseId: _agachamento)
        .first;

    expect(last?.load, 70);
  });
}
