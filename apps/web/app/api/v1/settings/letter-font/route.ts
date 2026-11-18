// خط الكتب الرسمية (D124): رفعه أو إزالته من الإعدادات (settings.manage). الملف في مجلد التوقيعات على الخادم.
import { NextResponse } from 'next/server';
import { removeCertFile, saveCertFile } from '@/lib/server/cert-files';
import { fontHasArabic } from '@/lib/server/font-check';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
const EXT = /\.(ttf|otf|woff2?)$/i;
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status });

async function session() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user ? supabase : null;
}

export async function POST(request: Request) {
  const supabase = await session();
  if (!supabase) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  const weight = Number(form?.get('weight') ?? 400) === 700 ? 700 : 400;
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر ملف الخط');
  if (file.size > 15 * 1024 * 1024) return fail(413, 'validation_failed', 'ملف الخط أكبر من 15 ميجابايت');
  const m = EXT.exec(file.name);
  if (!m) return fail(400, 'validation_failed', 'ملف الخط TTF أو OTF أو WOFF/WOFF2');
  const ext = m[1]!.toLowerCase();
  const bytes = Buffer.from(await file.arrayBuffer());
  // الكتب عربية: خط بلا حروف عربية يُطبع بالبديل (مثل «Times New Roman Cyr»)، فيُرفض بسبب واضح
  if (fontHasArabic(bytes) === false) {
    return fail(400, 'validation_failed', 'هذا الخط لا يحتوي الحروف العربية، فلن يظهر به نص الكتاب. لـ Times New Roman ارفع الملف times.ttf (والعريض timesbd.ttf) من مجلد خطوط Windows (C:/Windows/Fonts)');
  }
  const key = await saveCertFile('sig', new Uint8Array(bytes), ext);
  const { data: old, error } = await supabase.rpc('set_letter_font', { p_weight: weight, p_key: key, p_name: file.name.slice(0, 120), p_ext: ext });
  if (error) {
    await removeCertFile('sig', key);
    return fail(error.message === 'forbidden' ? 403 : 400, error.message, 'تعذّر حفظ الخط');
  }
  await removeCertFile('sig', (old as string | null) ?? null);
  return NextResponse.json({ saved: true });
}

export async function DELETE(request: Request) {
  const supabase = await session();
  if (!supabase) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const weight = new URL(request.url).searchParams.get('weight') === '700' ? 700 : 400;
  const { data: old, error } = await supabase.rpc('set_letter_font', { p_weight: weight, p_key: null, p_name: null, p_ext: null });
  if (error) return fail(error.message === 'forbidden' ? 403 : 400, error.message, 'تعذّرت الإزالة');
  await removeCertFile('sig', (old as string | null) ?? null);
  return NextResponse.json({ removed: true });
}
