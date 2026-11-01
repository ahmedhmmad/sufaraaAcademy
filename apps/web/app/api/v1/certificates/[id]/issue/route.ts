// طلب رسم الشهادة وإصدارها بعد اكتمال توقيعاتها (D91): لمن يقرأ الشهادة، والإصدار مرة واحدة (القاعدة تضمن ذلك).
import { NextResponse } from 'next/server';
import { issueCertificate } from '@/lib/server/certificates';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function POST(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated', message_ar: 'سجّل الدخول أولاً' }, { status: 401 });
  const { data } = await supabase.rpc('certificate_detail', { p_cert: id });
  if (!data) return NextResponse.json({ code: 'not_found', message_ar: 'الشهادة غير موجودة' }, { status: 404 });
  if ((data as { status: string }).status !== 'rendering') return NextResponse.json({ code: 'invalid_state', message_ar: 'الشهادة ليست جاهزة للإصدار' }, { status: 409 });
  try {
    const r = await issueCertificate(id);
    if (!r.ok) return NextResponse.json({ code: 'invalid_state', message_ar: 'تعذّر إصدار الشهادة (ربما صدرت للتو)' }, { status: 409 });
  } catch (e) {
    console.error('certificate render failed', e);
    return NextResponse.json({ code: 'internal', message_ar: 'تعذّر رسم الشهادة على الخادم؛ تواصل مع الدعم' }, { status: 500 });
  }
  return NextResponse.json({ issued: true });
}
