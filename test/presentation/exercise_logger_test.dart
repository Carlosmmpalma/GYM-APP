import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/application/providers/tenant_context_providers.dart';
import 'package:gym_saas/application/providers/training_providers.dart';
import 'package:gym_saas/domain/entities/app_user.dart';
import 'package:gym_saas/domain/entities/load_history_entry.dart';
import 'package:gym_saas/domain/entities/role.dart';
import 'package:gym_saas/domain/entities/training_plan_entry.dart';
import 'package:gym_saas/domain/entities/workout_session.dart';
import 'package:gym_saas/presentation/widgets/exercise_logger.dart';
import 'package:gym_saas/repositories/workout_session_repository.dart';

/// "Demora a marcar" — queixa de produção.
///
/// O botão ficava desativado até o servidor confirmar cada série. Aqui o
/// repositório faz o que o Firestore faz: a série aparece logo no
/// listener, e o `Future` fica pendurado até a rede responder — que, sem
/// ligação, é nunca.
class _RepositorioLento implements WorkoutSessionRepository {
  final sets = StreamController<List<SetLog>>.broadcast();
  final _current = <SetLog>[];
  final registos = <int>[];
  final cargas = <double?>[];
  final correcoes = <double?>[];
  final confirmacoes = <Completer<void>>[];

  /// `false` simula o instante entre o toque e o listener disparar.
  bool mostraLogo = true;

  void mostrar() => sets.add(List.of(_current));

  @override
  Future<void> logSet({
    required String memberId,
    required String sessionId,
    required String exerciseId,
    required int setNumber,
    required int reps,
    double? load,
    required String performedBy,
  }) {
    registos.add(setNumber);
    cargas.add(load);
    _current.add(SetLog(
      exerciseId: exerciseId,
      setNumber: setNumber,
      reps: reps,
      load: load,
      completedAt: DateTime(2026, 12, 10, 18, setNumber),
    ));
    if (mostraLogo) mostrar();
    final confirmacao = Completer<void>();
    confirmacoes.add(confirmacao);
    return confirmacao.future;
  }

  @override
  Future<void> undoLastSet({
    required String memberId,
    required String sessionId,
    required String exerciseId,
  }) {
    _current.removeLast();
    mostrar();
    return Completer<void>().future;
  }

  @override
  Future<void> updateSet({
    required String memberId,
    required String sessionId,
    required String exerciseId,
    required int setNumber,
    required int reps,
    double? load,
    required String performedBy,
  }) async {
    correcoes.add(load);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _entry = TrainingPlanEntry(
  id: 'entry_1',
  memberId: 'member_rita',
  exerciseId: 'ex_supino',
  sets: 4,
  reps: '8',
  currentLoad: 60,
);

void main() {
  late _RepositorioLento repository;

  setUp(() => repository = _RepositorioLento());

  Future<void> abrir(
    WidgetTester tester, {
    LoadHistoryEntry? ultima,
    Stream<LoadHistoryEntry?>? historico,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutSessionRepositoryProvider.overrideWithValue(repository),
          latestLoadProvider
              .overrideWith((ref, args) => historico ?? Stream.value(ultima)),
          currentAppUserProvider.overrideWith(
            (ref) => Stream.value(
              const AppUser(
                uid: 'member_rita',
                tenantId: 't',
                roles: {Role.member},
              ),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(builder: (context, ref, _) {
              // O ecrã a sério já o observa; sem isto estaria por carregar.
              ref.watch(currentAppUserProvider);
              return StreamBuilder<List<SetLog>>(
                stream: repository.sets.stream,
                builder: (context, snapshot) => ListView(
                  children: [
                    ExerciseLogger(
                      memberId: 'member_rita',
                      sessionId: 'sessao_1',
                      entry: _entry,
                      exercise: null,
                      done: snapshot.data ?? const [],
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('marcam-se séries seguidas sem o servidor ter respondido',
      (tester) async {
    await abrir(tester);

    for (var i = 1; i <= 3; i++) {
      await tester.tap(find.widgetWithText(FilledButton, 'Série $i'));
      await tester.pump();
      await tester.pump();
    }

    expect(repository.registos, [1, 2, 3]);
    expect(repository.confirmacoes.any((c) => c.isCompleted), isFalse,
        reason: 'a rede nunca respondeu, e mesmo assim marcaram-se três');
    expect(find.text('3/4'), findsOneWidget);
  });

  testWidgets('um toque duplo não regista a mesma série duas vezes',
      (tester) async {
    repository.mostraLogo = false;
    await abrir(tester);

    final botao = find.widgetWithText(FilledButton, 'Série 1');
    await tester.tap(botao);
    await tester.pump();
    await tester.tap(botao, warnIfMissed: false);
    await tester.pump();

    expect(repository.registos, [1]);

    // Assim que a série se vê, a seguinte fica disponível.
    repository.mostrar();
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Série 2'));
    await tester.pump();
    expect(repository.registos, [1, 2]);
  });

  testWidgets('anula-se uma série que ainda não subiu', (tester) async {
    await abrir(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Série 1'));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip('Anular a última série'));
    await tester.pump();
    await tester.pump();

    expect(find.text('0/4'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Série 1'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('uma recusa do servidor continua a ser dita, mesmo tarde',
      (tester) async {
    await abrir(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Série 1'));
    await tester.pump();
    await tester.pump();

    repository.confirmacoes.single.completeError(StateError('recusado'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('22,5 kg não passa a 23', (tester) async {
    // Os discos de 1,25 kg existem. Arredondado, o campo propunha 23 e a
    // série seguinte ficava registada com um peso que ninguém levantou.
    await abrir(
      tester,
      ultima: LoadHistoryEntry(
        id: 'h1',
        memberId: 'member_rita',
        exerciseId: 'ex_supino',
        load: 22.5,
        reps: 8,
        recordedBy: 'member_rita',
        recordedAt: DateTime(2026, 12, 3),
      ),
    );
    expect(find.text('Da última vez: 22,5 kg × 8'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Série 1'));
    await tester.pump();
    await tester.pump();
    expect(repository.cargas, [22.5]);

    // Corrigir só as repetições não pode mexer na carga.
    await tester.tap(find.textContaining('Série 1:'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'reps').last, '7');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(repository.correcoes, [22.5]);
  });

  testWidgets('a carga da última vez preenche o campo quando chega',
      (tester) async {
    final historico = StreamController<LoadHistoryEntry?>();
    addTearDown(historico.close);
    await abrir(tester, historico: historico.stream);

    historico.add(LoadHistoryEntry(
      id: 'h1',
      memberId: 'member_rita',
      exerciseId: 'ex_supino',
      load: 70,
      reps: 8,
      recordedBy: 'member_rita',
      recordedAt: DateTime(2026, 12, 3),
    ));
    await tester.pump();
    await tester.pump();

    expect(find.widgetWithText(TextField, '70'), findsOneWidget);
  });
}
