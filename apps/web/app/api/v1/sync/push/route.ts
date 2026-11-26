// POST /api/v1/sync/push: طابور تطبيق المعلم (F2، spec/07 §2، spec/53 §2.2).
// الهوية من التوكن (يتحقق منه Auth)، والجهاز جهاز المستخدم غير الملغى، وكل عملية موقَّعة بمفتاحه؛ ثم apply_sync_ops بتوكن المستخدم نفسه.
// لا service_role: لا يمنح هذا المسار أي صلاحية فوق ما للمعلم في الدوال الحالية.
import { NextResponse } from 'next/server';
import { AppError, mapPgError } from '@/lib/errors';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { decodePublicKey, mergeResults, screenOps, syncPushBody, type OpResult } from '@/lib/server/sync-push';
import { createUserClient } from '@/lib/server/user-client';

export async function POST(request: Request) {
  try {
    const token = readBearerToken(request);
    const body = await readJsonBody(request, syncPushBody);
    const db = createUserClient(token, request); // تطبيق المعلم: دور الجلسة teacher (D185 (7))
    const { data: auth, error: authError } = await db.auth.getUser(token);
    if (authError || !auth.user) throw new AppError('unauthenticated');
    const userId = auth.user.id;

    const dev = await db.from('devices').select('id, user_id, public_key, revoked_at').eq('id', body.device_id).maybeSingle();
    if (dev.error) throw mapPgError(dev.error);
    if (!dev.data || dev.data.user_id !== userId) throw new AppError('not_found');
    if (dev.data.revoked_at) throw new AppError('device_revoked');
    const key = decodePublicKey(String(dev.data.public_key ?? ''));
    if (!key) throw new AppError('internal', { stage: 'device_key' });

    const { forward, local } = screenOps(body.ops, userId, key);
    let remote: OpResult[] = [];
    let serverTime = new Date().toISOString();
    if (forward.length) {
      const res = await db.rpc('apply_sync_ops', { p_device: body.device_id, p_ops: forward });
      if (res.error) throw mapPgError(res.error);
      const out = res.data as { server_time: string; results: OpResult[] };
      remote = out.results;
      serverTime = out.server_time;
    }
    return NextResponse.json({ server_time: serverTime, results: mergeResults(body.ops, local, remote) });
  } catch (e) {
    return errorResponse(e);
  }
}
