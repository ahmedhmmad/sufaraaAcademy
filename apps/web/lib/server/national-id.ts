// رقم الهوية المشفر (D29/D82): الصلاحية بصفة المستخدم في القاعدة، ثم التشفير أو الفك هنا (المفتاح لا يدخل Postgres).
// يستعمله مسار /api/v1/people/[id]/national-id وصفحتا الطالب والطاقم (عرض الرقم كاملاً لمن يحق له).
import type { SupabaseClient } from '@supabase/supabase-js';
import { AppError, mapPgError } from '@/lib/errors';
import { inViewAs } from '@/lib/supabase/server';
import { createAdminClient, type AdminClient } from './admin-client';
import { decryptPii, encryptPii, hashNationalId, lastFour, normalizeNationalId } from './pii';

/** المعرّف المرسَل قد يكون معرّف الطالب (نماذج الطالب) أو معرّف الحساب: يُعاد معرّف الحساب. */
export async function resolvePerson(admin: AdminClient, id: string): Promise<string> {
  const { data } = await admin.from('students').select('profile_id').eq('id', id).maybeSingle();
  return (data as { profile_id: string } | null)?.profile_id ?? id;
}

async function authorize(user: SupabaseClient, person: string, mode: 'read' | 'write') {
  const { error } = await user.rpc('authorize_national_id', { p_person: person, p_mode: mode });
  if (error) throw mapPgError(error);
}

/** يحفظ الرقم مشفراً (أو يمسحه بـ null). user: عميل بتوكن المستخدم نفسه. */
export async function writeNationalId(user: SupabaseClient, actorId: string, id: string, value: string | null) {
  const admin = createAdminClient();
  const person = await resolvePerson(admin, id);
  await authorize(user, person, 'write');
  let normalized: string | null;
  try {
    normalized = value == null ? null : normalizeNationalId(value);
  } catch {
    throw new AppError('validation_failed', { fields: ['national_id'], reason: 'invalid_national_id' });
  }
  const token = normalized ? encryptPii(normalized) : null;
  const { error } = await admin.rpc('admin_store_national_id', {
    p_actor: actorId,
    p_person: person,
    p_token: token,
    p_last4: normalized ? lastFour(normalized) : null,
    p_hash: normalized ? hashNationalId(normalized) : null,
  });
  if (error) throw mapPgError(error);
  return { person, last4: normalized ? lastFour(normalized) : null };
}

/** يعيد الرقم كاملاً لمن يحق له (المدير والمشرف العام والسكرتير للطاقم، و students.read_pii للطالب)، أو null إن لم يُسجَّل. */
export async function readNationalId(user: SupabaseClient, actorId: string, id: string): Promise<string | null> {
  // «عرض ك» (spec/118): القراءة تُسجَّل باسم القارئ بمفتاح الخدمة، فلا تُنسب إلى الموظف المعروض
  if (await inViewAs()) throw new AppError('forbidden', { reason: 'view_as_read_only' });
  const admin = createAdminClient();
  const person = await resolvePerson(admin, id);
  await authorize(user, person, 'read');
  const { data, error } = await admin.rpc('admin_fetch_national_id', { p_actor: actorId, p_person: person });
  if (error) throw mapPgError(error);
  return typeof data === 'string' ? decryptPii(data) : null;
}
