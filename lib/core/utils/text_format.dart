import 'package:intl/intl.dart';

/// Os números e os plurais, como se escrevem em português.
///
/// Havia um `toStringAsFixed` em cada ecrã, que escreve sempre com ponto:
/// "64.2 kg" ao lado de "22,5 kg", e "54.90 EUR" num plano pago em euros.
/// E havia "3 série(s)", que é o programa a pedir a quem lê que escolha.

/// `64,2` — com [digits] casas decimais, sempre.
String formatDecimal(num value, {int digits = 1}) =>
    value.toStringAsFixed(digits).replaceFirst('.', ',');

/// `54,90 €`. Uma moeda que não seja o euro fica com o código: `54,90 USD`.
String formatMoney(num amount, {String currency = 'EUR'}) {
  final text = NumberFormat('#,##0.00', 'pt_PT').format(amount);
  return '$text ${currency.toUpperCase() == 'EUR' ? '€' : currency}';
}

/// `1 série`, `3 séries`.
String plural(int count, String one, String many) =>
    '$count ${count == 1 ? one : many}';
