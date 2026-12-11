import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/firebase_error_text.dart';
import '../../application/providers/booking_providers.dart';
import '../../application/providers/plan_providers.dart';
import '../../domain/entities/session_occurrence.dart';
import '../../domain/entities/session_series.dart';
import '../widgets/assign_scope_dialog.dart';
import '../widgets/design_system.dart';
import '../widgets/occurrence_dialogs.dart';
import 'manage_series_screen.dart';
import 'occurrence_detail_screen.dart';
import '../../repositories/catalogue_admin_repository.dart';
import '../widgets/catalogue_delete.dart';
import '../../application/providers/modality_providers.dart';
import '../widgets/class_name.dart';
import '../../core/utils/text_format.dart';
import '../../domain/entities/service.dart';

/// Fase 5 — "ajustar uma semana da série": resumo da [SessionSeries] +
/// lista das ocorrências já materializadas (`seriesOccurrencesProvider`),
/// cada uma editável/cancelável isoladamente sem afetar a série
/// (Firestore Data Model v1 §22). Também onde o Gestor cancela a série
/// inteira (futuras ocorrências cascata, passadas intocadas) e força
/// uma geração imediata sem esperar pelo cron diário.
class SeriesDetailScreen extends ConsumerWidget {
  const SeriesDetailScreen({super.key, required this.series});

  final SessionSeries series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(servicesProvider);
    final occurrencesAsync = ref.watch(seriesOccurrencesProvider(series.id));
    final servicesById = <String, Service>{
      for (final s in servicesAsync.valueOrNull ?? const <Service>[]) s.id: s,
    };
    final serviceName = classNameOf(
      modalityId: series.modalityId,
      serviceId: series.serviceId,
      modalitiesById:
          modalitiesByIdOf(ref.watch(modalitiesProvider).valueOrNull),
      servicesById: servicesById,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(serviceName),
        actions: [
          // A ação destrutiva vive no detalhe, não na lista: é aqui que
          // se está a olhar para o que se vai eliminar, e é aqui que um
          // toque errado custa menos.
          CatalogueRowMenu(
            kind: CatalogueKind.series,
            id: series.id,
            name: '$serviceName · ${series.startTime}',
            // Eliminado o que este ecrã mostra, não há ecrã.
            onDeleted: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${weekdayName(series.dayOfWeek)} · ${series.startTime} · '
                    '${series.durationMinutes} min · ${series.capacityLabel}',
                  ),
                  const SizedBox(height: 4),
                  Text(series.isActive
                      ? 'Repete-se todas as semanas'
                      : 'Cancelada — já não se repete'),
                  if (series.preAssignedMemberIds.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      series.preAssignedMemberIds.length == 1
                          ? '1 pessoa fica inscrita todas as semanas, '
                              'automaticamente.'
                          : '${series.preAssignedMemberIds.length} pessoas '
                              'ficam inscritas todas as semanas, '
                              'automaticamente.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      series.isActive ? () => _generateNow(context, ref) : null,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Criar próximas'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: series.isActive
                      ? () => _cancelSeries(context, ref)
                      : null,
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancelar série'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text('Próximas aulas',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'De hoje em diante. As aulas passadas não aparecem aqui — já '
            'não há nada a ajustar nelas.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          occurrencesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) => ErrorState(error: error, compact: true),
            data: (occurrences) {
              if (occurrences.isEmpty) {
                return const Text(
                  'Ainda não há aulas futuras. São criadas todas as noites; '
                  'para as ter já, toca em "Criar próximas".',
                  style: TextStyle(fontStyle: FontStyle.italic),
                );
              }
              return Column(
                children: occurrences
                    .map((occ) => _OccurrenceTile(
                        occurrence: occ, serviceId: series.serviceId))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _generateNow(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(sessionSeriesRepositoryProvider).generateNow();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aulas das próximas semanas criadas.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback:
                    'Não foi possível criar as aulas. Tenta outra vez.'))),
      );
    }
  }

  Future<void> _cancelSeries(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cancelar série?'),
        content: const Text(
          'Esta aula deixa de se repetir, e as que já estavam marcadas para '
          'as próximas semanas são canceladas. Quem estava inscrito recebe '
          'um aviso. As aulas que já aconteceram não mudam.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancelar série'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(sessionSeriesRepositoryProvider).cancelSeries(series.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Série cancelada.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível cancelar. Tenta outra vez.'))),
      );
    }
  }
}

class _OccurrenceTile extends ConsumerWidget {
  const _OccurrenceTile({required this.occurrence, required this.serviceId});

  final SessionOccurrence occurrence;
  final String serviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cancelled = occurrence.status == SessionOccurrenceStatus.cancelled;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(seriesDateFormat.format(occurrence.startAt)),
        subtitle: Text(
          cancelled
              ? 'Cancelada'
              : '${occurrence.activeBookingCount}/${occurrence.capacity} inscritos',
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => OccurrenceDetailScreen(occurrenceId: occurrence.id),
          ),
        ),
        trailing: cancelled
            ? null
            : PopupMenuButton<String>(
                onSelected: (action) {
                  switch (action) {
                    case 'edit':
                      _edit(context, ref);
                    case 'assign':
                      _assign(context, ref);
                    case 'cancel':
                      _cancel(context, ref);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'edit', child: Text('Editar só esta aula')),
                  PopupMenuItem(
                      value: 'assign', child: Text('Adicionar membro')),
                  PopupMenuItem(
                      value: 'cancel', child: Text('Cancelar só esta')),
                ],
              ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final result = await showEditOccurrenceDialog(
      context: context,
      occurrence: occurrence,
      title: 'Editar só esta aula',
      // Nota de UX do UC17/UC19: numa série, tem de ficar sempre claro
      // que a alteração é só desta semana.
      subtitle: 'Altera só esta semana. As outras aulas ficam como estão.',
    );
    if (result == null) return;
    try {
      await ref.read(sessionOccurrenceRepositoryProvider).updateOccurrence(
            occurrenceId: occurrence.id,
            startAt: result.startAt,
            endAt: result.endAt,
            capacity: result.capacity,
            instructorId: occurrence.instructorId,
            modalityId: occurrence.modalityId,
          );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível editar. Tenta outra vez.'))),
      );
    }
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cancelar só esta aula?'),
        content: occurrence.activeBookingCount > 0
            ? Text(
                '${occurrence.activeBookingCount == 1 ? 'Está 1 pessoa inscrita: recebe' : 'Estão ${occurrence.activeBookingCount} pessoas inscritas: recebem'} '
                'um aviso, e a aula deixa de contar para o limite da semana. '
                'As aulas das outras semanas não mudam.',
              )
            : const Text('As aulas das outras semanas não mudam.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref
          .read(sessionOccurrenceRepositoryProvider)
          .cancelOccurrence(occurrence.id);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível cancelar. Tenta outra vez.'))),
      );
    }
  }

  Future<void> _assign(BuildContext context, WidgetRef ref) async {
    final memberIds = await showAssignMemberDialog(
      context: context,
      serviceId: serviceId,
      occurrence: occurrence,
    );
    if (memberIds == null || memberIds.isEmpty) return;

    // O menu desta linha é por ocorrência ("Editar esta", "Cancelar só
    // esta"), mas quem está no ecrã da série quer, na maior parte das
    // vezes, inscrever a pessoa em todas as semanas. Perguntar custa
    // um toque e evita repetir o gesto semana a semana.
    if (occurrence.seriesId != null) {
      if (!context.mounted) return;
      final ambito = await showAssignScopeDialog(
        context: context,
        quantosMembros: memberIds.length,
      );
      if (ambito == null) return;
      if (ambito == AssignScope.todasAsSemanas) {
        if (!context.mounted) return;
        try {
          final resultado = await ref
              .read(sessionSeriesRepositoryProvider)
              .assignMembersToSeries(
                seriesId: occurrence.seriesId!,
                memberIds: memberIds,
              );
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(resumoDaAtribuicaoNaSerie(
                totalAssigned: resultado.totalAssigned,
                totalSkipped: resultado.totalSkipped,
                occurrences: resultado.occurrences,
              )),
            ),
          );
        } catch (e) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(userFacingError(e,
                    fallback: 'Não foi possível atribuir. Tenta outra vez.'))),
          );
        }
        return;
      }
    }

    try {
      final results =
          await ref.read(sessionOccurrenceRepositoryProvider).assignMembers(
                occurrenceId: occurrence.id,
                memberIds: memberIds,
              );
      final assigned = results.values.where((ok) => ok).length;
      final failed = results.length - assigned;
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failed == 0
                ? '${plural(assigned, 'pessoa inscrita', 'pessoas inscritas')}.'
                : '${plural(assigned, 'inscrita', 'inscritas')}; $failed não deu (sem vaga ou sem plano ativo).',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(userFacingError(e,
                fallback: 'Não foi possível atribuir. Tenta outra vez.'))),
      );
    }
  }
}
