// "Esqueci-me da password": o email tem de CHEGAR.
//
// Duas queixas de produção, uma a seguir à outra:
//   1. quem não tem email pedia a recuperação e a app dizia "enviado";
//   2. quem TEM email na ficha também não recebia nada.
//
// A segunda é a causa da primeira: a conta de um aluno tem um email
// inventado, e o da ficha nunca foi usado para nada. O teste que importa
// é por isso o do fim da linha — seguir o link do email recebido, mudar
// a password, e entrar com ela.
//
// O servidor de email é um SMTP mínimo aberto aqui, na porta que está em
// `firebase/functions/.secret.local`. O nodemailer fala com ele a sério.

import { createServer, type Server } from 'node:net';
import { initializeApp as initializeAdminApp } from 'firebase-admin/app';
import { getAuth as getAdminAuth } from 'firebase-admin/auth';
import { getFirestore as getAdminFirestore } from 'firebase-admin/firestore';
import { deleteApp, initializeApp as initializeClientApp } from 'firebase/app';
import {
  confirmPasswordReset,
  connectAuthEmulator,
  getAuth,
  signInWithEmailAndPassword,
} from 'firebase/auth';
import { connectFunctionsEmulator, getFunctions, httpsCallable } from 'firebase/functions';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';

process.env.FIREBASE_AUTH_EMULATOR_HOST ??= 'localhost:9099';

const PROJECT_ID = 'demo-gym-saas-dev';
const TENANT_ID = 'tenant_reset_email';
const LOGIN_RITA = 'member-000001@tenant-reset-email.gymsaas.internal';

const adminApp = initializeAdminApp({ projectId: PROJECT_ID }, 'admin-reset-email');
const adminAuth = getAdminAuth(adminApp);
const adminFirestore = getAdminFirestore(adminApp);

// Sem sessão nenhuma, de propósito: quem pede isto não a tem.
const clientApp = initializeClientApp(
  { projectId: PROJECT_ID, apiKey: 'demo-key' },
  'client-reset-email',
);
const clientAuth = getAuth(clientApp);
connectAuthEmulator(clientAuth, 'http://localhost:9099', { disableWarnings: true });
const functions = getFunctions(clientApp, 'europe-west1');
connectFunctionsEmulator(functions, 'localhost', 5001);

interface Mensagem {
  para: string;
  corpo: string;
}
let caixa: Mensagem[] = [];
let recusar = false;
let smtp: Server;

/** O suficiente do protocolo para o nodemailer entregar uma mensagem. */
function abrirSmtp(): Promise<Server> {
  const server = createServer((socket) => {
    let para = '';
    let corpo = '';
    let emDados = false;
    let resto = '';
    socket.on('error', () => undefined);
    socket.write('220 teste\r\n');
    socket.on('data', (bloco) => {
      resto += bloco.toString('utf8');
      let fim: number;
      while ((fim = resto.indexOf('\r\n')) >= 0) {
        const linha = resto.slice(0, fim);
        resto = resto.slice(fim + 2);
        if (emDados) {
          if (linha === '.') {
            emDados = false;
            caixa.push({ para, corpo });
            corpo = '';
            socket.write('250 ok\r\n');
          } else {
            corpo += `${linha}\r\n`;
          }
          continue;
        }
        const comando = linha.toUpperCase();
        if (comando.startsWith('EHLO')) socket.write('250-teste\r\n250 AUTH PLAIN\r\n');
        else if (comando.startsWith('AUTH')) socket.write('235 ok\r\n');
        else if (comando.startsWith('RCPT')) {
          para = /<(.+)>/.exec(linha)?.[1] ?? '';
          socket.write(recusar ? '550 recusado\r\n' : '250 ok\r\n');
        } else if (comando === 'DATA') {
          emDados = true;
          socket.write('354 segue\r\n');
        } else if (comando === 'QUIT') socket.end('221 adeus\r\n');
        else socket.write('250 ok\r\n');
      }
    });
  });
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(2525, '127.0.0.1', () => resolve(server));
  });
}

/** Desfaz o quoted-printable: um link comprido vem partido em linhas. */
function texto(mensagem: Mensagem): string {
  const semQuebras = mensagem.corpo.replace(/=\r\n/g, '');
  return Buffer.from(
    semQuebras.replace(/=([0-9A-F]{2})/g, (_, hex: string) =>
      String.fromCharCode(parseInt(hex, 16)),
    ),
    'latin1',
  ).toString('utf8');
}

function codigo(mensagem: Mensagem): string {
  const link = /https?:\/\/\S+oobCode=\S+/.exec(texto(mensagem))?.[0];
  if (!link) throw new Error(`Email sem link:\n${texto(mensagem)}`);
  // A nossa página e não a do Firebase, e o código a seguir ao `#`.
  const url = new URL(link);
  expect(url.pathname).toBe('/recuperar/');
  return new URLSearchParams(url.hash.slice(1)).get('oobCode')!;
}

async function conta(
  uid: string,
  email: string,
  extra: { tenantId?: string; disabled?: boolean; roles?: string[] } = {},
): Promise<void> {
  await adminAuth.deleteUser(uid).catch(() => {});
  await adminAuth.createUser({
    uid,
    email,
    password: 'Esquecida123',
    disabled: extra.disabled ?? false,
  });
  await adminAuth.setCustomUserClaims(uid, {
    tenantId: extra.tenantId ?? TENANT_ID,
    roles: extra.roles ?? ['member'],
  });
}

async function pedir(identifier: string): Promise<string> {
  const result = await httpsCallable<unknown, { outcome: string }>(
    functions,
    'requestPasswordReset',
  )({ tenantId: TENANT_ID, identifier });
  return result.data.outcome;
}

async function limparContadores(): Promise<void> {
  const contadores = await adminFirestore
    .collection('_rateLimits')
    .where('operation', '==', 'requestPasswordReset')
    .get();
  await Promise.all(contadores.docs.map((doc) => doc.ref.delete()));
}

beforeAll(async () => {
  smtp = await abrirSmtp();
  const tenant = adminFirestore.doc(`tenants/${TENANT_ID}`);
  await tenant.set({ name: 'Estúdio de Teste' });

  const membros: Array<[string, string, string, string]> = [
    ['reset_rita', '000001', 'Rita', 'rita@reset-email.test'],
    ['reset_bruno', '000002', 'Bruno', ''],
    ['reset_filho_a', '000003', 'Filho A', 'mae@reset-email.test'],
    ['reset_filho_b', '000004', 'Filho B', 'mae@reset-email.test'],
    ['reset_torto', '000005', 'Torto', 'não tem'],
    ['reset_maiuscula', '000006', 'Maria', 'Maria@reset-email.test'],
  ];
  for (const [uid, memberNumber, name, email] of membros) {
    await conta(uid, `member-${memberNumber}@tenant-reset-email.gymsaas.internal`);
    await tenant.collection('members').doc(uid).set({ name, memberNumber, email });
  }
  await conta('reset_staff', 'ana@reset-email.test', { roles: ['instructor'] });
  await conta('reset_outro', 'outro@reset-email.test', { tenantId: 'outro_tenant' });
  await conta('reset_inativo', 'saiu@reset-email.test', { disabled: true });
});

beforeEach(async () => {
  caixa = [];
  recusar = false;
  await limparContadores();
});

afterAll(async () => {
  await limparContadores();
  await deleteApp(clientApp);
  await new Promise((resolve) => smtp.close(resolve));
});

describe('Recuperar a password', () => {
  it('aluno com email na ficha: recebe, muda a password, e ENTRA', async () => {
    expect(await pedir('000001')).toBe('sent');

    expect(caixa.map((m) => m.para)).toEqual(['rita@reset-email.test']);
    expect(texto(caixa[0])).toContain('nº de sócio 000001');
    expect(texto(caixa[0])).not.toContain('gymsaas.internal');

    await confirmPasswordReset(clientAuth, codigo(caixa[0]), 'ANovaDaRita1');
    const sessao = await signInWithEmailAndPassword(clientAuth, LOGIN_RITA, 'ANovaDaRita1');
    expect(sessao.user.uid).toBe('reset_rita');
  });

  it('também se pede escrevendo o email da ficha', async () => {
    expect(await pedir(' Rita@Reset-Email.test ')).toBe('sent');
    expect(caixa.map((m) => m.para)).toEqual(['rita@reset-email.test']);
  });

  it('a ficha pode ter a maiúscula que o teclado pôs', async () => {
    expect(await pedir('maria@reset-email.test')).toBe('sent');
    expect(caixa.map((m) => m.para)).toEqual(['Maria@reset-email.test']);
  });

  it('aluno SEM email: não há para onde enviar, e a app fica a sabê-lo', async () => {
    expect(await pedir('000002')).toBe('no_email');
    expect(await pedir('000005')).toBe('no_email');
    expect(caixa).toEqual([]);
  });

  it('dois irmãos com o email da mãe: um link para cada conta', async () => {
    expect(await pedir('mae@reset-email.test')).toBe('sent');

    expect(caixa).toHaveLength(2);
    expect(caixa.map((m) => /sócio (\d+)/.exec(texto(m))?.[1]).sort()).toEqual([
      '000003',
      '000004',
    ]);
  });

  it('staff recebe no email com que entra', async () => {
    expect(await pedir('ana@reset-email.test')).toBe('sent');
    expect(caixa.map((m) => m.para)).toEqual(['ana@reset-email.test']);
  });

  it('desconhecido, desativado, de outro estúdio ou inventado: igual', async () => {
    expect(await pedir('999999')).toBe('no_email');
    expect(await pedir('ninguem@reset-email.test')).toBe('no_email');
    expect(await pedir('saiu@reset-email.test')).toBe('no_email');
    expect(await pedir('outro@reset-email.test')).toBe('no_email');
    expect(await pedir(LOGIN_RITA)).toBe('no_email');
    expect(caixa).toEqual([]);
  });

  it('se o servidor de email recusar, não se diz que seguiu', async () => {
    recusar = true;
    await expect(pedir('000001')).rejects.toMatchObject({
      code: 'functions/failed-precondition',
    });
    // O staff tem alternativa: o Firebase conhece o email dele.
    expect(await pedir('ana@reset-email.test')).toBe('use_auth');
  });

  it('ninguém enche a caixa de correio de outra pessoa', async () => {
    for (let i = 0; i < 3; i += 1) await pedir('000001');
    await expect(pedir('000001')).rejects.toMatchObject({
      code: 'functions/resource-exhausted',
    });
    expect(caixa).toHaveLength(3);
  });
});
