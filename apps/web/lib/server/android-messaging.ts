import { sign } from 'node:crypto';
import { readFile } from 'node:fs/promises';

const tokenEndpoint = 'https://oauth2.googleapis.com/token';
type Credentials = { project_id: string; client_email: string; private_key: string };
export type Delivery = { notification_id: string; device_id: string; token: string; message_title?: string | null };
type Sender = { project: string; access: string; expires: number };
let cached: Sender | undefined;

export async function androidSender(path: string): Promise<Sender> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.expires > now + 120) return cached;
  const account = JSON.parse(await readFile(path, 'utf8')) as Credentials;
  const encode = (obj: object) => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const payload = encode({
    iss: account.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: tokenEndpoint, iat: now, exp: now + 3600,
  });
  const input = encode({ alg: 'RS256', typ: 'JWT' }) + '.' + payload;
  const signature = sign('RSA-SHA256', Buffer.from(input), account.private_key).toString('base64url');
  const response = await fetch(tokenEndpoint, {
    method: 'POST', signal: AbortSignal.timeout(8000), cache: 'no-store',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: input + '.' + signature,
    }),
  });
  if (!response.ok) throw new Error('Firebase authorization unavailable');
  const result = await response.json() as { access_token: string; expires_in: number };
  if (!result.access_token || !account.project_id) throw new Error('Missing Firebase configuration');
  cached = { access: result.access_token, project: account.project_id, expires: now + result.expires_in };
  return cached;
}

export async function deliverAndroid(sender: Sender, item: Delivery): Promise<'sent' | 'retry' | 'unregistered'> {
  try {
    const response = await fetch('https://fcm.googleapis.com/v1/projects/' + encodeURIComponent(sender.project) + '/messages:send', {
      method: 'POST', signal: AbortSignal.timeout(8000), cache: 'no-store',
      headers: { Authorization: 'Bearer ' + sender.access, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message: {
        token: item.token,
        data: {
          device_id: item.device_id, notification_id: item.notification_id,
          ...(item.message_title ? { title: item.message_title, conversation: '1' } : {}),
        },
        android: { priority: 'HIGH', ttl: '3600s', restricted_package_name: 'com.sufaraaalquran.app' },
      } }),
    });
    if (response.ok) return 'sent';
    if (response.status === 401) cached = undefined;
    const result = await response.json() as { error?: { details?: { errorCode?: string }[] } };
    if (result.error?.details?.some(d => d.errorCode === 'UNREGISTERED')) return 'unregistered';
  } catch {
    // A timeout is recoverable. Never log a device token or a Google response.
  }
  return 'retry';
}
