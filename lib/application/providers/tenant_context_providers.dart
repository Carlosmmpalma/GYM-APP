import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/tenant_app_config.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/public_schedule.dart';
import '../../domain/entities/studio_info.dart';
import '../../domain/entities/studio_policies.dart';
import '../../infrastructure/firebase/firebase_account_repository.dart';
import '../../infrastructure/firebase/firebase_auth_repository.dart';
import '../../infrastructure/firebase/firebase_public_schedule_repository.dart';
import '../../infrastructure/firebase/firebase_tenant_repository.dart';
import '../../repositories/account_repository.dart';
import '../../repositories/auth_repository.dart';
import '../../repositories/public_schedule_repository.dart';
import '../../repositories/tenant_repository.dart';
import '../use_cases/complete_temporary_password_change_use_case.dart';
import '../use_cases/sign_in_with_member_number_use_case.dart';
import 'firebase_providers.dart';

/// Sobrescrito no bootstrap, tal como [environmentConfigProvider] — ver
/// lib/core/bootstrap/bootstrap.dart. Diz à app qual tenant esta build
/// serve (Platform Foundation §9 — Tenant Context).
final tenantAppConfigProvider = Provider<TenantAppConfig>((ref) {
  throw UnimplementedError(
    'tenantAppConfigProvider tem de ser sobrescrito no bootstrap.',
  );
});

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return FirebaseAuthRepository(
    ref.watch(firebaseAuthProvider),
    ref.watch(functionsProvider),
    ref.watch(tenantAppConfigProvider).tenantId,
  );
});

final tenantRepositoryProvider = Provider<TenantRepository>((ref) {
  return FirebaseTenantRepository(ref.watch(firestoreProvider));
});

final publicScheduleRepositoryProvider =
    Provider<PublicScheduleRepository>((ref) {
  return FirebasePublicScheduleRepository(ref.watch(firestoreProvider));
});

/// O mapa de aulas da vitrina.
///
/// `FutureProvider` e não `Stream`: isto é lido por quem ainda não tem
/// conta, muda uma vez por dia, e um listener aberto num ecrã público
/// seria pagar uma ligação permanente por cada pessoa que abre a app
/// para ver o horário.
final publicScheduleProvider =
    FutureProvider.autoDispose<PublicSchedule>((ref) {
  final tenantId = ref.watch(tenantAppConfigProvider).tenantId;
  return ref.watch(publicScheduleRepositoryProvider).getSchedule(tenantId);
});

/// Morada, contactos, horário e política de privacidade do estúdio.
///
/// Lê-se sem sessão (é o que a vitrina mostra a quem ainda não tem
/// conta) e é o mesmo provider que o ecrã de consentimento usa para
/// ligar à política — ver `StudioInfo`.
final studioInfoProvider = FutureProvider.autoDispose<StudioInfo>((ref) {
  final tenantId = ref.watch(tenantAppConfigProvider).tenantId;
  return ref.watch(publicScheduleRepositoryProvider).getStudioInfo(tenantId);
});

final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return FirebaseAccountRepository(
    ref.watch(firestoreProvider),
    ref.watch(functionsProvider),
  );
});

/// Fonte única de verdade de "quem está autenticado, em que tenant, com
/// que roles" (Platform Foundation §9 — CurrentUser/CurrentTenant/
/// CurrentRole). `null` cobre tanto "sem sessão" como "sessão sem claims
/// utilizáveis ainda" — ver AuthRepository.authStateChanges().
final currentAppUserProvider = StreamProvider<AppUser?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// UC22 — só faz sentido perguntar isto quando já há um [AppUser]
/// resolvido. `autoDispose` porque isto só interessa durante o fluxo de
/// login/AuthGate, não deve ficar em memória depois de decidido.
final hasTemporaryPasswordProvider = StreamProvider.autoDispose<bool>((ref) {
  final appUser = ref.watch(currentAppUserProvider).valueOrNull;
  if (appUser == null) return Stream.value(false);
  return ref
      .watch(accountRepositoryProvider)
      .watchHasTemporaryPassword(appUser);
});

/// Se o Gestor desligou a conta desta pessoa da equipa. Ver
/// [AccountRepository.watchIsDeactivated].
final isDeactivatedProvider = StreamProvider.autoDispose<bool>((ref) {
  final appUser = ref.watch(currentAppUserProvider).valueOrNull;
  // Nem chega a perguntar por um aluno: só a equipa é desligada assim.
  if (appUser == null || !(appUser.isManager || appUser.isInstructor)) {
    return Stream.value(false);
  }
  return ref.watch(accountRepositoryProvider).watchIsDeactivated(appUser);
});

final signInWithMemberNumberUseCaseProvider =
    Provider<SignInWithMemberNumberUseCase>((ref) {
  return SignInWithMemberNumberUseCase(ref.watch(authRepositoryProvider));
});

final completeTemporaryPasswordChangeUseCaseProvider =
    Provider<CompleteTemporaryPasswordChangeUseCase>((ref) {
  return CompleteTemporaryPasswordChangeUseCase(
    ref.watch(accountRepositoryProvider),
  );
});

/// As regras de marcação do estúdio. Uma subscrição só, partilhada por
/// todos os providers abaixo — cada um fazia a sua leitura do mesmo
/// documento, e cada uma esperava pela rede.
///
/// Depende da sessão porque as Rules também: sem isto, o listener cortado
/// ao sair ficava em erro, e o utilizador seguinte herdava-o.
///
/// NÃO é `autoDispose`: os dois ecrãs de marcar leem isto, e refazê-lo a
/// cada navegação entre separadores era uma leitura por toque numa
/// definição que muda uma vez por ano.
final bookingPolicyProvider = StreamProvider<BookingPolicy>((ref) {
  ref.watch(currentAppUserProvider.select((user) => user.valueOrNull?.uid));
  final tenantId = ref.watch(tenantAppConfigProvider).tenantId;
  return ref.watch(tenantRepositoryProvider).watchBookingPolicy(tenantId);
});

/// Fase 4 — "antecedência mínima para cancelar", único valor por
/// tenant.
final minCancellationNoticeHoursProvider =
    FutureProvider.autoDispose<int>((ref) async {
  final policy = await ref.watch(bookingPolicyProvider.future);
  return policy.minCancellationNoticeHours;
});

/// Fase 11 — o serviço que representa o treino livre neste estúdio.
///
/// `null` = ainda não foi escolhido nas Definições. Os ecrãs de treino
/// livre tratam esse caso dizendo o que falta, em vez de pedirem um
/// serviço a cada passo — que era o que faziam antes.
final freeTrainingServiceIdProvider =
    FutureProvider.autoDispose<String?>((ref) async {
  final policy = await ref.watch(bookingPolicyProvider.future);
  return policy.freeTrainingServiceId;
});

/// Fase 11 — antecedência do lembrete da aula (`0` = desligado).
final sessionReminderHoursProvider = StreamProvider.autoDispose<int>((ref) {
  final tenantId = ref.watch(tenantAppConfigProvider).tenantId;
  return ref
      .watch(tenantRepositoryProvider)
      .watchSessionReminderHours(tenantId);
});

/// Quantos dias para a frente o aluno consegue marcar. `0` = sem
/// limite. Ver [TenantRepository.setBookingHorizonDays].
final bookingHorizonDaysProvider = FutureProvider<int>((ref) async {
  final policy = await ref.watch(bookingPolicyProvider.future);
  return policy.bookingHorizonDays;
});

/// Fase 8 (auditoria funcional) — "antecedência mínima para marcar",
/// irmã de [minCancellationNoticeHoursProvider] mas para o lado
/// oposto do booking (marcar, não cancelar).
final minBookingNoticeMinutesProvider =
    FutureProvider.autoDispose<int>((ref) async {
  final policy = await ref.watch(bookingPolicyProvider.future);
  return policy.minBookingNoticeMinutes;
});
