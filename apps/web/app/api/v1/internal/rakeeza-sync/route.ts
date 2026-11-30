// المزامنة اليومية مع الركيزة (D231، spec/93 §5). يستدعيه مؤقّت الخادم (deploy/sufaraa-rakeeza-sync.timer) برمز سري
// في ترويسة x-cron-secret (/etc/sufaraa/rakeeza-sync.env)، فلا يُستدعى من الخارج. لا يعمل والمزامنة موقوفة في الإعدادات،
// والكتابة باسم من ضبط مفتاح التكامل.
import { timingSafeEqual } from 'node:crypto';
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { runRakeezaSync } from '@/lib/server/rakeeza-sync';

export const runtime = 'nodejs';
export const maxDuration = 300;

function authorized(request: Request): boolean {
  const secret = process.env.RAKEEZA_CRON_SECRET?.trim();
  const got = request.headers.get('x-cron-secret') ?? '';
  if (!secret || secret.length < 24) return false;
  const a = Buffer.from(secret);
  const b = Buffer.from(got);
  return a.length === b.length && timingSafeEqual(a, b);
}

export async function POST(request: Request) {
  if (!authorized(request)) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  try {
    const r = await runRakeezaSync(createAdminClient(), { trigger: 'timer', by: null });
    return NextResponse.json(r, { status: r.ok ? 200 : 502 });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    return NextResponse.json({ code: 'internal', message: msg }, { status: /rakeeza_already_running/.test(msg) ? 409 : 500 });
  }
}
