import '../domain/entities/subscription.dart';

/// Fase 3 (guia-desenvolvimento.md) — Repository Pattern (Platform
/// Foundation §12).
abstract class SubscriptionRepository {
  /// As subscrições do membro: que serviços pode marcar, e com que
  /// limite. É só para MOSTRAR — quem autoriza é `createBooking`.
  Stream<List<Subscription>> watchMemberSubscriptions(String memberId);

  /// Cria a subscription via Cloud Function `createSubscription` — ver
  /// nota de arquitetura em `firebase_subscription_repository.dart`
  /// sobre porque isto não é uma transação client-side como em Fase 2.
  ///
  /// Lança [SubscriptionServiceConflictException] se o membro já tiver
  /// outra subscription ativa que dá acesso a algum dos serviços deste
  /// Plan (Domain Model v1 §15).
  /// Fase 11 — cancelar, pausar ou reativar. Sem isto, uma subscrição
  /// ficava ativa para sempre e trocar um aluno de nível de plano era
  /// impossível dentro da app (o `exclusiveGroup` recusa o segundo, e
  /// não havia como terminar o primeiro).
  ///
  /// Não mexe nas marcações já feitas — ver `updateSubscriptionStatus.ts`.
  Future<void> updateSubscriptionStatus({
    required String subscriptionId,
    required SubscriptionStatus status,
  });

  Future<void> createSubscription({
    required String memberId,
    required String planId,
    required double agreedPrice,
    required String currency,
  });

  /// Fase 5 (UC08-A fechado) — TODOS os memberIds com uma subscription
  /// ativa que dá acesso a [serviceId]. Usado pelo picker de
  /// pré-atribuição em `ManageSeriesScreen`/criação de série ou
  /// ocorrência, para só mostrar quem já tem o serviço contratado —
  /// a mesma regra que já bloqueava a marcação, aplicada agora à
  /// pesquisa em vez de só ao bloquear depois de escolhido.
  Stream<Set<String>> watchEligibleMemberIds(String serviceId);

  /// Os membros com subscrição ativa a QUALQUER um destes serviços.
  ///
  /// É como se define "os alunos deste instrutor": os que contrataram
  /// algum dos serviços que ele leciona (`staff.serviceIds`). Não há
  /// outra relação no domínio — um aluno não é atribuído a um
  /// instrutor, contrata um serviço.
  ///
  /// Uma query só, com `array-contains-any` (máximo 30 valores, que é
  /// muito mais serviços do que um estúdio tem). Uma por serviço eram
  /// N listeners para responder à mesma pergunta.
  Stream<Set<String>> watchEligibleMemberIdsForServices(Set<String> serviceIds);
}
