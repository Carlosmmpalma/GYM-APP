import { defineSecret } from 'firebase-functions/params';

/**
 * O servidor de email, num só endereço:
 * `smtps://utilizador:password@smtp.exemplo.com:465`.
 *
 * SMTP e não a API de um fornecedor: serve o Gmail, o Brevo, o Resend ou
 * o email do domínio do estúdio, e trocar é mudar o segredo. Carateres
 * especiais no utilizador/password vão codificados (`@` → `%40`).
 */
export const smtpUrl = defineSecret('SMTP_URL');

export async function sendMail(params: {
  to: string;
  fromName: string;
  subject: string;
  text: string;
  html: string;
}): Promise<void> {
  const { to, fromName, subject, text, html } = params;
  const url = smtpUrl.value().trim();
  if (!url) throw new Error('SMTP_URL não está configurado.');

  // O remetente é o utilizador do SMTP, que é o que o Gmail obriga de
  // qualquer maneira. Num fornecedor em que o utilizador não seja um
  // email, põe-se `MAIL_FROM` em `firebase/functions/.env`. Lido do
  // ambiente e não com `defineString`, que punha o deploy a perguntar.
  const address =
    process.env.MAIL_FROM || decodeURIComponent(new URL(url).username);
  // Carregado aqui e não no topo: `index.ts` importa todas as funções, e
  // marcar uma aula pagava no arranque uma biblioteca de email de que não
  // precisa.
  const { createTransport } = await import('nodemailer');
  const transport = createTransport({
    url,
    // Há alguém a olhar para um botão a rodar: os 2 minutos por omissão
    // do nodemailer são mais do que a própria função dura.
    connectionTimeout: 10_000,
    greetingTimeout: 10_000,
    socketTimeout: 15_000,
  });
  try {
    await transport.sendMail({
      from: { name: fromName, address },
      to: { name: '', address: to },
      subject,
      text,
      html,
    });
  } finally {
    transport.close();
  }
}

export function escapeHtml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}
