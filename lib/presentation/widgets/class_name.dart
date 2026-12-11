import '../../domain/entities/modality.dart';
import '../../domain/entities/service.dart';

/// O nome pelo qual as pessoas conhecem uma aula.
///
/// Uma aula pertence a um SERVIÇO ("Aula de Grupo", o que o plano paga) e
/// pode ter uma MODALIDADE ("Pilates", o que se lá faz). Todos os ecrãs
/// mostravam o serviço, por isso o horário de um aluno era "Aula de
/// Grupo" cinco vezes seguidas, e só abrindo o filtro é que se percebia
/// qual delas era o Pilates.
///
/// A modalidade ganha sempre que existe. Enquanto os nomes não chegam do
/// servidor fica "Aula" — antes ficava o identificador interno.
String classNameOf({
  required String? modalityId,
  required String? serviceId,
  required Map<String, Modality> modalitiesById,
  required Map<String, Service> servicesById,
}) {
  final modality = modalitiesById[modalityId]?.name.trim() ?? '';
  if (modality.isNotEmpty) return modality;
  final service = servicesById[serviceId]?.name.trim() ?? '';
  return service.isNotEmpty ? service : 'Aula';
}

Map<String, Modality> modalitiesByIdOf(List<Modality>? modalities) =>
    {for (final m in modalities ?? const <Modality>[]) m.id: m};
