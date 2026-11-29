// رفع مرفق طلبية (spec/20 7هـ): لصاحب الطلب أو مشرف مركزه والطلبية مسودة أو مُعادة (can_attach_request)، والملف على قرص الخادم كالأرشيف.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { createSupabaseServer } from '@/lib/supabase/server';
import { ALLOWED_TYPES, MAX_ARCHIVE_BYTES, extensionOf, removeArchiveFile, saveArchiveFile } from '@/lib/server/archive-files';
import { UUID_RE } from '@/lib/uuid';

const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status });

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found', 'الطلبية غير موجودة');
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');

  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر ملفاً');
  if (file.size > MAX_ARCHIVE_BYTES) return fail(413, 'validation_failed', 'الملف أكبر من 15 ميجابايت');
  const ext = extensionOf(file.name);
  if (!ALLOWED_TYPES[ext]) return fail(400, 'validation_failed', 'نوع الملف غير مسموح (PDF أو Word أو Excel أو صورة)');

  const invoice = form?.get('invoice') === '1';
  const attempt = form?.get('payment_attempt');
  if (invoice && (typeof attempt !== 'string' || !/^\d{1,10}$/.test(attempt) || Number(attempt) > 2147483647)) {
    return fail(409, 'conflict', 'حدّث صفحة الطلبية قبل رفع الفاتورة.');
  }
  const { data: can } = invoice
    ? await supabase.rpc('finance_invoice_allowed', { p_request: id })
    : await supabase.rpc('can_attach_request', { p_id: id });
  if (can !== true) return fail(403, 'forbidden', invoice
    ? 'يرفع فاتورة الطلبية منفّذ الشراء بعد الصرف'
    : 'لا تُرفع المرفقات إلا لمسودة أو طلبية مُعادة، من صاحبها أو مشرف مركزه');
  if (invoice && !['pdf', 'png', 'jpg', 'jpeg', 'webp'].includes(ext)) {
    return fail(400, 'validation_failed', 'ارفع الفاتورة بصيغة PDF أو صورة');
  }

  const key = await saveArchiveFile(Buffer.from(await file.arrayBuffer()), ext);
  const name = file.name.slice(0, 200);
  const mime = ALLOWED_TYPES[ext];
  const assurance = invoice ? await supabase.auth.mfa.getAuthenticatorAssuranceLevel() : null;
  const { data, error } = invoice
    ? await createAdminClient().rpc('store_finance_invoice_for_payment', {
      p_request: id, p_attempt: Number(attempt), p_actor: user.id, p_aal: assurance?.data?.currentLevel ?? 'aal1',
      p_key: key, p_name: name, p_size: file.size, p_mime: mime,
    })
    : await supabase.rpc('add_request_attachment', {
      p_id: id, p_file_key: key, p_file_name: name, p_file_size: file.size, p_file_mime: mime,
    });
  if (error) {
    await removeArchiveFile(key);
    if (error.message === 'conflict') return fail(409, 'conflict', 'تغيّر الصرف المرتبط بهذه الفاتورة. حدّث صفحة الطلبية.');
    const status = error.message === 'forbidden' ? 403 : error.message === 'validation_failed' ? 400 : error.message === 'not_found' ? 404 : 500;
    return fail(status, error.message, error.message === 'validation_failed' ? 'تعذّر حفظ المرفق (الحد 10 مرفقات)' : 'تعذّر حفظ المرفق');
  }
  return NextResponse.json(data, { status: 201 });
}
