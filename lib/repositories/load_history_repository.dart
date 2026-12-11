import '../domain/entities/load_history_entry.dart';

/// Fase 8 (UC16 fechado) — histórico de carga por exercício, nunca
/// sobrescrito. Escrita direta do cliente (Instrutor/Gestor) — mesmo
/// raciocínio de `AttendanceRepository`, documento novo isolado sem
/// invariante cross-documento (não mexe em `TrainingPlanEntry`, quem
/// garante que os dois ficam coerentes é o caller — ver
/// `TrainingPlanRepository.updateLoad`).
abstract class LoadHistoryRepository {
  /// UC16 (atualizado) — mais recente primeiro, para o gráfico de
  /// evolução do Aluno.
  Stream<List<LoadHistoryEntry>> watchHistory({
    required String memberId,
    required String exerciseId,
  });

  /// Só o registo mais recente, para a linha "da última vez" do treino.
  ///
  /// Separado de [watchHistory] porque esse traz até 200 documentos — o
  /// que o gráfico precisa. O treino ao vivo abre um destes POR
  /// EXERCÍCIO, e na aula de grupo por aluno também: eram centenas de
  /// documentos a descarregar para mostrar um número em cada cartão.
  Stream<LoadHistoryEntry?> watchLatest({
    required String memberId,
    required String exerciseId,
  });

  Future<void> addEntry({
    required String memberId,
    required String exerciseId,
    required double load,
    required int reps,
    required String recordedBy,
  });
}
