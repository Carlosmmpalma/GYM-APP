import 'package:equatable/equatable.dart';

/// As regras de marcação do estúdio (`config/bookingPolicy`).
///
/// Os valores por omissão são os de um estúdio que nunca abriu as
/// Definições: nenhuma restrição, para não bloquear nada até o Gestor
/// configurar explicitamente um valor.
class BookingPolicy extends Equatable {
  const BookingPolicy({
    this.minCancellationNoticeHours = 0,
    this.minBookingNoticeMinutes = 0,
    this.bookingHorizonDays = 0,
    this.freeTrainingServiceId,
  });

  final int minCancellationNoticeHours;
  final int minBookingNoticeMinutes;
  final int bookingHorizonDays;
  final String? freeTrainingServiceId;

  @override
  List<Object?> get props => [
        minCancellationNoticeHours,
        minBookingNoticeMinutes,
        bookingHorizonDays,
        freeTrainingServiceId,
      ];
}
