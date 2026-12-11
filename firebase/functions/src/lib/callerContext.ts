import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError, CallableRequest } from 'firebase-functions/v2/https';

export interface AuthenticatedManager {
  uid: string;
  tenantId: string;
}

export interface AuthenticatedCaller {
  uid: string;
  tenantId: string;
  roles: string[];
}

/**
 * Recusa quem é da equipa mas tem a conta desligada.
 *
 * O token não sabe que a conta foi desligada e vale até uma hora depois
 * de `onStaffStatusChanged` bloquear o login. As Security Rules fecham
 * essa hora nas leituras diretas; as funções correm com o Admin SDK, que
 * passa por cima das regras, e precisam da sua própria pergunta.
 *
 * Um aluno não paga esta leitura.
 */
async function assertStaffActive(
  uid: string,
  tenantId: string,
  roles: string[],
): Promise<void> {
  if (!roles.includes('manager') && !roles.includes('instructor')) return;

  const staff = await getFirestore()
    .doc(`tenants/${tenantId}/staff/${uid}`)
    .get();
  if (staff.get('status') === 'inactive') {
    throw new HttpsError(
      'permission-denied',
      'Esta conta foi desativada. Fala com o estúdio.',
    );
  }
}

/**
 * Fase 4 — `createBooking`/`cancelBooking` são self-service (o próprio
 * membro marca/cancela a sua sessão, `BookingSource.self` — atribuição
 * manual por Instrutor/Gestor é Fase 5+/6, ver `booking.dart`), por
 * isso não exigem `manager`, só que o chamador esteja autenticado e
 * tenha um `tenantId` nos custom claims (mesmo padrão de
 * `requireManager`, sem a verificação de role).
 */
export async function requireAuthenticated(request: CallableRequest): Promise<AuthenticatedCaller> {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Autenticação necessária.');
  }

  const tenantId = auth.token.tenantId as string | undefined;
  const roles = (auth.token.roles as string[] | undefined) ?? [];

  if (!tenantId) {
    throw new HttpsError('permission-denied', 'Esta conta não está ligada a nenhum estúdio. Fala com a receção.');
  }

  await assertStaffActive(auth.uid, tenantId, roles);
  return { uid: auth.uid, tenantId, roles };
}

/**
 * Platform Foundation §15 — Autorização: "uma operação administrativa
 * deverá ser rejeitada pelo backend mesmo que o utilizador consiga
 * construir manualmente o pedido". createMember/createStaff só podem
 * ser chamadas por quem já é 'manager' do tenant — nunca confiamos no
 * cliente para decidir isso (não há parâmetro `tenantId` vindo do
 * pedido: usamos sempre o tenantId dos custom claims do chamador).
 */
export async function requireManager(request: CallableRequest): Promise<AuthenticatedManager> {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Autenticação necessária.');
  }

  const tenantId = auth.token.tenantId as string | undefined;
  const roles = (auth.token.roles as string[] | undefined) ?? [];

  if (!tenantId || !roles.includes('manager')) {
    throw new HttpsError(
      'permission-denied',
      'Só um gestor pode fazer isto.',
    );
  }

  await assertStaffActive(auth.uid, tenantId, roles);
  return { uid: auth.uid, tenantId };
}

/**
 * Fase 6 — operações do dia a dia sobre uma sessão (reduzir vagas,
 * cancelar pelo estúdio, remarcar, notificar) podem ser feitas por
 * Manager OU Instrutor, ao contrário das operações de gestão
 * anteriores (criar staff, planos, séries), que continuam
 * `requireManager`. Os mockups mostram estas ações também na secção
 * "Instrutor", não só "Gestor".
 */
export async function requireManagerOrInstructor(request: CallableRequest): Promise<AuthenticatedManager> {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Autenticação necessária.');
  }

  const tenantId = auth.token.tenantId as string | undefined;
  const roles = (auth.token.roles as string[] | undefined) ?? [];

  if (!tenantId || !(roles.includes('manager') || roles.includes('instructor'))) {
    throw new HttpsError(
      'permission-denied',
      'Só a equipa do estúdio pode fazer isto.',
    );
  }

  await assertStaffActive(auth.uid, tenantId, roles);
  return { uid: auth.uid, tenantId };
}
