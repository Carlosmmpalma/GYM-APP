// Bloqueia o login das contas da equipa que já estavam desligadas.
//
// `onStaffStatusChanged` trata de quem for desligado daqui para a frente.
// Quem já estava com `status: inactive` antes dessa função existir nunca
// mais muda de estado, e ficava com o login aberto. As regras e as funções
// já o recusam; isto fecha a porta da frente.
//
// É idempotente. Correr uma vez, depois do deploy das funções:
//
//   node disable-inactive-staff.mjs --project=<id> --tenant=<tenant> --yes
//
// Sem `--yes` diz o que ia fazer e não faz nada.

import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

function arg(name) {
  const prefix = `--${name}=`;
  const found = process.argv.find((a) => a.startsWith(prefix));
  return found ? found.slice(prefix.length) : undefined;
}

const projectId = arg('project');
const tenantId = arg('tenant');
const confirmed = process.argv.includes('--yes');

if (!projectId || !tenantId) {
  console.error('Faltam argumentos: --project e --tenant.');
  process.exit(1);
}

initializeApp({ projectId });
const auth = getAuth();

const all = await getFirestore().collection(`tenants/${tenantId}/staff`).get();
const inactive = all.docs.filter((doc) => doc.get('status') === 'inactive');
console.log(`${all.size} conta(s) da equipa; ${inactive.length} desligada(s).`);

for (const doc of inactive) {
  const user = await auth.getUser(doc.id).catch(() => null);
  if (!user || user.customClaims?.tenantId !== tenantId) {
    console.log(`  ${doc.id}: sem conta neste estúdio — ignorada.`);
  } else if (user.disabled) {
    console.log(`  ${doc.id}: já estava bloqueada.`);
  } else if (!confirmed) {
    console.log(`  ${doc.id}: ia ser bloqueada.`);
  } else {
    await auth.updateUser(doc.id, { disabled: true });
    await auth.revokeRefreshTokens(doc.id);
    console.log(`  ${doc.id}: bloqueada.`);
  }
}
if (inactive.length > 0 && !confirmed) {
  console.log('Sem --yes: nada foi escrito.');
}
