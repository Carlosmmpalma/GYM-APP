/// Uma carga em kg, como se escreve: `60`, `22,5`, `61,25`.
///
/// Sem arredondar. O registo do treino usava `toStringAsFixed(0)`, e não
/// só para mostrar: era o que preenchia o campo da série seguinte, por
/// isso 22,5 kg ficava gravado como 23.
String formatLoad(double kg) {
  final text = kg.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return text.replaceFirst('.', ',');
}
