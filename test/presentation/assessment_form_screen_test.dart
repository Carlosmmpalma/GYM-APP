import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/application/providers/tenant_context_providers.dart';
import 'package:gym_saas/application/providers/training_providers.dart';
import 'package:gym_saas/domain/entities/app_user.dart';
import 'package:gym_saas/domain/entities/assessment.dart';
import 'package:gym_saas/domain/entities/member_summary.dart';
import 'package:gym_saas/domain/entities/role.dart';
import 'package:gym_saas/presentation/screens/assessment_form_screen.dart';
import 'package:gym_saas/repositories/assessment_repository.dart';
import 'package:intl/date_symbol_data_local.dart';

const _tenantId = 'tenant_test';
const _memberId = 'member_1';
const _staffId = 'staff_1';

class _FakeAssessmentRepository implements AssessmentRepository {
  Map<String, dynamic>? lastCreateCall;

  @override
  Stream<List<Assessment>> watchAssessments(String memberId) =>
      const Stream.empty();

  @override
  Future<String> createAssessment({
    required String memberId,
    required String instructorId,
    required DateTime data,
    required int idade,
    required double peso,
    required double altura,
    required double percentMassaGorda,
    required double massaMuscular,
    required double gorduraVisceral,
    required double metabolismoBasal,
    required double percentAgua,
    required int idadeMetabolica,
    required String pressaoArterial,
    required double perimetroCintura,
    required double perimetroAbdominal,
    required String forcaMS,
    required String forcaMI,
    required String forcaCore,
    required String flexibilidade,
    required String resistencia,
  }) async {
    lastCreateCall = {
      'memberId': memberId,
      'instructorId': instructorId,
      'data': data,
      'idade': idade,
      'peso': peso,
      'altura': altura,
      'percentMassaGorda': percentMassaGorda,
      'massaMuscular': massaMuscular,
      'gorduraVisceral': gorduraVisceral,
      'metabolismoBasal': metabolismoBasal,
      'percentAgua': percentAgua,
      'idadeMetabolica': idadeMetabolica,
      'pressaoArterial': pressaoArterial,
      'perimetroCintura': perimetroCintura,
      'perimetroAbdominal': perimetroAbdominal,
      'forcaMS': forcaMS,
      'forcaMI': forcaMI,
      'forcaCore': forcaCore,
      'flexibilidade': flexibilidade,
      'resistencia': resistencia,
    };
    return 'assessment_1';
  }

  @override
  Future<void> deleteAssessment({
    required String memberId,
    required String assessmentId,
  }) async {
    deletedAssessmentId = assessmentId;
  }

  String? deletedAssessmentId;

  @override
  Future<void> updateAssessment({
    required String memberId,
    required String assessmentId,
    required String updatedBy,
    required DateTime data,
    required int idade,
    required double peso,
    required double altura,
    required double percentMassaGorda,
    required double massaMuscular,
    required double gorduraVisceral,
    required double metabolismoBasal,
    required double percentAgua,
    required int idadeMetabolica,
    required String pressaoArterial,
    required double perimetroCintura,
    required double perimetroAbdominal,
    required String forcaMS,
    required String forcaMI,
    required String forcaCore,
    required String flexibilidade,
    required String resistencia,
  }) =>
      throw UnimplementedError();
}

Future<void> escolherCondicaoFisica(WidgetTester tester) async {
  final campos = find.byType(DropdownButtonFormField<String>);
  for (var i = 0; i < 5; i++) {
    await tester.tap(campos.at(i));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Boa').last);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_PT');
  });

  const member = MemberSummary(
    uid: _memberId,
    memberNumber: '000001',
    name: 'Rita Ferreira',
    active: true,
  );

  Widget buildApp(
    _FakeAssessmentRepository repository, {
    Assessment? assessment,
  }) {
    return ProviderScope(
      overrides: [
        assessmentRepositoryProvider.overrideWithValue(repository),
        currentAppUserProvider.overrideWith(
          (ref) => Stream.value(
            const AppUser(
                uid: _staffId, tenantId: _tenantId, roles: {Role.instructor}),
          ),
        ),
      ],
      // `currentAppUserProvider` já está sempre resolvido por esta
      // altura na app real (AuthGate/HomeScreen lêem-no primeiro) —
      // este `Consumer` reproduz isso, para `_save()` (que faz
      // `ref.read`, não `ref.watch`) não apanhar o provider ainda em
      // `AsyncLoading` no primeiro toque (mesma armadilha já
      // documentada em `occurrence_detail_screen_test.dart`).
      child: MaterialApp(
        // O campo da data formata em pt_PT; sem estes delegados o
        // `showDatePicker` e o `DateFormat` rebentam no teste.
        locale: const Locale('pt', 'PT'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('pt', 'PT')],
        home: Consumer(
          builder: (context, ref, _) {
            ref.watch(currentAppUserProvider);
            return AssessmentFormScreen(member: member, assessment: assessment);
          },
        ),
      ),
    );
  }

  testWidgets(
      'campos obrigatórios em falta bloqueiam a gravação (mockup: '
      '"campos obrigatórios em falta bloqueiam a gravação")', (tester) async {
    // 17 campos num único ListView — bem para lá da viewport de teste
    // por omissão (800x600); sem isto o SliverList nem chega a
    // construir "Guardar avaliação" (mesma armadilha já documentada em
    // member_detail_screen_test.dart).
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakeAssessmentRepository();
    await tester.pumpWidget(buildApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Guardar avaliação'));
    await tester.pumpAndSettle();

    expect(repository.lastCreateCall, isNull);
    expect(find.text('Obrigatório'), findsWidgets);
  });

  testWidgets('preenchido corretamente, calcula o IMC e cria a avaliação',
      (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakeAssessmentRepository();
    await tester.pumpWidget(buildApp(repository));
    await tester.pumpAndSettle();

    Future<void> fill(String label, String value) async {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }

    await fill('Idade', '30');
    await fill('Peso (kg)', '70');
    await fill('Altura (m)', '1.75');
    await tester.pump();

    // IMC = 70 / 1.75² = 22.9 — pré-visualização de leitura, nunca um
    // campo de input.
    expect(find.text('22,9'), findsOneWidget);

    await fill('Massa gorda (%)', '20');
    await fill('Massa muscular (kg)', '30');
    await fill('Gordura visceral', '8');
    await fill('Metabolismo basal (kcal)', '1600');
    await fill('Água (%)', '55');
    await fill('Idade metabólica', '28');
    await fill('Pressão arterial', '112/72');
    await fill('Perímetro da cintura (cm)', '80');
    await fill('Perímetro abdominal (cm)', '85');

    // Sem escolher a condição física não grava. Vinham os cinco em
    // "Fraca", e ficavam na ficha do aluno notas que ninguém deu.
    await tester.tap(find.text('Guardar avaliação'));
    await tester.pumpAndSettle();
    expect(repository.lastCreateCall, isNull);

    await escolherCondicaoFisica(tester);
    await tester.tap(find.text('Guardar avaliação'));
    await tester.pumpAndSettle();

    expect(repository.lastCreateCall?['memberId'], _memberId);
    expect(repository.lastCreateCall?['instructorId'], _staffId);
    expect(repository.lastCreateCall?['idade'], 30);
    expect(repository.lastCreateCall?['peso'], 70.0);
    expect(repository.lastCreateCall?['pressaoArterial'], '112/72');
    expect(repository.lastCreateCall?['forcaMS'], 'Boa');
  });

  testWidgets('a data começa em hoje e vai no pedido', (tester) async {
    // Janela alta, como no teste de cima: o formulário tem dezassete
    // campos e, numa janela normal, os últimos ficam fora do ecrã e o
    // `enterText` não os encontra.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // A data era `serverTimestamp()`: quem registasse hoje a avaliação
    // feita ontem ficava com o dia errado — e é por este campo que o
    // histórico ordena e que o gráfico de evolução espaça os pontos.
    final repository = _FakeAssessmentRepository();
    await tester.pumpWidget(buildApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('Data da avaliação'), findsOneWidget);

    Future<void> fill(String label, String value) async {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }

    await fill('Idade', '30');
    await fill('Peso (kg)', '70');
    await fill('Altura (m)', '1.75');
    await fill('Massa gorda (%)', '20');
    await fill('Massa muscular (kg)', '30');
    await fill('Gordura visceral', '8');
    await fill('Metabolismo basal (kcal)', '1600');
    await fill('Água (%)', '55');
    await fill('Idade metabólica', '28');
    await fill('Pressão arterial', '112/72');
    await fill('Perímetro da cintura (cm)', '80');
    await fill('Perímetro abdominal (cm)', '85');

    await escolherCondicaoFisica(tester);
    await tester.tap(find.text('Guardar avaliação'));
    await tester.pumpAndSettle();

    final enviada = repository.lastCreateCall?['data'] as DateTime?;
    expect(enviada, isNotNull);
    final hoje = DateTime.now();
    expect(enviada!.year, hoje.year);
    expect(enviada.month, hoje.month);
    expect(enviada.day, hoje.day);
  });

  testWidgets('a editar, mostra a data que a avaliação já tinha',
      (tester) async {
    // E não "hoje". Abrir uma avaliação de março para corrigir um peso
    // não lhe pode mudar a data para o dia da correção — era assim que
    // se estragava o histórico sem dar por isso.
    final repository = _FakeAssessmentRepository();
    final antiga = Assessment(
      id: 'a1',
      memberId: _memberId,
      instructorId: _staffId,
      createdAt: DateTime(2026, 3, 14),
      idade: 30,
      peso: 70,
      altura: 1.75,
      percentMassaGorda: 20,
      massaMuscular: 30,
      gorduraVisceral: 8,
      metabolismoBasal: 1600,
      percentAgua: 55,
      idadeMetabolica: 28,
      pressaoArterial: '112/72',
      perimetroCintura: 80,
      perimetroAbdominal: 85,
      forcaMS: 'Boa',
      forcaMI: 'Boa',
      forcaCore: 'Boa',
      flexibilidade: 'Boa',
      resistencia: 'Boa',
    );

    await tester.pumpWidget(buildApp(repository, assessment: antiga));
    await tester.pumpAndSettle();

    expect(find.textContaining('março'), findsOneWidget);
    expect(find.textContaining('2026'), findsOneWidget);
  });
}
