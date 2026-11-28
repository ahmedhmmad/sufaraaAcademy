// استيراد محتوى ملف Word أو Excel أو CSV أو PDF إلى نص الكتاب أو التعميم أو المحضر (spec/85).
// يحوّل الخادم الملف في الذاكرة إلى كتل النص (D143) ولا يحفظه (ق-5)، ويعيد الصور للمتصفح فيرفعها لمسودة الكتاب بمسار الصور القائم.
// لمن يكتب الكتب، ومع رقم مسودة: لمن يحرّرها فقط (الصور لا تُستورد بلا مسودة محفوظة).
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { ImportError, importFile } from '@/lib/letter-import';
import { IMPORT_LIMITS } from '@/lib/letter-import/types';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status });

export async function POST(request: Request) {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');

  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  const letter = String(form?.get('letter') ?? '');
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر ملفاً');
  if (file.size > IMPORT_LIMITS.bytes) return fail(413, 'validation_failed', 'الملف أكبر من 10 ميجابايت');

  let withImages = false;
  if (letter) {
    if (!UUID_RE.test(letter)) return fail(404, 'not_found', 'الكتاب غير موجود');
    const { data: can } = await supabase.rpc('can_attach_letter_image', { p_letter: letter });
    if (can !== true) return fail(403, 'forbidden', 'الاستيراد في المسودة فقط، ممن يحرّرها');
    withImages = true;
  } else {
    // can_write للمحاضر جزء من can_write للكتب (can_write_letters)
    const { data } = await supabase.rpc('letters_counts', { p_group: 'letters' });
    if (!(data as { can_write?: boolean } | null)?.can_write) return fail(403, 'forbidden', 'لا صلاحية لكتابة الكتب');
  }

  try {
    const result = await importFile(Buffer.from(await file.arrayBuffer()), file.name);
    if (!withImages && result.images.length) {
      result.warnings.unshift(`في الملف ${result.images.length} صورة لم تُستورد: احفظ المسودة أولاً ثم استورد الملف لإدراج صوره`);
      result.images = [];
      result.blocks = result.blocks.filter((b) => b.t !== 'img');
    }
    return NextResponse.json(result);
  } catch (e) {
    if (e instanceof ImportError) return fail(422, 'validation_failed', e.message);
    console.error('letter import failed', e);
    return fail(422, 'validation_failed', 'تعذّرت قراءة الملف');
  }
}
