import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/infrastructure/firebase/firebase_booking_repository.dart';
import 'package:mocktail/mocktail.dart';

const _tenantId = 'tenant_test';

class _MockFirebaseFunctions extends Mock implements FirebaseFunctions {}

/// Uma marcação só deixa de estar `booked` se for cancelada: as aulas já
/// dadas ficam lá para sempre. Com `limit(100)` e sem ordem, a partir das
/// cem marcações a aula de amanhã deixava de aparecer ao aluno.
void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseBookingRepository repository;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repository = FirebaseBookingRepository(
        firestore, _MockFirebaseFunctions(), _tenantId);
  });

  Future<void> book(String id, DateTime startAt) => firestore
          .collection('tenants')
          .doc(_tenantId)
          .collection('sessionOccurrences')
          .doc(id)
          .collection('bookings')
          .doc('aluno')
          .set({
        'memberId': 'aluno',
        'status': 'booked',
        'source': 'self',
        'startAt': Timestamp.fromDate(startAt),
        'createdAt': Timestamp.fromDate(startAt),
      });

  test('com 300 aulas passadas, a de amanhã continua a aparecer', () async {
    final now = DateTime.now();
    for (var i = 0; i < 300; i++) {
      await book('antiga_$i', now.subtract(Duration(days: 2 * i + 1)));
    }
    await book('zz_amanha', now.add(const Duration(days: 1)));

    final bookings = await repository.watchMyBookings('aluno').first;

    expect(bookings.map((b) => b.occurrenceId), contains('zz_amanha'));
  });

  test('traz as realizadas recentes, e não o histórico todo', () async {
    final now = DateTime.now();
    await book('ha_um_mes', now.subtract(const Duration(days: 30)));
    await book('ha_um_ano', now.subtract(const Duration(days: 365)));

    final bookings = await repository.watchMyBookings('aluno').first;

    expect(bookings.map((b) => b.occurrenceId), ['ha_um_mes']);
  });
}
