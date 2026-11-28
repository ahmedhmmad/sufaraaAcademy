// D197 (spec/84): تبليغ محاولة الدخول الفاشلة إلى «سجل التعديلات». الدخول يتم في المتصفح مباشرة مع خادم المصادقة،
// فيبلّغ نموذج الدخول هنا عند الفشل، ويكتب الخادم بمفتاح الخدمة (log_login_failed للخادم وحده).
// القيد موسوم «مُبلَّغ من المتصفح»؛ والدخول الناجح والخروج يُسجَّلان من خادم المصادقة نفسه لا من هنا.
// حد معدل في الذاكرة: 10 لكل عنوان و300 للكل في الدقيقة، فلا يُغرق السجل.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';

export const runtime = 'nodejs';
const WINDOW = 60_000;
const PER_IP = 10;
const GLOBAL = 300;
const hits = new Map<string, number[]>();

function allow(key: string, max: number, now: number): boolean {
  const list = (hits.get(key) ?? []).filter((t) => now - t < WINDOW);
  if (list.length >= max) {
    hits.set(key, list);
    return false;
  }
  list.push(now);
  hits.set(key, list);
  return true;
}

export async function POST(request: Request) {
  if (request.headers.get('sec-fetch-site') === 'cross-site') return new NextResponse(null, { status: 403 });
  const ip = request.headers.get('x-forwarded-for')?.split(',')[0]?.trim() || request.headers.get('x-real-ip') || '';
  const now = Date.now();
  if (hits.size > 5000) hits.clear();
  if (!allow('*', GLOBAL, now) || !allow(ip || '?', PER_IP, now)) return new NextResponse(null, { status: 204 });
  const body = ((await request.json().catch(() => ({}))) ?? {}) as { identifier?: unknown; reason?: unknown };
  const identifier = typeof body.identifier === 'string' ? body.identifier.slice(0, 120) : '';
  const reason = typeof body.reason === 'string' ? body.reason.slice(0, 40) : 'invalid';
  try {
    await createAdminClient().rpc('log_login_failed', {
      p_identifier: identifier,
      p_ip: ip,
      p_agent: (request.headers.get('user-agent') ?? '').slice(0, 200),
      p_reason: reason,
    });
  } catch {
    // التبليغ لا يُفشل شيئاً
  }
  return new NextResponse(null, { status: 204 });
}
