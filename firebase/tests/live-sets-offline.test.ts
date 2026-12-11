// Marcar, corrigir e anular séries sem esperar pelo servidor.
//
// A app deixou de usar transações para corrigir e anular (ver a nota em
// `firebase_workout_session_repository.dart`). Estes testes fazem as
// MESMAS escritas, com o SDK e as Rules a sério, nas duas situações que
// os testes em Dart não conseguem montar: sem rede, e com duas pessoas a
// escrever na mesma sessão.
//
// O que NÃO provam: que o código Dart emite exatamente estas escritas.
// Isso está em `test/infrastructure/workout_session_repository_test.dart`.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import {
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  arrayRemove,
  arrayUnion,
  disableNetwork,
  doc,
  enableNetwork,
  getDoc,
  setDoc,
  Timestamp,
  updateDoc,
  waitForPendingWrites,
  writeBatch,
  type Firestore,
} from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';

const TENANT = 'tenant_live_sets';
const RITA = 'member_rita';
const ANA = 'instructor_ana';
const MEMBER = `tenants/${TENANT}/members/${RITA}`;
const SESSION = `${MEMBER}/workoutSessions/em_curso`;

type Serie = {
  exerciseId: string;
  setNumber: number;
  reps: number;
  load: number;
  completedAt: Timestamp;
  loadHistoryId: string;
};

let testEnv: RulesTestEnvironment;

beforeAll(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-gym-saas-dev-live-sets',
    firestore: {
      rules: readFileSync(
        path.join(path.dirname(fileURLToPath(import.meta.url)), '..', '..', 'firestore.rules'),
        'utf8',
      ),
      host: 'localhost',
      port: 8080,
    },
  });
});

afterAll(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore() as unknown as Firestore;
    await setDoc(doc(db, MEMBER), { name: 'Rita', status: 'active' });
    await setDoc(doc(db, SESSION), {
      workoutName: 'Treino A',
      startedAt: Timestamp.now(),
      finishedAt: null,
      performedBy: RITA,
      sets: [],
    });
  });
});

function as(uid: string, roles: string[]): Firestore {
  return testEnv
    .authenticatedContext(uid, { tenantId: TENANT, roles })
    .firestore() as unknown as Firestore;
}

function serie(setNumber: number, load: number, id = `carga_${setNumber}_${load}`): Serie {
  return {
    exerciseId: 'ex_supino',
    setNumber,
    reps: 8,
    load,
    completedAt: Timestamp.now(),
    loadHistoryId: id,
  };
}

const carga = (s: Serie) => ({
  exerciseId: s.exerciseId,
  load: s.load,
  reps: s.reps,
  recordedAt: s.completedAt,
  sessionId: 'em_curso',
});

function registar(db: Firestore, s: Serie): Promise<void> {
  const batch = writeBatch(db);
  batch.update(doc(db, SESSION), { sets: arrayUnion(s) });
  batch.set(doc(db, `${MEMBER}/loadHistory/${s.loadHistoryId}`), carga(s));
  return batch.commit();
}

function anular(db: Firestore, s: Serie): Promise<void> {
  const batch = writeBatch(db);
  batch.update(doc(db, SESSION), { sets: arrayRemove(s) });
  batch.delete(doc(db, `${MEMBER}/loadHistory/${s.loadHistoryId}`));
  return batch.commit();
}

function corrigir(db: Firestore, antes: Serie, depois: Serie): Promise<void> {
  const batch = writeBatch(db);
  batch.delete(doc(db, `${MEMBER}/loadHistory/${antes.loadHistoryId}`));
  batch.set(doc(db, `${MEMBER}/loadHistory/${depois.loadHistoryId}`), carga(depois));
  batch.update(doc(db, SESSION), { sets: arrayRemove(antes) });
  batch.update(doc(db, SESSION), { sets: arrayUnion(depois) });
  return batch.commit();
}

/** O que ficou no SERVIDOR, e não na cache de quem escreveu. */
async function noServidor(): Promise<{ series: string[]; cargas: number[] }> {
  let resultado = { series: [] as string[], cargas: [] as number[] };
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const sets = ((await db.doc(SESSION).get()).get('sets') ?? []) as Serie[];
    const historico = await db.collection(`${MEMBER}/loadHistory`).get();
    resultado = {
      series: sets.map((s) => `${s.setNumber}:${s.load}`).sort(),
      cargas: historico.docs.map((d) => d.get('load') as number).sort((a, b) => a - b),
    };
  });
  return resultado;
}

describe('Séries sem esperar pelo servidor', () => {
  it('marcar, corrigir e anular sem rede chega certo quando ela volta', async () => {
    const db = as(RITA, ['member']);
    await getDoc(doc(db, SESSION));
    await disableNetwork(db);

    // Nenhuma destas promessas se resolve sem rede: é por isso que a app
    // não pode esperar por elas para desbloquear o botão.
    const primeira = serie(1, 6);
    const segunda = serie(2, 70);
    const escritas = [
      registar(db, primeira),
      registar(db, segunda),
      corrigir(db, primeira, { ...serie(1, 60), completedAt: primeira.completedAt }),
      anular(db, segunda),
    ];

    expect(await noServidor()).toEqual({ series: [], cargas: [] });

    await enableNetwork(db);
    await Promise.all(escritas);
    await waitForPendingWrites(db);

    expect(await noServidor()).toEqual({ series: ['1:60'], cargas: [60] });
  });

  it('a instrutora anula enquanto a aluna regista, e nada se perde', async () => {
    const ana = as(ANA, ['instructor']);
    const rita = as(RITA, ['member']);
    const primeira = serie(1, 60);
    await registar(ana, primeira);

    await Promise.all([anular(ana, primeira), registar(rita, serie(2, 65))]);

    expect(await noServidor()).toEqual({ series: ['2:65'], cargas: [65] });
  });

  it('60 e 60.0 são a mesma carga para quem apaga', async () => {
    // O Android grava a carga como decimal; a web lê-a e devolve-a como
    // inteiro. Se o servidor as achasse diferentes, uma série marcada
    // num telemóvel não se conseguia anular no browser.
    const db = as(RITA, ['member']);
    const completedAt = { timestampValue: '2026-12-10T18:00:00Z' };
    const resposta = await fetch(
      `http://localhost:8080/v1/projects/demo-gym-saas-dev-live-sets/databases/(default)/documents/${SESSION}?updateMask.fieldPaths=sets`,
      {
        method: 'PATCH',
        headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
        body: JSON.stringify({
          fields: {
            sets: {
              arrayValue: {
                values: [{ mapValue: { fields: { load: { doubleValue: 60 }, completedAt } } }],
              },
            },
          },
        }),
      },
    );
    expect(resposta.ok).toBe(true);

    const [lida] = (await getDoc(doc(db, SESSION))).get('sets') as unknown[];
    await updateDoc(doc(db, SESSION), { sets: arrayRemove(lida) });

    expect((await noServidor()).series).toEqual([]);
  });
});
