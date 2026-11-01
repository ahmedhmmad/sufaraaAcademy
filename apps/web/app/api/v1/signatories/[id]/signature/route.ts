// رفع صورة توقيع موقّع (signatories.manage): تُحفظ في مجلد التوقيعات على الخادم، ولا يقرؤها أي مسار (AC-8.6).
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { removeCertFile, saveCertFile } from '@/lib/server/cert-files';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

const TYPES: Record<string, string> = { 'image/png': 'png', 'image/webp': 'webp', 'image/jpeg': 'jpg' };
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status });

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found', 'الموقّع غير موجود');
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const { data: can } = await supabase.rpc('can_manage_signatories');
  if (can !== true) return fail(403, 'forbidden', 'إدارة الموقّعين للإدارة فقط');
  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر صورة التوقيع');
  if (file.size > 2 * 1024 * 1024) return fail(413, 'validation_failed', 'الصورة أكبر من 2 ميجابايت');
  const ext = TYPES[file.type];
  if (!ext) return fail(400, 'validation_failed', 'الصورة PNG أو WebP أو JPEG (يُفضَّل PNG بخلفية شفافة)');
  const key = await saveCertFile('sig', new Uint8Array(await file.arrayBuffer()), ext);
  const { data: old, error } = await createAdminClient().rpc('admin_set_signature_key', { p_signatory: id, p_key: key });
  if (error) {
    await removeCertFile('sig', key);
    return fail(error.message === 'not_found' ? 404 : 500, error.message, 'تعذّر حفظ التوقيع');
  }
  await removeCertFile('sig', (old as string | null) ?? null);
  return NextResponse.json({ saved: true });
}
