// إعادة إصدار شهادة صادرة بقالب آخر (spec/108): الطلب بصلاحية المستخدم (certificates.approve عبر القاعدة)، ثم الرسم والختم على الخادم.
import { NextResponse } from 'next/server';
import { reissueCertificate } from '@/lib/server/certificates';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const body = (await request.json().catch(() => ({}))) as { template?: string; reason?: string };
  if (!body.template || !UUID_RE.test(body.template)) return NextResponse.json({ code: 'validation_failed', message_ar: 'اختر القالب' }, { status: 400 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated', message_ar: 'سجّل الدخول أولاً' }, { status: 401 });
  const req = await supabase.rpc('request_certificate_reissue', { p_cert: id, p_template: body.template, p_reason: body.reason ?? '' });
  if (req.error) {
    const msg = /forbidden/.test(req.error.message) ? 'لا تملك إعادة إصدار هذه الشهادة'
      : /reason|validation/.test(req.error.message) ? 'اكتب سبب إعادة الإصدار'
      : /kind_mismatch/.test(req.error.message) ? 'القالب من نوع آخر'
      : 'تعذّر طلب إعادة الإصدار';
    return NextResponse.json({ code: 'invalid_state', message_ar: msg }, { status: 409 });
  }
  try {
    const r = await reissueCertificate(id);
    if (!r.ok) return NextResponse.json({ code: 'invalid_state', message_ar: 'تعذّرت إعادة الإصدار؛ أعد المحاولة' }, { status: 409 });
  } catch (e) {
    console.error('certificate reissue failed', e);
    return NextResponse.json({ code: 'internal', message_ar: 'تعذّر رسم الشهادة على الخادم؛ بقيت النسخة السابقة كما هي' }, { status: 500 });
  }
  return NextResponse.json({ reissued: true });
}
