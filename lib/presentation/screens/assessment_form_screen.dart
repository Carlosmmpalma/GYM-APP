import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/utils/firebase_error_text.dart';
import '../../core/utils/offline_write.dart';
import '../../application/providers/tenant_context_providers.dart';
import '../../application/providers/training_providers.dart';
import '../../domain/entities/assessment.dart';
import '../../domain/entities/member_summary.dart';
import '../widgets/unsaved_changes_guard.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/text_format.dart';

const _forcaOptions = ['Fraca', 'Média', 'Boa', 'Muito boa'];

/// O valor já gravado, como se escreve: "70", "1,75". Vinha "70.0".
/// Não arredonda: o que aqui aparece é o que volta a ser gravado.
String _number(double? value) => value == null
    ? ''
    : value.toString().replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',');

/// Fase 8 (UC04/UC14) — "os 17 campos definidos no documento, sem
/// exceção" (mockup). [assessment] `null` → criar (`AssessmentFormScreen`
/// usada tanto para "Nova avaliação" como para "Editar avaliação",
/// UC04/UC14 fechado: "o Instrutor pode corrigir uma já registada" —
/// mesmo formulário, só muda o repository method chamado no fim).
/// IMC nunca é um campo — é sempre calculado, mostrado só como
/// pré-visualização de leitura.
class AssessmentFormScreen extends ConsumerStatefulWidget {
  const AssessmentFormScreen(
      {super.key, required this.member, this.assessment});

  final MemberSummary member;
  final Assessment? assessment;

  @override
  ConsumerState<AssessmentFormScreen> createState() =>
      _AssessmentFormScreenState();
}

class _AssessmentFormScreenState extends ConsumerState<AssessmentFormScreen> {
  final _formKey = GlobalKey<FormState>();

  late final _idadeController =
      TextEditingController(text: widget.assessment?.idade.toString() ?? '');
  late final _pesoController =
      TextEditingController(text: _number(widget.assessment?.peso));
  late final _alturaController =
      TextEditingController(text: _number(widget.assessment?.altura));
  late final _percentMassaGordaController = TextEditingController(
      text: _number(widget.assessment?.percentMassaGorda));
  late final _massaMuscularController =
      TextEditingController(text: _number(widget.assessment?.massaMuscular));
  late final _gorduraVisceralController =
      TextEditingController(text: _number(widget.assessment?.gorduraVisceral));
  late final _metabolismoBasalController =
      TextEditingController(text: _number(widget.assessment?.metabolismoBasal));
  late final _percentAguaController =
      TextEditingController(text: _number(widget.assessment?.percentAgua));
  late final _idadeMetabolicaController = TextEditingController(
      text: widget.assessment?.idadeMetabolica.toString() ?? '');
  late final _pressaoArterialController =
      TextEditingController(text: widget.assessment?.pressaoArterial ?? '');
  late final _perimetroCinturaController =
      TextEditingController(text: _number(widget.assessment?.perimetroCintura));
  late final _perimetroAbdominalController = TextEditingController(
      text: _number(widget.assessment?.perimetroAbdominal));

  /// Todos os campos de texto, para o aviso de saída sem gravar.
  late final List<TextEditingController> _allControllers = [
    _idadeController,
    _pesoController,
    _alturaController,
    _percentMassaGordaController,
    _massaMuscularController,
    _gorduraVisceralController,
    _metabolismoBasalController,
    _percentAguaController,
    _idadeMetabolicaController,
    _pressaoArterialController,
    _perimetroCinturaController,
    _perimetroAbdominalController,
  ];

  /// Fotografia dos valores no momento em que o ecrã abriu.
  ///
  /// Comparar com isto, e não com "está vazio", é o que faz o aviso
  /// funcionar também a EDITAR: uma avaliação existente abre com todos
  /// os campos preenchidos, e "preenchido" não quer dizer "alterado".
  /// Tem de ser capturado no `initState` — se fosse `late` avaliado à
  /// primeira leitura, apanhava o que a pessoa já tinha escrito.
  late final List<String> _initialValues;

  @override
  void initState() {
    super.initState();
    _initialValues = _allControllers.map((c) => c.text).toList();
  }

  bool _hasUnsavedInput() {
    for (var i = 0; i < _allControllers.length; i++) {
      if (_allControllers[i].text != _initialValues[i]) return true;
    }
    return _forcaMS != widget.assessment?.forcaMS ||
        _forcaMI != widget.assessment?.forcaMI ||
        _forcaCore != widget.assessment?.forcaCore ||
        _flexibilidade != widget.assessment?.flexibilidade ||
        _resistencia != widget.assessment?.resistencia;
  }

  /// Sem valor à partida. Vinham todos em "Fraca", e quem não lhes tocasse
  /// gravava cinco notas que nunca deu — na ficha de saúde do aluno.
  late String? _forcaMS = widget.assessment?.forcaMS;
  late String? _forcaMI = widget.assessment?.forcaMI;
  late String? _forcaCore = widget.assessment?.forcaCore;
  late String? _flexibilidade = widget.assessment?.flexibilidade;
  late String? _resistencia = widget.assessment?.resistencia;

  /// Hoje ao criar; a data que lá está ao editar.
  late DateTime _data = widget.assessment?.createdAt ?? DateTime.now();

  bool _saving = false;

  bool get _isEditing => widget.assessment != null;

  double get _previewImc {
    final peso =
        double.tryParse(_pesoController.text.replaceAll(',', '.')) ?? 0;
    final altura =
        double.tryParse(_alturaController.text.replaceAll(',', '.')) ?? 0;
    return altura > 0 ? peso / (altura * altura) : 0;
  }

  @override
  void dispose() {
    for (final controller in [
      _idadeController,
      _pesoController,
      _alturaController,
      _percentMassaGordaController,
      _massaMuscularController,
      _gorduraVisceralController,
      _metabolismoBasalController,
      _percentAguaController,
      _idadeMetabolicaController,
      _pressaoArterialController,
      _perimetroCinturaController,
      _perimetroAbdominalController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) =>
      double.parse(c.text.trim().replaceAll(',', '.'));
  int _int(TextEditingController c) => int.parse(c.text.trim());

  /// A data da avaliação.
  ///
  /// Fica no topo e não no fim: é o campo que mais vezes precisa de
  /// ser mudado (registar hoje o que se mediu ontem) e, deixado em
  /// baixo, passava despercebido depois de preencher dezassete
  /// medidas.
  Widget _campoData(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () async {
          final escolhida = await showDatePicker(
            context: context,
            initialDate: _data,
            // Dois anos para trás chegam para passar histórico antigo
            // para a app; para a frente não faz sentido nenhum — uma
            // avaliação é sempre de uma medição que já aconteceu.
            firstDate: DateTime.now().subtract(const Duration(days: 730)),
            lastDate: DateTime.now(),
          );
          if (escolhida != null) setState(() => _data = escolhida);
        },
        child: InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Data da avaliação',
            suffixIcon: Icon(Icons.calendar_today_outlined),
          ),
          child: Text(DateFormat.yMMMMd('pt_PT').format(_data)),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    final staffUid = ref.read(currentAppUserProvider).valueOrNull?.uid ?? '';
    try {
      // Sem `writeOrQueue`, com má rede o botão rodava para sempre: a
      // avaliação já estava guardada no telemóvel, mas o instrutor não
      // tinha como saber, e ou desistia ou a registava outra vez.
      final repository = ref.read(assessmentRepositoryProvider);
      final Future<void> write;
      if (_isEditing) {
        write = repository.updateAssessment(
          memberId: widget.member.uid,
          assessmentId: widget.assessment!.id,
          updatedBy: staffUid,
          data: _data,
          idade: _int(_idadeController),
          peso: _num(_pesoController),
          altura: _num(_alturaController),
          percentMassaGorda: _num(_percentMassaGordaController),
          massaMuscular: _num(_massaMuscularController),
          gorduraVisceral: _num(_gorduraVisceralController),
          metabolismoBasal: _num(_metabolismoBasalController),
          percentAgua: _num(_percentAguaController),
          idadeMetabolica: _int(_idadeMetabolicaController),
          pressaoArterial: _pressaoArterialController.text.trim(),
          perimetroCintura: _num(_perimetroCinturaController),
          perimetroAbdominal: _num(_perimetroAbdominalController),
          forcaMS: _forcaMS!,
          forcaMI: _forcaMI!,
          forcaCore: _forcaCore!,
          flexibilidade: _flexibilidade!,
          resistencia: _resistencia!,
        );
      } else {
        write = repository.createAssessment(
          memberId: widget.member.uid,
          instructorId: staffUid,
          data: _data,
          idade: _int(_idadeController),
          peso: _num(_pesoController),
          altura: _num(_alturaController),
          percentMassaGorda: _num(_percentMassaGordaController),
          massaMuscular: _num(_massaMuscularController),
          gorduraVisceral: _num(_gorduraVisceralController),
          metabolismoBasal: _num(_metabolismoBasalController),
          percentAgua: _num(_percentAguaController),
          idadeMetabolica: _int(_idadeMetabolicaController),
          pressaoArterial: _pressaoArterialController.text.trim(),
          perimetroCintura: _num(_perimetroCinturaController),
          perimetroAbdominal: _num(_perimetroAbdominalController),
          forcaMS: _forcaMS!,
          forcaMI: _forcaMI!,
          forcaCore: _forcaCore!,
          flexibilidade: _flexibilidade!,
          resistencia: _resistencia!,
        );
      }
      final outcome = await writeOrQueue(write);
      if (!mounted) return;
      if (outcome == WriteOutcome.queued) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(writeOutcomeMessage(outcome, confirmed: ''))),
        );
      }
      Navigator.of(context).pop();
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

  Widget _numberField(TextEditingController controller, String label,
      {bool isInt = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        keyboardType: TextInputType.numberWithOptions(decimal: !isInt),
        onChanged: (_) => setState(() {}),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'Obrigatório';
          final parsed = double.tryParse(v.trim().replaceAll(',', '.'));
          return parsed == null ? 'Número inválido' : null;
        },
      ),
    );
  }

  Widget _dropdownField(
      String label, String? value, ValueChanged<String?> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        style: AppTheme.fieldText,
        isExpanded: true,
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: _forcaOptions
            .map((o) => DropdownMenuItem(value: o, child: Text(o)))
            .toList(),
        validator: (v) => v == null ? 'Obrigatório' : null,
        onChanged: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedChangesGuard(
      hasChanges: _hasUnsavedInput,
      message: 'Tens medidas preenchidas que ainda não foram gravadas. '
          'Se saíres agora, perdes tudo o que escreveste.',
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? 'Editar avaliação' : 'Nova avaliação'),
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: ListView(
              children: [
                Text(widget.member.name,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 16),
                _campoData(context),
                _numberField(_idadeController, 'Idade', isInt: true),
                Text('Composição corporal',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                _numberField(_pesoController, 'Peso (kg)'),
                _numberField(_alturaController, 'Altura (m)'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                        labelText: 'IMC (calculado sozinho)'),
                    child: Text(
                        _previewImc > 0 ? formatDecimal(_previewImc) : '—'),
                  ),
                ),
                _numberField(_percentMassaGordaController, 'Massa gorda (%)'),
                _numberField(_massaMuscularController, 'Massa muscular (kg)'),
                _numberField(_gorduraVisceralController, 'Gordura visceral'),
                _numberField(
                    _metabolismoBasalController, 'Metabolismo basal (kcal)'),
                _numberField(_percentAguaController, 'Água (%)'),
                _numberField(_idadeMetabolicaController, 'Idade metabólica',
                    isInt: true),
                const SizedBox(height: 8),
                Text('Saúde', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: _pressaoArterialController,
                    decoration: const InputDecoration(
                      labelText: 'Pressão arterial',
                      hintText: 'ex.: 112/72',
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                  ),
                ),
                _numberField(
                    _perimetroCinturaController, 'Perímetro da cintura (cm)'),
                _numberField(
                    _perimetroAbdominalController, 'Perímetro abdominal (cm)'),
                const SizedBox(height: 8),
                Text('Condição física',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                _dropdownField('Força de braços', _forcaMS,
                    (v) => setState(() => _forcaMS = v)),
                _dropdownField('Força de pernas', _forcaMI,
                    (v) => setState(() => _forcaMI = v)),
                _dropdownField('Força do core', _forcaCore,
                    (v) => setState(() => _forcaCore = v)),
                _dropdownField('Flexibilidade', _flexibilidade,
                    (v) => setState(() => _flexibilidade = v)),
                _dropdownField('Resistência', _resistencia,
                    (v) => setState(() => _resistencia = v)),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Guardar avaliação'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
