/**
 * "1 aula", "3 aulas" — e não "3 aula(s)", que é o programa a pedir a
 * quem lê que faça a concordância. Estas frases aparecem tal e qual na
 * app. Equivalente a `plural` em `lib/core/utils/text_format.dart`.
 */
export function plural(count: number, one: string, many: string): string {
  return `${count} ${count === 1 ? one : many}`;
}
