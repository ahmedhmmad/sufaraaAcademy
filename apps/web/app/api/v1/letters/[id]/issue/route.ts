// إصدار الكتاب الرسمي (D124): الرقم والتاريخ من القاعدة بصلاحية المستخدم، ثم الرسم والختم على الخادم.
import { NextResponse } from 'next/server';
import { issueLetter } from '@/lib/server/letters';
import { createSupabaseServer } from '@/lib/supabase/server';
import type { AcademyContacts } from '@/lib/contacts';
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
  const begin = await supabase.rpc('letter_begin_issue', { p_id: id });
  if (begin.error) return NextResponse.json({ code: begin.error.message, details: begin.error.details, message_ar: 'تعذّر إصدار الكتاب' }, { status: 409 });
  const { data: contacts } = await supabase.rpc('get_academy_contacts');
  try {
    const r = await issueLetter(id, (contacts as AcademyContacts | null) ?? null);
    if (!r.ok) return NextResponse.json({ code: 'invalid_state', message_ar: 'تعذّر إصدار الكتاب' }, { status: 409 });
    return NextResponse.json({ issued: true, ref_number: r.ref });
  } catch (e) {
    console.error('letter render failed', e);
    return NextResponse.json({ code: 'internal', message_ar: 'تعذّر رسم الكتاب على الخادم؛ أُعيد مسودة' }, { status: 500 });
  }
}
