import { DEFAULT_TIME_ZONE } from './timeZone';
import { getMessaging } from 'firebase-admin/messaging';

/**
 * Fase 8 (auditoria funcional, UC11/UC18/UC24 fechados) — extraído de
 * `sendNotification.ts`, que até aqui era o ÚNICO caminho que enviava
 * push e exigia sempre um humano a escrever título/corpo.
 *
 * Os use cases fechados pedem notificação AUTOMÁTICA quando é o
 * estúdio a mexer na marcação de alguém:
 *   * UC18 — "os alunos removidos são notificados (UC11)";
 *   * UC10/UC18 — cancelamento de aula pelo estúdio;
 *   * UC24 — desativar instrutor: "alunos notificados e sessões
 *     devolvidas ao limite semanal";
 *   * UC19 — "sistema cria o horário e notifica os alunos já
 *     associados".
 *
 * Nunca lança: uma notificação que falha (sem tokens, VAPID key por
 * configurar, token expirado) NUNCA pode desfazer nem bloquear a
 * operação de negócio que a originou — o cancelamento já aconteceu e
 * está correto mesmo que o aviso não saia. Devolve quantas mensagens
 * saíram, para quem quiser registar/devolver ao cliente.
 */
export async function notifyMembers(
  tenantRef: FirebaseFirestore.DocumentReference,
  memberIds: string[],
  title: string,
  body: string,
): Promise<{ sent: number; targets: number }> {
  const uniqueIds = [...new Set(memberIds)];
  if (uniqueIds.length === 0) return { sent: 0, targets: 0 };

  try {
    const memberDocs = await tenantRef.firestore.getAll(
      ...uniqueIds.map((id) => tenantRef.collection('members').doc(id)),
    );
    const tokens = [
      ...new Set(
        memberDocs.flatMap((doc) => (doc.data()?.fcmTokens as string[] | undefined) ?? []),
      ),
    ];
    if (tokens.length === 0) return { sent: 0, targets: uniqueIds.length };

    const result = await getMessaging().sendEachForMulticast({
      tokens,
      notification: { title, body },
    });
    return { sent: result.successCount, targets: uniqueIds.length };
  } catch (err) {
    // eslint-disable-next-line no-console
    console.error('[notifyMembers] falhou o envio, operação de negócio mantém-se:', err);
    return { sent: 0, targets: uniqueIds.length };
  }
}

/**
 * "sábado, 12/12, às 19:00" — o dia e a hora de uma aula, para o corpo
 * das notificações.
 *
 * Dizia só "12/12", por não haver como saber a hora local. Há: o `Intl`
 * do Node traz os fusos (ver `timeZone.ts`). A hora é a do ESTÚDIO, que
 * é onde a aula acontece, e não a do telemóvel de quem lê. Sem ela,
 * quem tem duas aulas no mesmo dia não sabia qual tinha sido cancelada.
 */
export function describeOccurrence(
  startAt: Date,
  timeZone: string = DEFAULT_TIME_ZONE,
): string {
  const parts = new Intl.DateTimeFormat('pt-PT', {
    timeZone,
    hourCycle: 'h23',
    weekday: 'long',
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  }).formatToParts(startAt);
  const value = (type: string) =>
    parts.find((part) => part.type === type)?.value ?? '';
  return (
    `${value('weekday')}, ${value('day')}/${value('month')}, ` +
    `às ${value('hour')}:${value('minute')}`
  );
}
