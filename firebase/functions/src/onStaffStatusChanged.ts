import { getAuth } from 'firebase-admin/auth';
import { onDocumentUpdated } from 'firebase-functions/v2/firestore';

/**
 * Desligar alguém da equipa tira-lhe o login; voltar a ligar devolve-o.
 *
 * O `status` vivia só no documento. O Firebase Auth não o conhecia, e um
 * instrutor que saísse do estúdio continuava a entrar e a ver a lista de
 * alunos.
 *
 * Um trigger e não um passo dentro de `deactivateInstructor`: um Gestor
 * que não dá aulas é desligado com uma escrita direta da app, e as
 * versões já instaladas nos telemóveis fazem-no assim. Reagir ao
 * documento cobre os dois caminhos, e uma correção à mão na consola.
 *
 * Bloquear o login não mata o token que a pessoa já tem, que vale até uma
 * hora. Essa hora é fechada pelas Security Rules e por
 * `lib/callerContext.ts`, que leem o mesmo `status`.
 */
export const onStaffStatusChanged = onDocumentUpdated(
  'tenants/{tenantId}/staff/{staffId}',
  async (event) => {
    const before = event.data?.before;
    const after = event.data?.after;
    if (!before || !after) return;
    const wasInactive = before.get('status') === 'inactive';
    const isInactive = after.get('status') === 'inactive';
    if (wasInactive === isInactive) return;

    const { tenantId, staffId } = event.params;

    // Os eventos podem chegar fora de ordem: vale o que o documento diz
    // AGORA, e não o que dizia neste evento. Senão, desligar e voltar a
    // ligar depressa podia acabar com a conta bloqueada.
    const current = await after.ref.get();
    if (!current.exists) return;
    const disabled = current.get('status') === 'inactive';

    const auth = getAuth();
    const user = await auth.getUser(staffId).catch((error: unknown) => {
      if ((error as { code?: string }).code === 'auth/user-not-found') return null;
      throw error;
    });
    // A conta tem de ser deste estúdio. O id do documento é escrito por um
    // Gestor, e não pode servir para bloquear alguém de outro ginásio.
    if (!user || user.customClaims?.tenantId !== tenantId) return;

    await auth.updateUser(staffId, { disabled });
    if (disabled) await auth.revokeRefreshTokens(staffId);
  },
);
