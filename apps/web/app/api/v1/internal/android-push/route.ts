import { randomUUID, timingSafeEqual } from 'node:crypto';
import { createAdminClient } from '@/lib/server/admin-client';
import { androidSender, deliverAndroid, type Delivery } from '@/lib/server/android-messaging';

export const runtime = 'nodejs';
export const maxDuration = 90;

export async function POST(request: Request) {
  const expected = Buffer.from(process.env.ANDROID_PUSH_CRON_SECRET ?? '');
  const supplied = Buffer.from(request.headers.get('x-cron-secret') ?? '');
  if (expected.length < 24 || expected.length !== supplied.length || !timingSafeEqual(expected, supplied)) {
    return Response.json({ code: 'forbidden' }, { status: 403 });
  }
  const path = process.env.FIREBASE_CREDENTIALS_FILE;
  if (!path) return Response.json({ code: 'not_configured' }, { status: 503 });
  const admin = createAdminClient();
  const lease = randomUUID();
  try {
    const sender = await androidSender(path);
    const { data } = await admin.rpc('admin_android_claim_v2', { p_lease: lease }).throwOnError();
    const items = data as Delivery[];
    let sent = 0;
    let retry = 0;
    for (let i = 0; i < items.length; i += 8) {
      await Promise.all(items.slice(i, i + 8).map(async item => {
        const result = await deliverAndroid(sender, item);
        await admin.rpc('admin_android_finish', {
          p_lease: lease, p_notification: item.notification_id, p_device: item.device_id,
          p_result: result, p_token: result === 'unregistered' ? item.token : null,
        }).throwOnError();
        if (result === 'sent') sent++;
        if (result === 'retry') retry++;
      }));
    }
    return Response.json({ sent, retry, removed: items.length - sent - retry }, { status: retry ? 503 : 200 });
  } catch {
    return Response.json({ code: 'push_unavailable' }, { status: 503 });
  }
}
