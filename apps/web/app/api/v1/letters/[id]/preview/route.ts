// معاينة الكتاب قبل إصداره (طلب المالك 2026-11-18): PDF على ورق الأكاديمية بالخط والتخطيط نفسيهما، بعلامة «مسودة» وبلا رقم
// ولا باركود ولا ختم، ولا يُحفظ. لمن يرى المسودة (الإدارة ومنشئها وموقّعوها).
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { loadLetterFont, renderLetterPdf } from '@/lib/server/letters';
import type { LetterRenderData } from '@/lib/server/letter-render';
import { createSupabaseServer } from '@/lib/supabase/server';
import type { AcademyContacts } from '@/lib/contacts';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const t0 = Date.now();
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  // الوصول بدالة الكتاب الواحد (لا قائمة الكتب كلها)
  const { data: mine } = await supabase.rpc('get_letter', { p_id: id });
  if (!mine) return NextResponse.json({ code: 'not_found', message_ar: 'الكتاب غير موجود' }, { status: 404 });
  const { data } = await createAdminClient().rpc('admin_letter_render_data', { p_id: id });
  if (!data) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const today = new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Gaza' });
  const d = { ...(data as LetterRenderData), ref_number: 'مسودة', issued_on: today, verify_code: '', preview: true };
  const { data: contacts } = await supabase.rpc('get_academy_contacts');
  try {
    const t1 = Date.now();
    const pdf = await renderLetterPdf(d, '', (contacts as AcademyContacts | null) ?? null, await loadLetterFont());
    const t2 = Date.now();
    console.info(`letter preview: data ${t1 - t0}ms, render ${t2 - t1}ms`);
    return new NextResponse(new Uint8Array(pdf), {
      headers: { 'server-timing': `data;dur=${t1 - t0}, render;dur=${t2 - t1}`, 'content-type': 'application/pdf', 'content-disposition': `inline; filename*=UTF-8''${encodeURIComponent('معاينة-الكتاب.pdf')}`, 'cache-control': 'private, no-store' },
    });
  } catch (e) {
    console.error('letter preview failed', e);
    return NextResponse.json({ code: 'internal', message_ar: 'تعذّرت المعاينة' }, { status: 500 });
  }
}
