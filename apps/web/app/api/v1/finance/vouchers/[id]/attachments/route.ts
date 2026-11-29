import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { ALLOWED_TYPES, INLINE_TYPES, MAX_ARCHIVE_BYTES, extensionOf, removeArchiveFile, saveArchiveFile } from '@/lib/server/archive-files';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) return NextResponse.json({ message: 'السند غير موجود' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ message: 'سجّل الدخول أولاً' }, { status: 401 });
  const [{ data: allowed }, { data: assurance }] = await Promise.all([
    supabase.rpc('finance_voucher_can_attach', { p_id: id }),
    supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
  ]);
  if (allowed !== true) return NextResponse.json({ message: 'لا تملك صلاحية إرفاق مستند بهذا السند' }, { status: 403 });

  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  if (!(file instanceof File) || !file.size || file.size > MAX_ARCHIVE_BYTES) {
    return NextResponse.json({ message: 'اختر ملفًا بحجم لا يتجاوز 15 ميجابايت' }, { status: 400 });
  }
  const extension = extensionOf(file.name);
  const mime = ALLOWED_TYPES[extension] ?? '';
  if (!INLINE_TYPES.has(mime)) return NextResponse.json({ message: 'اختر مستند PDF أو صورة' }, { status: 400 });
  const key = await saveArchiveFile(Buffer.from(await file.arrayBuffer()), extension);
  const { data, error } = await createAdminClient().rpc('finance_voucher_store_file', {
    p_id: id, p_actor: user.id, p_aal: assurance?.currentLevel ?? 'aal1',
    p_key: key, p_name: file.name.slice(0, 200), p_mime: mime, p_size: file.size,
  });
  if (error) {
    if (error.code === 'P0001') await removeArchiveFile(key);
    if (error.message === 'forbidden') return NextResponse.json({ message: 'لا تملك صلاحية الإرفاق' }, { status: 403 });
    if (error.message === 'validation_failed') return NextResponse.json({ message: 'يقبل السند عشرة مستندات حتى الآن' }, { status: 400 });
    return NextResponse.json({ message: 'تعذّر حفظ المستند' }, { status: 500 });
  }
  return NextResponse.json(data, { status: 201 });
}
