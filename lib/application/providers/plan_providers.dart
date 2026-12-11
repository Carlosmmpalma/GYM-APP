import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/member_summary.dart';
import '../../domain/entities/plan.dart';
import '../../domain/entities/plan_service.dart';
import '../../domain/entities/service.dart';
import '../../domain/entities/subscription.dart';
import '../../domain/entities/usage_rule.dart';
import '../../infrastructure/firebase/firebase_member_repository.dart';
import '../../infrastructure/firebase/firebase_plan_repository.dart';
import '../../repositories/member_repository.dart';
import '../../repositories/plan_repository.dart';
import 'booking_providers.dart';
import 'firebase_providers.dart';
import 'tenant_context_providers.dart';
import '../../infrastructure/firebase/firebase_catalogue_admin_repository.dart';
import '../../repositories/catalogue_admin_repository.dart';
import 'admin_providers.dart';

final catalogueAdminRepositoryProvider =
    Provider<CatalogueAdminRepository>((ref) {
  return FirebaseCatalogueAdminRepository(ref.watch(functionsProvider));
});

final planRepositoryProvider = Provider<PlanRepository>((ref) {
  return FirebasePlanRepository(
    ref.watch(firestoreProvider),
    ref.watch(functionsProvider),
    ref.watch(tenantAppConfigProvider).tenantId,
  );
});

final memberRepositoryProvider = Provider<MemberRepository>((ref) {
  return FirebaseMemberRepository(
    ref.watch(firestoreProvider),
    ref.watch(tenantAppConfigProvider).tenantId,
  );
});

final plansProvider = StreamProvider<List<Plan>>((ref) {
  return ref.watch(planRepositoryProvider).watchPlans();
});

/// Só o NÚMERO de membros ativos, para o painel do Gestor.
///
/// Ver `MemberRepository.countActiveMembers`: o painel é o primeiro
/// ecrã que um Gestor vê, e mostrava dois números lendo as coleções
/// inteiras. Quem for depois a Gestão › Membros paga a lista nessa
/// altura, que é quando ela serve para alguma coisa.
final activeMemberCountProvider = FutureProvider.autoDispose<int>((ref) {
  return ref.watch(memberRepositoryProvider).countActiveMembers();
});

final membersProvider = StreamProvider<List<MemberSummary>>((ref) {
  return ref.watch(memberRepositoryProvider).watchMembers();
});

/// UC02 — o próprio membro a ver/editar o seu perfil (`MyProfileScreen`).
/// `.family` por uid em vez de derivar de `currentAppUserProvider`
/// diretamente: mantém o provider testável sem depender de sessão real.
final memberProfileProvider =
    StreamProvider.autoDispose.family<MemberSummary?, String>((ref, uid) {
  return ref.watch(memberRepositoryProvider).watchMember(uid);
});

/// Os serviços de um Plan e o limite de cada um.
///
/// Era um `FutureProvider` (um `get()` por visita), na ideia de que a
/// gestão não precisa de tempo real. Só que é também daqui que o ALUNO
/// sabe quantas sessões lhe restam e o que perde ao cancelar — e um
/// `get()` espera sempre pela rede, mesmo com a resposta no telemóvel.
/// O `autoDispose` fecha a subscrição com o ecrã.
final planServicesProvider =
    StreamProvider.autoDispose.family<List<PlanService>, String>((ref, planId) {
  return ref.watch(planRepositoryProvider).watchPlanServices(planId);
});

/// Fase 3 (UC26) — TODOS os Services do tenant (ativos e inativos), para
/// `ManageServicesScreen`. `serviceRepositoryProvider` já existe em
/// `booking_providers.dart` desde a Fase 2 (`getActiveServices()`, usado
/// no fluxo de booking); este provider reaproveita o mesmo repository,
/// só adiciona a visão sem filtro que a gestão precisa.
final servicesProvider = StreamProvider<List<Service>>((ref) {
  return ref.watch(serviceRepositoryProvider).watchServices();
});

/// Pedido pelo Carlos depois de testar a Fase 3: nem `AssignSubscriptionScreen`
/// nem nenhum outro ecrã mostravam os planos que um membro já tem — só se
/// descobria um conflito depois de tentar submeter. `subscriptionRepositoryProvider`
/// já expõe `watchMemberSubscriptions()` desde a Fase 3; só faltava um
/// provider Riverpod `.family` para o usar por `memberId` a partir da UI.
final memberSubscriptionsProvider = StreamProvider.autoDispose
    .family<List<Subscription>, String>((ref, memberId) {
  return ref
      .watch(subscriptionRepositoryProvider)
      .watchMemberSubscriptions(memberId);
});

/// Fase 11 — os serviços a que o utilizador autenticado tem MESMO
/// direito hoje.
///
/// Um aluno via o horário inteiro do ginásio e só descobria que não
/// podia marcar Pilates ao tocar em "Marcar" e receber um erro. Isto é
/// mau de duas formas: obriga a tentar para saber, e mostra como oferta
/// aquilo que na verdade é uma venda por fazer.
///
/// Deriva das MESMAS subscrições que o servidor consulta
/// (`resolveEligibility` faz `status == active` +
/// `activeServiceIds array-contains`) — de propósito. Se a UI filtrasse
/// por outro critério, haveria sempre um caso em que mostra o que a
/// Cloud Function recusa, ou esconde o que ela aceitaria.
///
/// Nota sobre o que isto NÃO é: não substitui a validação do servidor,
/// que continua a ser a única que conta (`createBooking`/
/// `bookFreeTrainingSlot` verificam elegibilidade, capacidade e limite
/// semanal dentro de uma transação). Isto só evita mostrar portas
/// fechadas.
///
/// Conjunto VAZIO e `null` querem dizer coisas diferentes: vazio é "não
/// tem direito a nada" (mostra-se o estado próprio); `null`, enquanto
/// carrega, evita esconder o horário todo por um instante.
final myEligibleServiceIdsProvider =
    StreamProvider.autoDispose<Set<String>>((ref) {
  final appUser = ref.watch(currentAppUserProvider).valueOrNull;
  if (appUser == null) return Stream.value(const <String>{});

  return ref
      .watch(subscriptionRepositoryProvider)
      .watchMemberSubscriptions(appUser.uid)
      .map((subscriptions) {
    // `grantsAccessAt` e não `isActive`: um plano com data de fim já
    // passada continua com `status: active` na base de dados, e
    // durante muito tempo continuava a dar acesso por causa disso.
    final now = DateTime.now();
    return {
      for (final subscription in subscriptions)
        if (subscription.grantsAccessAt(now)) ...subscription.activeServiceIds,
    };
  });
});

/// Fase 4 story 7 — a [UsageRule] aplicável a um membro+serviço, para
/// `book_training_screen.dart` decidir se mostra a barra "X/Y sessões
/// esta semana" (só quando `!rule.isUnlimited`). Só para DISPLAY — não
/// é a fonte de verdade da validação, que é sempre a Cloud Function
/// `createBooking`, que faz a mesma pesquisa outra vez. `null` quando o
/// membro não tem nenhuma subscription ativa que dê acesso a este
/// serviço (o mesmo caso que bloqueia o booking com
/// `NotEligibleForServiceException`).
///
/// Deriva da subscrição que o resto da app já tem aberta, em vez de
/// fazer duas leituras em fila só para isto. E usa `grantsAccessAt`,
/// como o servidor: antes, um plano já terminado podia ser o escolhido.
final applicableUsageRuleProvider = FutureProvider.autoDispose
    .family<UsageRule?, ({String memberId, String serviceId})>(
        (ref, args) async {
  final subscriptions =
      await ref.watch(memberSubscriptionsProvider(args.memberId).future);
  final now = DateTime.now();
  final planId = subscriptions
      .where((s) =>
          s.grantsAccessAt(now) && s.activeServiceIds.contains(args.serviceId))
      .firstOrNull
      ?.planId;
  if (planId == null) return null;

  final planServices = await ref.watch(planServicesProvider(planId).future);
  for (final planService in planServices) {
    if (planService.serviceId == args.serviceId && planService.enabled) {
      return planService.usage;
    }
  }
  return null;
});

/// Fase 5 (UC08-A fechado) — membros elegíveis para um serviço (têm uma
/// subscription ativa que dá acesso a ele), para o picker de
/// pré-atribuição em `ManageSeriesScreen`. Cruza
/// `watchEligibleMemberIds` (só ids) com `membersProvider` (para
/// mostrar nomes) — mesmo raciocínio de `memberSubscriptionsProvider`
/// acima: nenhum ecrã anterior precisava disto, por isso não existia
/// nenhum provider que já desse a lista de membros filtrada por
/// elegibilidade a um serviço.
/// Os alunos que o utilizador atual deve ver.
///
/// O Gestor vê todos — é ele que gere o estúdio. Um **Instrutor** passa
/// a ver só os alunos que contrataram algum dos serviços que ele
/// leciona (`staff.serviceIds`).
///
/// Não existe no domínio uma relação "aluno → instrutor": um aluno
/// contrata um SERVIÇO, e o instrutor leciona serviços. Isso é o que
/// define "os meus alunos", e é a leitura mais próxima do que o mockup
/// pedia ("só alunos com serviço na tua modalidade") sem inventar uma
/// atribuição que ninguém faria à mão.
///
/// ⚠️ **Isto é âmbito, não segurança.** As Security Rules deixam
/// qualquer Instrutor ler qualquer membro do tenant (`members`, `allow
/// read: if isInstructor(...)`). Filtrar aqui tira o ruído e evita o
/// acesso acidental; não impede o deliberado. Tornar isto uma barreira
/// a sério obrigaria a denormalizar os serviços contratados no
/// documento do membro, para a Rule os poder comparar sem um `get()`
/// por documento — assinalado, não escondido.
final visibleMembersProvider = StreamProvider<List<MemberSummary>>((ref) {
  final appUser = ref.watch(currentAppUserProvider).valueOrNull;
  final members = ref.watch(membersProvider).valueOrNull ?? const [];

  if (appUser == null) return Stream.value(const <MemberSummary>[]);
  if (appUser.isManager) return Stream.value(members);

  final me = (ref.watch(staffProvider).valueOrNull ?? const [])
      .where((s) => s.uid == appUser.uid)
      .firstOrNull;
  final myServices = me?.serviceIds ?? const <String>{};

  return ref
      .watch(subscriptionRepositoryProvider)
      .watchEligibleMemberIdsForServices(myServices)
      .map((ids) => members.where((m) => ids.contains(m.uid)).toList());
});

/// Se o Instrutor atual não tem serviços atribuídos.
///
/// `visibleMembersProvider` devolve lista vazia em dois casos muito
/// diferentes: o estúdio não tem alunos, ou o Instrutor não tem âmbito
/// nenhum. Vistos do ecrã são indistinguíveis, e a diferença é tudo:
/// no primeiro caso não há nada a fazer, no segundo falta o Gestor
/// atribuir os serviços.
///
/// Isto custou uma ida e volta com o cliente: 79 alunos ativos na base
/// de dados, o Instrutor a ver "Sem alunos ativos", e duas pessoas a
/// conferir o Firestore à procura de dados que lá estavam o tempo todo.
///
/// `false` para o Gestor — ele vê todos os alunos e a pergunta não se
/// lhe aplica.
final instructorWithoutServicesProvider = Provider<bool>((ref) {
  final appUser = ref.watch(currentAppUserProvider).valueOrNull;
  if (appUser == null || appUser.isManager) return false;

  final staff = ref.watch(staffProvider).valueOrNull;
  // Ainda a carregar: não afirmar que não tem serviços, senão a
  // mensagem errada pisca antes de os dados chegarem.
  if (staff == null) return false;

  final me = staff.where((s) => s.uid == appUser.uid).firstOrNull;
  return me != null && me.serviceIds.isEmpty;
});

final eligibleMembersProvider = StreamProvider.autoDispose
    .family<List<MemberSummary>, String>((ref, serviceId) {
  final eligibleIdsAsync = ref
      .watch(subscriptionRepositoryProvider)
      .watchEligibleMemberIds(serviceId);
  final membersAsync = ref.watch(membersProvider);

  return eligibleIdsAsync.map((eligibleIds) {
    final members = membersAsync.valueOrNull ?? const <MemberSummary>[];
    return members.where((m) => eligibleIds.contains(m.uid)).toList();
  });
});
