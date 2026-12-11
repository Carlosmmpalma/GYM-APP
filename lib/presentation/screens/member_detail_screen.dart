import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/utils/firebase_error_text.dart';
import '../../application/providers/booking_providers.dart';
import '../../application/providers/plan_providers.dart';
import '../../domain/entities/member_summary.dart';
import '../../domain/entities/plan.dart';
import '../../domain/entities/subscription.dart';
import '../../repositories/usage_repository.dart';
import '../../application/providers/privacy_providers.dart';
import '../../core/theme/app_colors.dart';
import '../widgets/design_system.dart';
import '../widgets/status_pills.dart';
import '../widgets/personal_data_fields.dart';
import '../widgets/manager_account_actions.dart';
import 'assign_subscription_screen.dart';
import '../widgets/avatar_upload_button.dart';
import '../widgets/person_avatar.dart';
import '../../core/utils/text_format.dart';
import '../../core/utils/iso_week.dart';

/// Um serviço ao qual uma subscription dá acesso, já resolvido (id +
/// nome) — usado só para o picker de "Recalcular utilização" abaixo
/// (task #63, fora do plano de fases: `recalculateUsage.ts` existia
/// desde a Fase 4 mas não tinha nenhuma UI a chamá-lo).
typedef _ServiceEntry = ({String id, String name});

/// Detalhe de um membro: todas as subscriptions (ativas E histórico —
/// ao contrário da secção inline em `AssignSubscriptionScreen`, que só
/// mostra ativas), com o Plano/Services resolvidos por nome. Pedido
/// pelo Carlos depois de testar a Fase 3 ("ver os planos de cada
/// utilizador") — não está atribuído a nenhuma fase do guia.
class MemberDetailScreen extends ConsumerWidget {
  const MemberDetailScreen({super.key, required this.member});

  final MemberSummary member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subscriptionsAsync =
        ref.watch(memberSubscriptionsProvider(member.uid));
    final plansAsync = ref.watch(plansProvider);
    final servicesAsync = ref.watch(servicesProvider);
    // Mesmo raciocínio de `currentPlan` em `plan_detail_screen.dart`:
    // `member` é a cópia imutável de quando `ManageMembersScreen`
    // construiu este ecrã — resolve pelo `membersProvider` ao vivo para
    // o toggle de ativo/inativo refletir o valor real.
    final currentMember = ref.watch(membersProvider).valueOrNull?.firstWhere(
              (m) => m.uid == member.uid,
              orElse: () => member,
            ) ??
        member;

    return Scaffold(
      appBar: AppBar(title: Text(currentMember.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  PersonAvatar(
                    name: currentMember.name,
                    photoUrl: currentMember.photoUrl,
                    size: 48,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nº de sócio: ${currentMember.memberNumber}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        // O Gestor põe a foto por quem não a põe
                        // sozinho — que vai ser a maior parte das
                        // pessoas, sobretudo no primeiro mês.
                        AvatarUploadButton(
                          userId: currentMember.uid,
                          hasPhoto: currentMember.photoPath != null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _EditMemberProfileCard(member: currentMember),
          const SizedBox(height: 8),
          // Desativar, nunca eliminar — o uid continua referenciado
          // por subscriptions/bookings já feitos; apagar a conta
          // partiria esse histórico. Escreve `status` (Firestore),
          // não mexe na conta do Firebase Auth (login continua a
          // funcionar; é uma decisão de negócio, não bloqueio técnico
          // de acesso — Rules/login mais fino fica para quando for
          // pedido).
          Card(
            child: SwitchListTile(
              title: const Text('Membro ativo'),
              subtitle: Text(
                currentMember.active
                    ? 'Pode marcar aulas e receber planos novos.'
                    : 'Inativo — não consegue marcar aulas. O histórico '
                        'mantém-se.',
              ),
              value: currentMember.active,
              onChanged: (value) async {
                try {
                  await ref.read(memberRepositoryProvider).setMemberActive(
                        memberId: currentMember.uid,
                        active: value,
                      );
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(userFacingError(e,
                            fallback:
                                'Não foi possível atualizar o membro. Tenta outra vez.'))),
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 24),
          Text('Planos', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          // Aqui, e não num botão flutuante: flutuava por cima do ecrã
          // todo e tapava o "Guardar dados" de quem só vinha corrigir um
          // telefone.
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      AssignSubscriptionScreen(initialMember: member),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Atribuir novo plano'),
            ),
          ),
          const SizedBox(height: 12),
          plansAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) => ErrorState(error: error, compact: true),
            data: (plans) => servicesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => ErrorState(error: error, compact: true),
              data: (services) => subscriptionsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stack) =>
                    ErrorState(error: error, compact: true),
                data: (subscriptions) {
                  if (subscriptions.isEmpty) {
                    return const Text(
                      'Este membro ainda não teve nenhum plano atribuído.',
                    );
                  }
                  // Mais recente primeiro — startDate é o único campo
                  // temporal garantido em todas (endDate é opcional).
                  final sorted = [...subscriptions]
                    ..sort((a, b) => b.startDate.compareTo(a.startDate));
                  final plansById = {for (final p in plans) p.id: p};
                  final servicesById = {for (final s in services) s.id: s};

                  // Cancelar um plano e voltar a atribuir o mesmo é
                  // rotina — corrigir um preço, retomar depois de uma
                  // pausa longa. Com tudo numa lista só, o resultado
                  // era "Aulas de Grupo" três vezes seguidas, e o
                  // Gestor tinha de ler a etiqueta de estado de cada
                  // uma para perceber qual conta. As canceladas/
                  // expiradas não desaparecem (são o histórico
                  // financeiro do membro), mas saem da frente.
                  final current = sorted
                      .where((s) =>
                          s.status == SubscriptionStatus.active ||
                          s.status == SubscriptionStatus.paused)
                      .toList();
                  final past =
                      sorted.where((s) => !current.contains(s)).toList();

                  Widget tile(Subscription subscription) => _SubscriptionTile(
                        // Ver nota em `book_training_screen.dart`.
                        key: ValueKey(subscription.id),
                        subscription: subscription,
                        plan: plansById[subscription.planId],
                        services: subscription.activeServiceIds
                            .map((id) => servicesById[id]?.name)
                            .whereType<String>()
                            .toList(),
                        // Só entram serviços que ainda existem como doc
                        // `services/{id}` — um serviço eliminado
                        // (agora possível, quando nada o referencia)
                        // deixaria aqui um id solto em vez de um nome.
                        recalculableServices: subscription.activeServiceIds
                            .where(servicesById.containsKey)
                            .map((id) => (id: id, name: servicesById[id]!.name))
                            .toList(),
                      );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (current.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('Sem nenhum plano ativo neste momento.'),
                        )
                      else
                        ...current.map(tile),
                      if (past.isNotEmpty)
                        Theme(
                          // Sem isto o `ExpansionTile` desenha divisores
                          // que cortam a secção ao meio.
                          data: Theme.of(context)
                              .copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: EdgeInsets.zero,
                            title: Text(
                              past.length == 1
                                  ? 'Histórico (1 plano anterior)'
                                  : 'Histórico (${past.length} planos anteriores)',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            children: past.map(tile).toList(),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          ResetPasswordTile(
            userId: member.uid,
            displayName: member.name,
          ),
          const SizedBox(height: 24),
          _DangerZone(member: member),
        ],
      ),
    );
  }
}

/// Pedido pelo Carlo depois de testar "Criar utilizador": até aqui, o
/// Gestor não tinha NENHUMA forma de editar nome/contactos/dados
/// pessoais de um membro depois de criado — só o toggle ativo/inativo.
/// Escrita direta (`updateMemberProfile`, já permitida por
/// `firestore.rules` a qualquer Manager); mesmo espírito de
/// `MyProfileScreen`, mas aqui é o Gestor a editar QUALQUER membro, com
/// mais campos.
class _EditMemberProfileCard extends ConsumerStatefulWidget {
  const _EditMemberProfileCard({required this.member});

  final MemberSummary member;

  @override
  ConsumerState<_EditMemberProfileCard> createState() =>
      _EditMemberProfileCardState();
}

class _EditMemberProfileCardState
    extends ConsumerState<_EditMemberProfileCard> {
  late final _nameController = TextEditingController(text: widget.member.name);
  late final _phoneController =
      TextEditingController(text: widget.member.phone);
  late final _emailController =
      TextEditingController(text: widget.member.email);
  late final _addressController =
      TextEditingController(text: widget.member.address);
  late final _nifController = TextEditingController(text: widget.member.nif);
  late final _emergencyContactController =
      TextEditingController(text: widget.member.emergencyContact);
  late DateTime? _birthDate = widget.member.birthDate;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _nifController.dispose();
    _emergencyContactController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(memberRepositoryProvider).updateMemberProfile(
            memberId: widget.member.uid,
            name: _nameController.text.trim(),
            phone: _phoneController.text.trim(),
            email: _emailController.text.trim(),
            birthDate: _birthDate,
            address: _addressController.text.trim(),
            nif: _nifController.text.trim(),
            emergencyContact: _emergencyContactController.text.trim(),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dados atualizados.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível guardar. Tenta outra vez.'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Dados pessoais',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Nome completo'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailController,
              decoration: const InputDecoration(labelText: 'Email de contacto'),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 12),
            PersonalDataFields(
              phoneController: _phoneController,
              addressController: _addressController,
              nifController: _nifController,
              emergencyContactController: _emergencyContactController,
              birthDate: _birthDate,
              onBirthDateChanged: (date) => setState(() => _birthDate = date),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Guardar dados'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubscriptionTile extends ConsumerStatefulWidget {
  const _SubscriptionTile({
    super.key,
    required this.subscription,
    required this.plan,
    required this.services,
    required this.recalculableServices,
  });

  final Subscription subscription;
  final Plan? plan;
  final List<String> services;
  final List<_ServiceEntry> recalculableServices;

  @override
  ConsumerState<_SubscriptionTile> createState() => _SubscriptionTileState();
}

class _SubscriptionTileState extends ConsumerState<_SubscriptionTile> {
  bool _recalculating = false;

  /// Task #63 — `recalculateUsage.ts` existe desde a Fase 4 mas nunca
  /// teve nenhuma UI a chamá-lo; era uma Cloud Function invocável "às
  /// cegas". Ferramenta de operação do Gestor: reconstrói o read model
  /// `usage/{...}` a partir dos bookings reais deste membro+serviço —
  /// útil, por exemplo, depois de um cancelamento manual direto no
  /// Firestore (fora da app) ou para confirmar que a barra "X/Y esta
  /// semana" do aluno está correta.
  Future<void> _recalculate(BuildContext context) async {
    final entries = widget.recalculableServices;
    if (entries.isEmpty) return;

    _ServiceEntry? chosen = entries.length == 1 ? entries.first : null;
    chosen ??= await showDialog<_ServiceEntry>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Recontar as aulas de que serviço?'),
        children: entries
            .map(
              (entry) => SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(entry),
                child: Text(entry.name),
              ),
            )
            .toList(),
      ),
    );
    if (chosen == null || !mounted) return;
    final target = chosen;

    // `_recalculating` só cobre a chamada de rede (o spinner do botão),
    // nunca o tempo em que o diálogo de resultado fica aberto — um
    // `CircularProgressIndicator` indeterminado ainda a animar por
    // baixo do diálogo faz o `pumpAndSettle()` do teste nunca
    // estabilizar (bug real apanhado por um `flutter test` a sério,
    // não pelo balanço de chavetas). Por isso a chamada + o `setState`
    // que a desliga ficam isolados do `showDialog` abaixo.
    setState(() => _recalculating = true);
    List<UsageRecalculationEntry> result;
    try {
      result = await ref.read(usageRepositoryProvider).recalculateUsage(
            memberId: widget.subscription.memberId,
            serviceId: target.id,
          );
    } catch (e) {
      if (mounted) setState(() => _recalculating = false);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível recalcular. Tenta outra vez.'))),
      );
      return;
    }
    if (mounted) setState(() => _recalculating = false);
    if (!context.mounted) return;

    if (result.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Nada para recalcular — este membro nunca teve marcações de '
            '${target.name}.',
          ),
        ),
      );
      return;
    }

    final sorted = [...result]..sort((a, b) => a.period.compareTo(b.period));
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Aulas recontadas — ${target.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: sorted
                .map((e) => Text(
                    '${_weekLabel(e.period)}: ${plural(e.used, 'aula', 'aulas')}'))
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  /// "2026-W50" é a chave interna da semana. Quem lê quer a data.
  String _weekLabel(String period) {
    final match = RegExp(r'^(\d{4})-W(\d{2})$').firstMatch(period);
    if (match == null) return period;
    // O dia 4 de janeiro está sempre na semana 1 (ISO 8601).
    final monday = isoWeekRange(DateTime(int.parse(match[1]!), 1, 4)).start;
    final start = DateTime(
        monday.year, monday.month, monday.day + 7 * (int.parse(match[2]!) - 1));
    return 'Semana de ${DateFormat('d MMM', 'pt_PT').format(start)}';
  }

  @override
  Widget build(BuildContext context) {
    final subscription = widget.subscription;
    final plan = widget.plan;
    final services = widget.services;
    final dateFormat = DateFormat('d MMM yyyy', 'pt_PT');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    plan?.name ?? 'Plano',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                SubscriptionStatusPill(subscription.status),
              ],
            ),
            const SizedBox(height: 4),
            Text('Serviços: ${services.isEmpty ? '—' : services.join(', ')}'),
            const SizedBox(height: 4),
            Text(
              '${formatMoney(subscription.agreedPrice, currency: subscription.currency)} '
              '· desde ${dateFormat.format(subscription.startDate)}'
              '${subscription.endDate != null ? ' até ${dateFormat.format(subscription.endDate!)}' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (widget.recalculableServices.isNotEmpty) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed:
                      _recalculating ? null : () => _recalculate(context),
                  icon: _recalculating
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 16),
                  label: const Text('Recontar aulas da semana'),
                ),
              ),
            ],
            const Divider(height: 20),
            _SubscriptionStatusActions(subscription: subscription),
          ],
        ),
      ),
    );
  }
}

/// Fase 11 — mudar o estado de uma subscrição.
///
/// Lacuna encontrada a rever os poderes do Gestor: dava para atribuir
/// um plano e nunca para lhe mexer. Além de um aluno que saía ficar com
/// plano ativo para sempre, havia um beco sem saída: o ecrã de
/// atribuição diz "para trocar de nível, cancela primeiro o plano
/// atual" — e não existia forma nenhuma de o cancelar. Trocar alguém de
/// Standard para Plus exigia um developer.
class _SubscriptionStatusActions extends ConsumerStatefulWidget {
  const _SubscriptionStatusActions({required this.subscription});

  final Subscription subscription;

  @override
  ConsumerState<_SubscriptionStatusActions> createState() =>
      _SubscriptionStatusActionsState();
}

class _SubscriptionStatusActionsState
    extends ConsumerState<_SubscriptionStatusActions> {
  bool _busy = false;

  Future<void> _setStatus(SubscriptionStatus status) async {
    if (status == SubscriptionStatus.cancelled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Cancelar este plano'),
          content: const Text(
            'O membro deixa de poder marcar sessões dos serviços deste '
            'plano.\n\n'
            'As marcações que já tem NÃO são canceladas — tinha o direito '
            'quando as fez. Para o tirar de uma sessão concreta, usa a '
            'ficha dessa sessão.',
            style: TextStyle(fontSize: 13, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Cancelar plano'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _busy = true);
    try {
      await ref.read(subscriptionRepositoryProvider).updateSubscriptionStatus(
            subscriptionId: widget.subscription.id,
            status: status,
          );
      ref.invalidate(memberSubscriptionsProvider(widget.subscription.memberId));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível mudar o plano. Tenta outra vez.'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: EdgeInsets.all(8),
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final status = widget.subscription.status;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 4,
      children: [
        if (status == SubscriptionStatus.active) ...[
          TextButton.icon(
            onPressed: () => _setStatus(SubscriptionStatus.paused),
            icon: const Icon(Icons.pause_circle_outline, size: 16),
            label: const Text('Pausar'),
          ),
          TextButton.icon(
            onPressed: () => _setStatus(SubscriptionStatus.cancelled),
            icon: const Icon(Icons.cancel_outlined, size: 16),
            label: const Text('Cancelar'),
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
          ),
        ] else if (status == SubscriptionStatus.paused) ...[
          TextButton.icon(
            onPressed: () => _setStatus(SubscriptionStatus.active),
            icon: const Icon(Icons.play_circle_outline, size: 16),
            label: const Text('Retomar'),
          ),
          TextButton.icon(
            onPressed: () => _setStatus(SubscriptionStatus.cancelled),
            icon: const Icon(Icons.cancel_outlined, size: 16),
            label: const Text('Cancelar'),
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
          ),
        ] else
          // Cancelado/expirado: reativar em vez de obrigar a criar outro
          // do zero, que perderia o preço acordado e a data de início.
          TextButton.icon(
            onPressed: () => _setStatus(SubscriptionStatus.active),
            icon: const Icon(Icons.restart_alt, size: 16),
            label: const Text('Reativar'),
          ),
      ],
    );
  }
}

/// Fase 11 (RGPD, artigo 17.º) — apagar os dados de um membro.
///
/// Fica no fim da ficha, atrás de um diálogo que exige escrever o
/// número de sócio: é irreversível e não tem "desfazer". Ver
/// `deleteMemberData.ts` sobre porque é o Gestor a fazê-lo (verificação
/// de identidade, artigo 12.º, n.º 6) e porque os registos de pagamento
/// são anonimizados em vez de apagados (retenção fiscal).
class _DangerZone extends ConsumerStatefulWidget {
  const _DangerZone({required this.member});

  final MemberSummary member;

  @override
  ConsumerState<_DangerZone> createState() => _DangerZoneState();
}

class _DangerZoneState extends ConsumerState<_DangerZone> {
  bool _deleting = false;

  Future<void> _confirmAndDelete() async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apagar dados deste membro'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vais apagar definitivamente o perfil, avaliações, plano de '
              'treino, marcações e a conta de acesso de '
              '${widget.member.name}. Não há forma de recuperar.\n\n'
              'Os registos de pagamento ficam guardados sem o nome '
              'associado — a lei obriga o estúdio a manter a '
              'contabilidade.\n\n'
              'Escreve o número de sócio (${widget.member.memberNumber}) '
              'para confirmar:',
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'Nº de sócio'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      final report = await ref.read(privacyRepositoryProvider).deleteMemberData(
            memberId: widget.member.uid,
            // A validação a sério é do lado do servidor — este texto é
            // só o que o Gestor escreveu.
            confirmMemberNumber: controller.text.trim(),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${plural(report.totalDeleted, 'registo apagado', 'registos apagados')}. '
            '${plural(report.anonymizedPaymentRecords, 'pagamento fica', 'pagamentos ficam')} '
            'guardado sem nome, porque a lei obriga.',
          ),
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível apagar. Tenta outra vez.'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('RGPD'),
        const SizedBox(height: 8),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Se este membro pedir o apagamento dos seus dados (RGPD, '
                'artigo 17.º), confirma primeiro a identidade dele em '
                'pessoa. Depois de apagar não há como recuperar.',
                style: TextStyle(
                  color: AppColors.mute,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _deleting ? null : _confirmAndDelete,
                icon: const Icon(Icons.delete_forever_outlined, size: 18),
                label: Text(
                  _deleting ? 'A apagar...' : 'Apagar dados deste membro',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.red,
                  side: const BorderSide(color: AppColors.red),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
