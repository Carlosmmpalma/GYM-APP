import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../domain/entities/booking.dart';
import '../../domain/entities/subscription.dart';
import '../../repositories/booking_repository.dart';

/// Quanto passado se traz em "As minhas marcações". O ecrã mostra as
/// últimas 10 realizadas; dois meses dão-nas a quem treina uma vez por
/// semana e pouco.
const _pastBookingsDays = 60;

/// Teto defensivo. Dois meses de passado mais as oito semanas que as
/// séries geram dão menos de metade disto a quem treina todos os dias.
const _maxBookings = 250;

Booking _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
  final data = doc.data()!;
  // occurrenceId é o segmento pai do path:
  // tenants/{t}/sessionOccurrences/{occurrenceId}/bookings/{bookingId}
  final parent = doc.reference.parent.parent!;
  final occurrenceId = parent.id;
  // ...ou de um slot de treino livre:
  // tenants/{t}/freeTrainingSchedules/{weekId}/slots/{slotId}/bookings/{id}
  //
  // A collection group query de "as minhas marcações" apanha as duas —
  // o caminho é a única coisa que as distingue, e sem essa distinção o
  // ecrã tratava as de treino livre como aulas.
  final isFreeTraining = parent.parent.id == 'slots';
  return Booking(
    id: doc.id,
    occurrenceId: occurrenceId,
    memberId: data['memberId'] as String,
    status: (data['status'] as String) == 'booked'
        ? BookingStatus.booked
        : BookingStatus.cancelled,
    source: BookingSource.values.firstWhere(
      (s) => s.name == (data['source'] as String? ?? 'self'),
      orElse: () => BookingSource.self,
    ),
    isExtra: data['isExtra'] as bool? ?? false,
    createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    cancelledAt: (data['cancelledAt'] as Timestamp?)?.toDate(),
    // `null` em bookings de seed anteriores à Fase 4 — ver nota em
    // `booking.dart`.
    serviceId: data['serviceId'] as String?,
    period: data['period'] as String?,
    startAt: (data['startAt'] as Timestamp?)?.toDate(),
    kind: isFreeTraining ? BookingKind.freeTraining : BookingKind.session,
    weekId: isFreeTraining ? parent.parent.parent!.id : null,
  );
}

/// Nota de arquitetura (Fase 4, substitui a nota da Fase 2): createBooking/
/// cancelBooking passaram de transação Firestore client-side para Cloud
/// Functions (Admin SDK) — mesmo motivo que já tinha levado
/// `createSubscription` a ser Cloud Function na Fase 3, agora aplicado
/// aqui também: a partir desta fase, a transação de booking precisa de
/// validar o limite semanal de utilização
/// (`usage/{memberId}_{serviceId}_{period}`), o que Firestore Data
/// Model v1 §52 pede explicitamente que não fique só a cargo do
/// cliente/Security Rules. A lógica completa (elegibilidade, limite
/// semanal, `isExtra`, concorrência na última vaga) vive agora em
/// `firebase/functions/src/createBooking.ts`/`cancelBooking.ts` — este
/// ficheiro só chama essas funções e traduz os erros de volta para as
/// exceções de domínio, mesmo padrão já usado em
/// `firebase_subscription_repository.dart` para `createSubscription`.
///
/// Até à Fase 6, este repository não recebia `tenantId` (nem
/// `createBooking`/`cancelBooking` precisam — o tenant vem dos custom
/// claims do chamador — nem `watchMyBookings`, cuja query já era só
/// por `memberId`). `watchBookingsForOccurrence` (Fase 6) precisa do
/// caminho completo (`tenants/{tenantId}/sessionOccurrences/{id}/
/// bookings`), por isso `_tenantId` voltou a fazer falta aqui.
class FirebaseBookingRepository implements BookingRepository {
  FirebaseBookingRepository(this._firestore, this._functions, this._tenantId);

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final String _tenantId;

  @override
  Future<void> createBooking({
    required String occurrenceId,
    required String memberId,
  }) async {
    try {
      await _functions.httpsCallable('createBooking').call<void>({
        'occurrenceId': occurrenceId,
        'memberId': memberId,
      });
    } on FirebaseFunctionsException catch (e) {
      final reason = e.details is Map ? (e.details as Map)['reason'] : null;
      switch (reason) {
        case 'capacity':
          throw const BookingCapacityExceededException();
        case 'already-booked':
          throw const AlreadyBookedException();
        case 'usage-limit':
          final details = e.details as Map;
          throw UsageLimitReachedException(
            used: (details['used'] as num).toInt(),
            limit: (details['limit'] as num).toInt(),
          );
        case 'too-close-to-start':
          final details = e.details as Map;
          throw TooCloseToStartException(
            minutesRequired: (details['minutesRequired'] as num).toInt(),
          );
      }
      if (e.code == 'not-found') {
        throw const SessionNotBookableException();
      }
      if (e.code == 'permission-denied') {
        throw const NotEligibleForServiceException();
      }
      rethrow;
    }
  }

  @override
  Future<bool> cancelBooking({
    required String occurrenceId,
    required String memberId,
  }) async {
    try {
      final result =
          await _functions.httpsCallable('cancelBooking').call<Object?>({
        'occurrenceId': occurrenceId,
        'memberId': memberId,
      });
      // Defensivo (mesmo padrão de firebase_user_provisioning_repository.dart):
      // `result.data` pode chegar como `Map<Object?, Object?>` no Flutter
      // Web por causa do interop com JS, daí não fazer um `as Map<String,
      // dynamic>` direto.
      final data = Map<String, dynamic>.from(result.data as Map);
      return data['usageRefunded'] as bool? ?? false;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'not-found') {
        throw const BookingNotFoundException();
      }
      rethrow;
    }
  }

  @override
  Stream<List<Booking>> watchMyBookings(String memberId) {
    // Fase 8 (varredura de performance) — `status == 'booked'` passou a
    // ser filtrado NO SERVIDOR. Antes vinha tudo e o ecrã filtrava em
    // Dart: um membro com dois anos de histórico descarregava centenas
    // de documentos cancelados (numa collectionGroup query, das mais
    // caras) só para mostrar as 2-3 marcações ativas que tem. O ecrã
    // (`my_bookings_screen.dart`) só alguma vez mostrou `booked`, por
    // isso não se perde nada.
    //
    // Versão 1.0.5 — havia aqui um `limit(100)` com a justificação
    // "ninguém tem 100 marcações ATIVAS em simultâneo". Era falsa: uma
    // marcação só sai de `booked` se for CANCELADA. A aula acontece e o
    // documento fica `booked` para sempre. Sem ordem nem data, o
    // Firestore devolvia 100 quaisquer (por id do documento) e, passadas
    // as 100 — uns oito meses a treinar três vezes por semana — a aula
    // de amanhã deixava de aparecer: nem na "próxima marcação", nem em
    // "As minhas marcações", nem como "já marcada" no ecrã de marcar.
    //
    // A janela de data resolve isso e ainda lê menos: o passado que o
    // ecrã mostra são as últimas 10. O índice (memberId, status,
    // startAt) já existia, é o da verificação de sobreposições.
    //
    // Arredondada ao DIA, e não ao instante: uma query com um valor
    // diferente a cada abertura é, para o Firestore, uma query nova, que
    // se paga por inteiro. Assim, reabrir a app pouco depois reaproveita
    // a anterior.
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - _pastBookingsDays);
    return _firestore
        .collectionGroup('bookings')
        .where('memberId', isEqualTo: memberId)
        .where('status', isEqualTo: 'booked')
        .where('startAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .orderBy('startAt')
        .limit(_maxBookings)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(_fromDoc).toList());
  }

  @override
  Stream<List<Booking>> watchBookingsForOccurrence(String occurrenceId) {
    return _firestore
        .collection('tenants')
        .doc(_tenantId)
        .collection('sessionOccurrences')
        .doc(occurrenceId)
        .collection('bookings')
        .snapshots()
        .map((snapshot) => snapshot.docs.map(_fromDoc).toList());
  }
}
