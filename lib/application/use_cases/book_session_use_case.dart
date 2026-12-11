import '../../repositories/booking_repository.dart';

/// UC06/07/08/09 — marcar uma sessão.
///
/// Perguntava primeiro ao Firestore se o membro tinha um plano que desse
/// acesso ao serviço, e só depois chamava a Cloud Function — que faz a
/// mesma pergunta, e é a única resposta que conta. Era uma ida à rede a
/// mais em cada marcação, para chegar ao mesmo sítio: a recusa do
/// servidor sai do repository como [NotEligibleForServiceException],
/// exatamente a mesma que esta verificação lançava. Os ecrãs também só
/// mostram as aulas a que o plano dá acesso.
class BookSessionUseCase {
  const BookSessionUseCase(this._bookingRepository);

  final BookingRepository _bookingRepository;

  Future<void> call({
    required String occurrenceId,
    required String memberId,
  }) {
    return _bookingRepository.createBooking(
      occurrenceId: occurrenceId,
      memberId: memberId,
    );
  }
}
