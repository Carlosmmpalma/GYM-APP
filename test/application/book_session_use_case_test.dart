import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/application/use_cases/book_session_use_case.dart';
import 'package:gym_saas/domain/entities/booking.dart';
import 'package:gym_saas/domain/entities/subscription.dart';
import 'package:gym_saas/repositories/booking_repository.dart';

class _FakeBookingRepository implements BookingRepository {
  String? lastOccurrenceId;
  String? lastMemberId;
  Exception? throwOnCreate;

  @override
  Future<void> createBooking({
    required String occurrenceId,
    required String memberId,
  }) async {
    lastOccurrenceId = occurrenceId;
    lastMemberId = memberId;
    if (throwOnCreate != null) throw throwOnCreate!;
  }

  @override
  Future<bool> cancelBooking({
    required String occurrenceId,
    required String memberId,
  }) async =>
      false;

  @override
  Stream<List<Booking>> watchMyBookings(String memberId) =>
      const Stream.empty();

  @override
  Stream<List<Booking>> watchBookingsForOccurrence(String occurrenceId) =>
      const Stream.empty();
}

void main() {
  test('delega no repository de booking com os parâmetros corretos', () async {
    final bookingRepo = _FakeBookingRepository();
    final useCase = BookSessionUseCase(bookingRepo);

    await useCase(
      occurrenceId: 'occ_1',
      memberId: 'member_1',
    );

    expect(bookingRepo.lastOccurrenceId, 'occ_1');
    expect(bookingRepo.lastMemberId, 'member_1');
  });

  test('a recusa por falta de plano vem do servidor e chega ao ecrã igual',
      () async {
    // A app deixou de perguntar primeiro se o plano dá acesso: quem
    // decide é `createBooking`. O ecrã distingue esta recusa das outras
    // pelo tipo, por isso é o tipo que tem de passar.
    final bookingRepo = _FakeBookingRepository()
      ..throwOnCreate = const NotEligibleForServiceException();
    final useCase = BookSessionUseCase(bookingRepo);

    await expectLater(
      () => useCase(occurrenceId: 'occ_1', memberId: 'member_1'),
      throwsA(isA<NotEligibleForServiceException>()),
    );
  });

  test('propaga BookingCapacityExceededException sem a transformar', () async {
    final bookingRepo = _FakeBookingRepository()
      ..throwOnCreate = const BookingCapacityExceededException();
    final useCase = BookSessionUseCase(bookingRepo);

    expect(
      () => useCase(
        occurrenceId: 'occ_1',
        memberId: 'member_1',
      ),
      throwsA(isA<BookingCapacityExceededException>()),
    );
  });
}
