// Desligar alguém da equipa tira-lhe mesmo o acesso.
//
// O `status` vivia só no documento: um instrutor que saísse do estúdio
// continuava a entrar e a ler a lista de alunos. São três portas, e cada
// uma tem aqui o seu teste:
//
//   1. O login — `onStaffStatusChanged` bloqueia a conta no Auth.
//   2. As leituras diretas — as Security Rules.
//   3. As Cloud Functions — `lib/callerContext.ts`.
//
// A 2 e a 3 existem por causa do token já emitido, que vale até uma hora
// depois de o login ser bloqueado. Por isso são testadas com um token
// obtido ANTES de a conta ser desligada, como acontece na vida real.
//
// Precisa dos emuladores Firestore + Functions + Auth.

import { initializeApp as initializeAdminApp } from 'firebase-admin/app';
import { getAuth as getAdminAuth } from 'firebase-admin/auth';
import { getFirestore as getAdminFirestore } from 'firebase-admin/firestore';
import { deleteApp, initializeApp, type FirebaseApp } from 'firebase/app';
import {
  connectAuthEmulator,
  getAuth,
  signInWithEmailAndPassword,
  type Auth,
} from 'firebase/auth';
import {
  collection,
  connectFirestoreEmulator,
  doc,
  getDocFromServer,
  getDocsFromServer,
  getFirestore,
  updateDoc,
  type Firestore,
} from 'firebase/firestore';
import {
  connectFunctionsEmulator,
  getFunctions,
  httpsCallable,
  type Functions,
} from 'firebase/functions';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';

const PROJECT_ID = 'demo-gym-saas-dev';
const TENANT_ID = 'tenant_deactivated_test';
const OTHER_TENANT_ID = 'tenant_deactivated_other';
const PASSWORD = 'password-de-teste-123';

process.env.FIRESTORE_EMULATOR_HOST ??= 'localhost:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ??= 'localhost:9099';

const adminApp = initializeAdminApp({ projectId: PROJECT_ID }, 'admin-deactivated');
const adminAuth = getAdminAuth(adminApp);
const adminDb = getAdminFirestore(adminApp);

interface Session {
  auth: Auth;
  db: Firestore;
  functions: Functions;
}

const apps: FirebaseApp[] = [];

async function createStaff(uid: string, roles: string[], tenantId = TENANT_ID) {
  await adminAuth.deleteUser(uid).catch(() => undefined);
  await adminAuth.createUser({ uid, email: `${uid}@teste.pt`, password: PASSWORD });
  await adminAuth.setCustomUserClaims(uid, { tenantId, roles });
  await adminDb
    .doc(`tenants/${tenantId}/staff/${uid}`)
    .set({ name: uid, email: `${uid}@teste.pt`, roles, status: 'active' });
}

async function signIn(uid: string): Promise<Session> {
  const app = initializeApp(
    { projectId: PROJECT_ID, apiKey: 'demo-api-key' },
    `${uid}-${apps.length}`,
  );
  apps.push(app);
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://localhost:9099', { disableWarnings: true });
  await signInWithEmailAndPassword(auth, `${uid}@teste.pt`, PASSWORD);
  const db = getFirestore(app);
  connectFirestoreEmulator(db, 'localhost', 8080);
  const functions = getFunctions(app, 'europe-west1');
  connectFunctionsEmulator(functions, 'localhost', 5001);
  return { auth, db, functions };
}

/** O trigger corre depois da escrita: espera por ele, sem adivinhar quanto. */
async function waitForDisabled(uid: string, expected: boolean) {
  const deadline = Date.now() + 15_000;
  while (Date.now() < deadline) {
    if ((await adminAuth.getUser(uid)).disabled === expected) return;
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  throw new Error(`${uid}: disabled nunca passou a ${expected}`);
}

const members = (s: Session) => collection(s.db, `tenants/${TENANT_ID}/members`);
const staffDoc = (s: Session, uid: string) =>
  doc(s.db, `tenants/${TENANT_ID}/staff/${uid}`);

beforeAll(async () => {
  for (const t of [TENANT_ID, OTHER_TENANT_ID]) {
    await adminDb.recursiveDelete(adminDb.doc(`tenants/${t}`));
    await adminDb.doc(`tenants/${t}`).set({ name: t });
  }
  await adminDb
    .doc(`tenants/${TENANT_ID}/members/deact_member`)
    .set({ name: 'Aluno', memberNumber: '000001', status: 'active' });
  await createStaff('deact_manager', ['manager']);
  await createStaff('deact_manager_2', ['manager']);
  await createStaff('deact_instructor', ['instructor']);
  await createStaff('deact_outsider', ['instructor'], OTHER_TENANT_ID);
});

afterAll(async () => {
  await Promise.all(apps.map((app) => deleteApp(app)));
});

describe('conta da equipa desligada', () => {
  it('perde o login, as leituras e as funções — e recupera tudo ao ser religada', async () => {
    const manager = await signIn('deact_manager');
    const instructor = await signIn('deact_instructor');

    // Antes: entra e lê.
    expect((await getDocsFromServer(members(instructor))).size).toBe(1);

    await httpsCallable(manager.functions, 'deactivateInstructor')({
      staffId: 'deact_instructor',
    });

    // Com o token que já tinha, que continua válido.
    await expect(getDocsFromServer(members(instructor))).rejects.toMatchObject({
      code: 'permission-denied',
    });
    await expect(
      httpsCallable(instructor.functions, 'assignMembersToOccurrence')({
        occurrenceId: 'x',
        memberIds: ['deact_member'],
      }),
    ).rejects.toMatchObject({
      code: 'functions/permission-denied',
      message: expect.stringContaining('desativada'),
    });

    // A própria ficha continua legível: é como a app sabe o que explicar.
    const own = await getDocFromServer(staffDoc(instructor, 'deact_instructor'));
    expect(own.get('status')).toBe('inactive');
    // A dos colegas não.
    await expect(
      getDocFromServer(staffDoc(instructor, 'deact_manager')),
    ).rejects.toMatchObject({ code: 'permission-denied' });

    await waitForDisabled('deact_instructor', true);
    await expect(signIn('deact_instructor')).rejects.toMatchObject({
      code: 'auth/user-disabled',
    });

    // Religar é uma escrita direta da app.
    await updateDoc(staffDoc(manager, 'deact_instructor'), { status: 'active' });
    await waitForDisabled('deact_instructor', false);
    const back = await signIn('deact_instructor');
    expect((await getDocsFromServer(members(back))).size).toBe(1);
  });

  it('um Gestor desligado por escrita direta também perde tudo', async () => {
    const manager = await signIn('deact_manager');
    const other = await signIn('deact_manager_2');

    await updateDoc(staffDoc(manager, 'deact_manager_2'), { status: 'inactive' });

    // Não se pode religar a si próprio.
    await expect(
      updateDoc(staffDoc(other, 'deact_manager_2'), { status: 'active' }),
    ).rejects.toMatchObject({ code: 'permission-denied' });
    await waitForDisabled('deact_manager_2', true);
  });

  it('um Gestor não se desliga a si próprio', async () => {
    const manager = await signIn('deact_manager');
    await expect(
      updateDoc(staffDoc(manager, 'deact_manager'), { status: 'inactive' }),
    ).rejects.toMatchObject({ code: 'permission-denied' });
    await expect(
      httpsCallable(manager.functions, 'deactivateInstructor')({
        staffId: 'deact_manager',
      }),
    ).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    // O resto da própria ficha continua editável.
    await updateDoc(staffDoc(manager, 'deact_manager'), { modalityIds: ['m1'] });
  });

  it('não serve para bloquear alguém de outro estúdio', async () => {
    const ghost = adminDb.doc(`tenants/${TENANT_ID}/staff/deact_outsider`);
    await ghost.set({ name: 'fantasma', roles: ['instructor'], status: 'active' });
    await ghost.update({ status: 'inactive' });

    // Uma conta deste estúdio, mexida depois, prova que o trigger já correu.
    await createStaff('deact_marker', ['instructor']);
    await adminDb
      .doc(`tenants/${TENANT_ID}/staff/deact_marker`)
      .update({ status: 'inactive' });
    await waitForDisabled('deact_marker', true);

    expect((await adminAuth.getUser('deact_outsider')).disabled).toBe(false);
  });
});
