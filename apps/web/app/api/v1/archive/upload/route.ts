// رفع وثيقة إلى الأرشيف (محضر أو تعميم أو خطة): للمخوَّلين فقط (الدالة can_manage_documents)، والملف على قرص الخادم.
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { ALLOWED_TYPES, MAX_ARCHIVE_BYTES, extensionOf, removeArchiveFile, saveArchiveFile } from '@/lib/server/archive-files';

const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status });

export async function POST(request: Request) {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');

  const form = await request.formData().catch(() => null);
  if (!form) return fail(400, 'validation_failed', 'طلب غير صالح');
  const category = String(form.get('category') ?? '');
  const file = form.get('file');
  if (!['minutes', 'circular', 'plan'].includes(category)) return fail(400, 'validation_failed', 'نوع الوثيقة غير صالح');
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر ملفاً');
  if (file.size > MAX_ARCHIVE_BYTES) return fail(413, 'validation_failed', 'الملف أكبر من 15 ميجابايت');
  const ext = extensionOf(file.name);
  if (!ALLOWED_TYPES[ext]) return fail(400, 'validation_failed', 'نوع الملف غير مسموح (PDF أو Word أو Excel أو صورة)');

  const { data: can } = await supabase.rpc('can_manage_documents', { p_category: category });
  if (can !== true) return fail(403, 'forbidden', 'لا تملك صلاحية رفع هذا النوع');

  const key = await saveArchiveFile(Buffer.from(await file.arrayBuffer()), ext);
  const tags = String(form.get('tags') ?? '')
    .split(/[,،]/)
    .map((t) => t.trim())
    .filter(Boolean)
    .slice(0, 10);
  const center = String(form.get('center_id') ?? '');
  const { data, error } = await supabase.rpc('create_document', {
    p_category: category,
    p_title: String(form.get('title') ?? ''),
    p_doc_date: String(form.get('doc_date') ?? '') || null,
    p_summary: String(form.get('summary') ?? ''),
    p_tags: tags,
    p_audience: String(form.get('audience') ?? 'supervisors'),
    p_center: center || null,
    p_file_key: key,
    p_file_name: file.name.slice(0, 200),
    p_file_size: file.size,
    p_file_mime: ALLOWED_TYPES[ext],
  });
  if (error) {
    await removeArchiveFile(key);
    const code = error.message === 'forbidden' ? 403 : error.message === 'validation_failed' ? 400 : error.message === 'not_found' ? 404 : 500;
    const message =
      error.message === 'validation_failed' ? 'تحقق من العنوان والبيانات' : error.message === 'not_found' ? 'المركز غير موجود أو موقوف' : 'تعذّر حفظ الوثيقة';
    return fail(code, error.message, message);
  }
  return NextResponse.json(data, { status: 201 });
}
