import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/firebase_error_text.dart';
import '../../application/providers/tenant_context_providers.dart';
import '../../application/providers/plan_providers.dart';
import '../widgets/design_system.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_colors.dart';

/// Fase 4 — Ecrã Gestor: "antecedência mínima para cancelar" (horas).
/// Único campo por agora — não havia nenhum sítio para configurar isto
/// (decisão: um valor por tenant, não por Plan/Service, ver README).
/// Cancelar dentro da janela devolve a utilização semanal consumida;
/// fora da janela, cancela na mesma (a vaga liberta-se) mas a
/// utilização não é devolvida.
class TenantSettingsScreen extends ConsumerStatefulWidget {
  const TenantSettingsScreen({super.key});

  @override
  ConsumerState<TenantSettingsScreen> createState() =>
      _TenantSettingsScreenState();
}

class _TenantSettingsScreenState extends ConsumerState<TenantSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _hoursController = TextEditingController();
  final _minutesController = TextEditingController();
  final _horizonteController = TextEditingController();
  final _reminderHoursController = TextEditingController();

  /// O último valor posto em cada caixa pela app, e não pela pessoa.
  final _seeded = <TextEditingController, String>{};
  bool _saving = false;
  String? _message;

  @override
  void dispose() {
    _hoursController.dispose();
    _minutesController.dispose();
    _horizonteController.dispose();
    _reminderHoursController.dispose();
    super.dispose();
  }

  /// Preenche a caixa, e volta a preenchê-la se o valor mudar no servidor
  /// — mas só enquanto ninguém lhe mexeu.
  ///
  /// As definições aparecem logo com o que está no telemóvel e corrigem-se
  /// a seguir. Preenchendo uma vez só, o formulário ficava com o valor
  /// antigo, e "Guardar" escrevia-o por cima do que outro Gestor tivesse
  /// mudado.
  void _seed(TextEditingController controller, int value) {
    final text = value.toString();
    final previous = _seeded[controller];
    if (previous == text) return;
    // Igual ao que lá está escrito: foi a própria pessoa que o guardou.
    if (previous != null &&
        controller.text != previous &&
        controller.text != text) {
      return;
    }
    _seeded[controller] = text;
    if (controller.text != text) controller.text = text;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final tenantId = ref.read(tenantAppConfigProvider).tenantId;
      await ref.read(tenantRepositoryProvider).setMinCancellationNoticeHours(
            tenantId: tenantId,
            hours: int.parse(_hoursController.text.trim()),
          );
      await ref.read(tenantRepositoryProvider).setMinBookingNoticeMinutes(
            tenantId: tenantId,
            minutes: int.parse(_minutesController.text.trim()),
          );
      await ref.read(tenantRepositoryProvider).setBookingHorizonDays(
            tenantId: tenantId,
            days: int.parse(_horizonteController.text.trim()),
          );
      await ref.read(tenantRepositoryProvider).setSessionReminderHours(
            tenantId: tenantId,
            hours: int.parse(_reminderHoursController.text.trim()),
          );
      if (!mounted) return;
      setState(() => _message = 'Guardado.');
    } catch (e) {
      setState(() => _message = userFacingError(e,
          fallback: 'Não foi possível guardar. Tenta outra vez.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Guarda logo à escolha, sem esperar pelo botão "Guardar": é uma
  /// escolha única e discreta, e obrigar a submeter o formulário todo
  /// por causa dela seria pedir dois passos onde basta um.
  Future<void> _setFreeTrainingService(String? serviceId) async {
    try {
      await ref.read(tenantRepositoryProvider).setFreeTrainingServiceId(
            tenantId: ref.read(tenantAppConfigProvider).tenantId,
            serviceId: serviceId,
          );
      if (!mounted) return;
      setState(() => _message = 'Serviço de treino livre atualizado.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = userFacingError(e,
          fallback: 'Não foi possível guardar. Tenta outra vez.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hoursAsync = ref.watch(minCancellationNoticeHoursProvider);
    final minutesAsync = ref.watch(minBookingNoticeMinutesProvider);
    final horizonteAsync = ref.watch(bookingHorizonDaysProvider);
    final freeTrainingAsync = ref.watch(freeTrainingServiceIdProvider);
    final reminderHoursAsync = ref.watch(sessionReminderHoursProvider);
    final servicesAsync = ref.watch(servicesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Definições')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: hoursAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) => ErrorState(error: error, compact: true),
          data: (hours) {
            return minutesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => ErrorState(error: error, compact: true),
              data: (minutes) {
                // O lembrete não bloqueia o ecrã enquanto carrega (é
                // o último campo, e tem default) — só se espera por
                // ele para preencher a caixa.
                final reminderHours = reminderHoursAsync.valueOrNull;
                _seed(_hoursController, hours);
                _seed(_minutesController, minutes);
                _seed(_horizonteController, horizonteAsync.valueOrNull ?? 0);
                if (reminderHours != null) {
                  _seed(_reminderHoursController, reminderHours);
                }
                return Form(
                  key: _formKey,
                  child: ListView(
                    children: [
                      const _Setting(
                        'Cancelar a tempo',
                        'Quem cancelar antes deste prazo não gasta a aula da semana. '
                            'Depois dele pode cancelar na mesma, mas a aula conta. '
                            '0 = nunca conta.',
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _hoursController,
                        decoration: const InputDecoration(
                          labelText: 'Horas antes da aula',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final parsed = int.tryParse((v ?? '').trim());
                          if (parsed == null) {
                            return 'Introduz um número inteiro';
                          }
                          return parsed < 0 ? 'Não pode ser negativo' : null;
                        },
                      ),
                      const SizedBox(height: 24),
                      const _Setting(
                        'Marcar em cima da hora',
                        'Até quantos minutos antes da aula o aluno pode marcar. A '
                            'equipa pode sempre inscrever. 0 = até começar.',
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _minutesController,
                        decoration: const InputDecoration(
                          labelText: 'Minutos antes da aula',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final parsed = int.tryParse((v ?? '').trim());
                          if (parsed == null) {
                            return 'Introduz um número inteiro';
                          }
                          return parsed < 0 ? 'Não pode ser negativo' : null;
                        },
                      ),
                      const SizedBox(height: 24),
                      // A outra ponta da mesma janela.
                      //
                      // As séries geram aulas com 8 semanas de
                      // antecedência para o estúdio poder planear, e o
                      // aluno via-as todas — dois meses de horário para
                      // uma decisão que é sobre esta semana ou a
                      // próxima. Pior: marcar com dois meses de
                      // antecedência ocupa uma vaga que mais ninguém
                      // pode usar, para uma aula de que já não se vai
                      // lembrar.
                      const _Setting(
                        'Marcar com antecedência',
                        'Quantos dias para a frente o aluno vê e marca. 0 = sem '
                            'limite.',
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _horizonteController,
                        decoration: const InputDecoration(
                          labelText: 'Dias para a frente',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final parsed = int.tryParse((v ?? '').trim());
                          if (parsed == null) {
                            return 'Introduz um número inteiro';
                          }
                          return parsed < 0 ? 'Não pode ser negativo' : null;
                        },
                      ),
                      const SizedBox(height: 24),
                      // Fase 11 — lembrete antes da aula. A falta sem
                      // aviso é o custo real de um estúdio com
                      // capacidade limitada: o lugar ficou ocupado e
                      // ninguém o pôde usar.
                      const _Setting(
                        'Lembrete da aula',
                        'Aviso no telemóvel de quem marcou. Quem já não puder vir '
                            'cancela e liberta o lugar. 0 = sem lembrete.',
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _reminderHoursController,
                        decoration: const InputDecoration(
                          labelText: 'Horas antes da aula',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final parsed = int.tryParse((v ?? '').trim());
                          if (parsed == null) {
                            return 'Introduz um número inteiro';
                          }
                          if (parsed < 0) return 'Não pode ser negativo';
                          // Mais do que uma semana deixa de ser
                          // lembrete e passa a ser ruído.
                          return parsed > 168 ? 'No máximo 168 (7 dias)' : null;
                        },
                      ),
                      const SizedBox(height: 24),
                      // Fase 11 — o treino livre precisa de um serviço,
                      // como qualquer marcação: é o que o liga ao plano
                      // do aluno e ao limite semanal. Mas é SEMPRE o
                      // mesmo, e a app pedia-o duas vezes — ao criar a
                      // grelha da semana e outra vez em cada bloco.
                      // Escolhe-se aqui, uma vez.
                      const _Setting(
                        'Treino livre',
                        'O serviço que os planos têm de incluir para o aluno poder '
                            'reservar treino livre.',
                      ),
                      const SizedBox(height: 8),
                      servicesAsync.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (error, stack) =>
                            ErrorState(error: error, compact: true),
                        data: (services) {
                          final active =
                              services.where((s) => s.active).toList();
                          if (active.isEmpty) {
                            return const AppBanner(
                              text: 'Cria primeiro um serviço (Gestão › '
                                  'Serviços) — por exemplo "Treino Livre".',
                              tone: PillTone.neutral,
                              icon: Icons.info_outline,
                            );
                          }
                          final current = freeTrainingAsync.valueOrNull;
                          return DropdownButtonFormField<String?>(
                            style: AppTheme.fieldText,
                            isExpanded: true,
                            initialValue: active.any((s) => s.id == current)
                                ? current
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Serviço de treino livre',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: null,
                                child: Text('Nenhum — treino livre desligado'),
                              ),
                              ...active.map(
                                (s) => DropdownMenuItem(
                                  value: s.id,
                                  child: Text(s.name),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                _setFreeTrainingService(value),
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                      if (_message != null) ...[
                        Text(_message!),
                        const SizedBox(height: 12),
                      ],
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Guardar'),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// O nome de uma definição e, numa frase, o que muda.
///
/// Cada campo tinha um parágrafo de sete linhas por cima, com regras
/// escritas em maiúsculas ("cancelar DENTRO desta janela devolve…"), e o
/// nome do campo só vinha no fim.
class _Setting extends StatelessWidget {
  const _Setting(this.title, this.help);

  final String title;
  final String help;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          help,
          style:
              const TextStyle(color: AppColors.mute, fontSize: 12, height: 1.4),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
