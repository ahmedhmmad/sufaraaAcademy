// رفع صورة فعالية (D141، اختيارية): لمعلم الحلقة أو مشرف المركز والفعالية معتمدة أو منفَّذة، 5 صور على الأكثر،
// والملف على قرص الخادم كمرفقات الطلبيات. تُعرض لمن يرى الفعالية فقط.
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { ALLOWED_TYPES, extensionOf, removeArchiveFile, saveArchiveFile } from '@/lib/server/archive-files';
import { UUID_RE } from '@/lib/uuid';

const IMAGES = new Set(['png', 'jpg', 'jpeg', 'webp']);
const MAX_PHOTO_BYTES = 8 * 1024 * 1024;
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status });

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found', 'الفعالية غير موجودة');
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');

  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر صورة');
  if (file.size > MAX_PHOTO_BYTES) return fail(413, 'validation_failed', 'الصورة أكبر من 8 ميجابايت');
  const ext = extensionOf(file.name);
  if (!IMAGES.has(ext)) return fail(400, 'validation_failed', 'الصور فقط (JPG أو PNG أو WEBP)');

  const { data: can } = await supabase.rpc('can_attach_activity_photo', { p_id: id });
  if (can !== true) return fail(403, 'forbidden', 'تُضاف الصور بعد اعتماد الفعالية، من معلم الحلقة أو مشرف المركز');

  const key = await saveArchiveFile(Buffer.from(await file.arrayBuffer()), ext);
  const { data, error } = await supabase.rpc('add_activity_photo', {
    p_id: id,
    p_file_key: key,
    p_file_name: file.name.slice(0, 200),
    p_file_size: file.size,
    p_file_mime: ALLOWED_TYPES[ext],
  });
  if (error) {
    await removeArchiveFile(key);
    const status = error.message === 'forbidden' ? 403 : error.message === 'validation_failed' ? 400 : error.message === 'not_found' ? 404 : 500;
    return fail(status, error.message, error.message === 'validation_failed' ? 'تعذّر حفظ الصورة (الحد 5 صور)' : 'تعذّر حفظ الصورة');
  }
  return NextResponse.json(data, { status: 201 });
}
