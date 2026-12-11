import { createHash } from 'node:crypto';

import { getAuth, type UserRecord } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { z } from 'zod';

import { buildSyntheticEmail } from './lib/loginIdentifier';
import { escapeHtml, sendMail, smtpUrl } from './lib/mailer';
import { enforceRateLimit } from './lib/rateLimit';
import { parseInput } from './lib/validation';

const inputSchema = z.object({
  tenantId: z.string().min(1),
  /** O que a pessoa escreveu no login: nº de sócio ou email. */
  identifier: z.string().trim().min(1).max(200),
});

/** Os emails de login gerados para os alunos. Nenhum tem caixa de
 *  correio — ver `lib/loginIdentifier.ts`. */
const SYNTHETIC_DOMAIN = '.gymsaas.internal';

/** Irmãos inscritos com o email da mãe recebem todos o seu link; mais do
 *  que isto já não é uma família. */
const MAX_ACCOUNTS_PER_EMAIL = 5;

interface Target {
  uid: string;
  /** O email da conta no Firebase Auth. */
  loginEmail: string;
  /** Para onde a mensagem vai. */
  to: string;
  name: string;
  memberNumber?: string;
}

/**
 * "Esqueci-me da password", para alunos e staff.
 *
 * ## O que estava mal
 *
 * Um aluno entra por nº de sócio, e a conta dele no Firebase Auth tem um
 * email inventado. O email que está na ficha é só contacto: o Firebase
 * não sabe que existe. Logo `sendPasswordResetEmail` nunca podia chegar
 * a um aluno, tivesse ou não email na ficha — e, com a proteção contra
 * enumeração, respondia com sucesso na mesma. A app dizia "enviado".
 *
 * Aqui gera-se o link para a conta certa (`generatePasswordResetLink`,
 * que aceita o email inventado porque não envia nada) e manda-se nós
 * para o email da ficha.
 *
 * ## `outcome`
 *
 *  - `sent`: seguiu.
 *  - `no_email`: não há para onde enviar — e a app manda contactar o
 *    estúdio. Não distingue "não existe" de "existe sem email".
 *  - `use_auth`: staff, e o nosso SMTP falhou. O email do staff é mesmo
 *    o do login, por isso a app pede ao Firebase que envie ele.
 *
 * ## Sem sessão
 *
 * É pública por necessidade, e `no_email` diz um pouco mais do que o
 * login ("nunca confirmar se um nº existe"). Foi uma escolha: deixar
 * alguém à espera de um email que não vem é pior. Daí os limites — por
 * origem, global (o IP vem de um cabeçalho que se pode forjar) e por
 * conta, para ninguém encher a caixa de correio de outra pessoa.
 */
export const requestPasswordReset = onCall(
  { secrets: [smtpUrl] },
  async (request) => {
    const { tenantId, identifier } = parseInput(inputSchema, request.data);

    // Em hash: o contador só precisa de distinguir origens, e um IP em
    // claro é um dado pessoal que não há razão para guardar.
    const origin = createHash('sha256')
      .update(request.rawRequest.ip ?? 'desconhecida')
      .digest('hex')
      .slice(0, 32);
    await limit(`ip_${origin}`, 10, 300);
    await limit('global', 100, 300);

    const staff = identifier.includes('@')
      ? await findStaff(tenantId, identifier)
      : null;
    const targets = staff
      ? [staff]
      : identifier.includes('@')
        ? await findMembersByContactEmail(tenantId, identifier)
        : await findMemberByNumber(tenantId, identifier);
    if (targets.length === 0) return { outcome: 'no_email' };

    for (const target of targets) await limit(`conta_${target.uid}`, 3, 3600);

    const tenant = await getFirestore().collection('tenants').doc(tenantId).get();
    const studio = (tenant.get('name') as string | undefined) ?? 'O teu estúdio';

    try {
      for (const target of targets) await sendReset(target, studio);
    } catch (error) {
      // Só a razão: nem o link nem a morada vão para os logs.
      logger.error('Email de recuperação não enviado', {
        reason: error instanceof Error ? error.message : String(error),
      });
      if (staff) return { outcome: 'use_auth' };
      throw new HttpsError(
        'failed-precondition',
        'Não foi possível enviar o email agora. Contacta o estúdio: ' +
          'dão-te uma password nova na hora.',
      );
    }
    return { outcome: 'sent' };
  },
);

function limit(uid: string, maxCalls: number, windowSeconds: number) {
  return enforceRateLimit({
    uid,
    operation: 'requestPasswordReset',
    maxCalls,
    windowSeconds,
  });
}

/** A conta, se existir, estiver ativa e for deste estúdio. */
async function usableAccount(
  tenantId: string,
  lookup: Promise<UserRecord>,
): Promise<(UserRecord & { email: string }) | null> {
  try {
    const user = await lookup;
    const usable =
      !user.disabled && user.customClaims?.tenantId === tenantId && user.email;
    return usable ? (user as UserRecord & { email: string }) : null;
  } catch (error) {
    const code = (error as { code?: string })?.code;
    if (code === 'auth/user-not-found' || code === 'auth/invalid-email') {
      return null;
    }
    throw error;
  }
}

async function findStaff(tenantId: string, email: string): Promise<Target | null> {
  const user = await usableAccount(tenantId, getAuth().getUserByEmail(email));
  if (!user || user.email.endsWith(SYNTHETIC_DOMAIN)) return null;
  return {
    uid: user.uid,
    loginEmail: user.email,
    to: user.email,
    name: user.displayName ?? '',
  };
}

async function findMemberByNumber(
  tenantId: string,
  memberNumber: string,
): Promise<Target[]> {
  const user = await usableAccount(
    tenantId,
    getAuth().getUserByEmail(buildSyntheticEmail(tenantId, memberNumber)),
  );
  if (!user) return [];
  const member = await getFirestore()
    .collection('tenants')
    .doc(tenantId)
    .collection('members')
    .doc(user.uid)
    .get();
  const target = toTarget(user, member);
  return target ? [target] : [];
}

async function findMembersByContactEmail(
  tenantId: string,
  email: string,
): Promise<Target[]> {
  // A ficha guarda o email como foi escrito. Estas formas cobrem o que
  // acontece na prática: o teclado a pôr maiúscula no início, seja aqui
  // ou em quem preencheu a ficha.
  const lower = email.toLowerCase();
  const variants = [
    ...new Set([email, lower, lower[0].toUpperCase() + lower.slice(1)]),
  ];
  const members = await getFirestore()
    .collection('tenants')
    .doc(tenantId)
    .collection('members')
    .where('email', 'in', variants)
    .limit(MAX_ACCOUNTS_PER_EMAIL)
    .get();

  const targets: Target[] = [];
  for (const member of members.docs) {
    const user = await usableAccount(tenantId, getAuth().getUser(member.id));
    const target = user && toTarget(user, member);
    if (target) targets.push(target);
  }
  return targets;
}

function toTarget(
  user: UserRecord & { email: string },
  member: FirebaseFirestore.DocumentSnapshot,
): Target | null {
  const to = ((member.get('email') as string | undefined) ?? '').trim();
  // O campo da ficha é texto livre; um valor que não é um email é o
  // mesmo que não ter nenhum.
  if (!z.string().email().safeParse(to).success) return null;
  return {
    uid: user.uid,
    loginEmail: user.email,
    to,
    name: (member.get('name') as string | undefined) ?? '',
    memberNumber: member.get('memberNumber') as string | undefined,
  };
}

/**
 * O link para a nossa página (`web/recuperar/index.html`) e não para a do
 * Firebase, que não tem marca e mostrava ao aluno o email inventado.
 *
 * O código vai a seguir ao `#` para não ficar nos registos de nenhum
 * servidor. `RESET_PAGE_URL` (em `firebase/functions/.env`) é para quando
 * o estúdio tiver domínio próprio.
 */
async function resetPageLink(loginEmail: string): Promise<string> {
  const code = new URL(
    await getAuth().generatePasswordResetLink(loginEmail),
  ).searchParams.get('oobCode');
  if (!code) throw new Error('O Firebase devolveu um link sem código.');
  const page =
    process.env.RESET_PAGE_URL ||
    `https://${process.env.GCLOUD_PROJECT}.web.app/recuperar/`;
  return `${page}#oobCode=${encodeURIComponent(code)}`;
}

async function sendReset(target: Target, studio: string): Promise<void> {
  const href = await resetPageLink(target.loginEmail);

  const greeting = target.name ? `Olá, ${target.name}` : 'Olá';
  const account = target.memberNumber
    ? `A tua conta entra com o nº de sócio ${target.memberNumber}.`
    : `A tua conta entra com o email ${target.loginEmail}.`;
  const intro =
    `Recebemos um pedido para mudar a password da tua conta na app ${studio}. ` +
    'Escolhe uma nova aqui:';
  const ignore =
    'Se não foste tu, ignora este email: a tua password não mudou.';

  await sendMail({
    to: target.to,
    fromName: studio,
    subject: `${studio}: escolher uma password nova`,
    text: [`${greeting},`, intro, href, account, ignore, studio].join('\n\n'),
    html: resetEmailHtml({ studio, greeting, intro, href, account, ignore }),
  });
}

/**
 * Tabelas e estilos em linha: é o que o Gmail e o Outlook respeitam. A
 * marca vai em texto e não em imagem, porque as imagens vêm bloqueadas
 * quando a mensagem é de um remetente novo — que é sempre, aqui.
 */
function resetEmailHtml(parts: {
  studio: string;
  greeting: string;
  intro: string;
  href: string;
  account: string;
  ignore: string;
}): string {
  const studio = escapeHtml(parts.studio);
  const href = escapeHtml(parts.href);
  const p = (text: string, style = '') =>
    `<p style="margin:0 0 16px;${style}">${text}</p>`;
  return `<!DOCTYPE html>
<html lang="pt-PT">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${studio}</title></head>
<body style="margin:0;padding:0;background:#f1f1f3">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f1f1f3"><tr><td align="center" style="padding:24px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;background:#ffffff;border-radius:12px;overflow:hidden;font-family:Arial,Helvetica,sans-serif;font-size:16px;line-height:1.5;color:#1d1d1f">
<tr><td style="background:#0B0B0C;border-bottom:4px solid #E11D2E;padding:22px 28px;color:#F3F1EC;font-size:18px;font-weight:bold;font-style:italic;letter-spacing:1px;text-transform:uppercase">${studio}</td></tr>
<tr><td style="padding:28px 28px 12px">
${p(`${escapeHtml(parts.greeting)},`)}
${p(escapeHtml(parts.intro))}
<table role="presentation" cellpadding="0" cellspacing="0" style="margin:0 0 20px"><tr><td style="background:#E11D2E;border-radius:8px"><a href="${href}" style="display:inline-block;padding:14px 24px;color:#ffffff;font-weight:bold;text-decoration:none">Escolher password nova</a></td></tr></table>
${p(escapeHtml(parts.account))}
${p(escapeHtml(parts.ignore), 'color:#6b6b72;font-size:14px')}
${p(`Se o botão não abrir, copia este endereço para o browser:<br><a href="${href}" style="color:#c4122a;word-break:break-all">${href}</a>`, 'color:#6b6b72;font-size:13px')}
</td></tr>
</table>
</td></tr></table>
</body>
</html>`;
}
