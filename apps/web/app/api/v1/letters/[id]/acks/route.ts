// كشف توقيعات الاطلاع (D131): PDF على ورق الأكاديمية لمن يدير الكتاب (الإدارة ومنشئه).
import { NextResponse } from 'next/server';
import type { AcademyContacts } from '@/lib/contacts';
import { createAdminClient } from '@/lib/server/admin-client';
import { htmlToPdf } from '@/lib/server/cert-render';
import { ackSheetHtml, type AckSheetData } from '@/lib/server/letter-render';
import { loadLetterFont } from '@/lib/server/letters';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  // الإدارة فقط: متابعة الاطلاع لا تُقرأ إلا لمن يدير الكتاب
  const { error: denied } = await supabase.rpc('letter_receipts', { p_id: id });
  if (denied) return NextResponse.json({ code: 'forbidden', message_ar: 'كشف الاطلاع للإدارة ومنشئ الكتاب' }, { status: 403 });
  const { data } = await createAdminClient().rpc('admin_letter_ack_sheet', { p_id: id });
  if (!data) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const d = data as AckSheetData;
  const { data: contacts } = await supabase.rpc('get_academy_contacts');
  try {
    const pdf = await htmlToPdf(await ackSheetHtml(d, (contacts as AcademyContacts | null) ?? null, await loadLetterFont()), false);
    return new NextResponse(new Uint8Array(pdf), {
      headers: { 'content-type': 'application/pdf', 'content-disposition': `inline; filename*=UTF-8''${encodeURIComponent(`كشف-الاطلاع-${d.ref_number ?? ''}.pdf`)}`, 'cache-control': 'private, no-store' },
    });
  } catch (e) {
    console.error('ack sheet failed', e);
    return NextResponse.json({ code: 'internal', message_ar: 'تعذّر إنشاء الكشف' }, { status: 500 });
  }
}
