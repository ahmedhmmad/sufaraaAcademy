// إكمال هوية الطالب المؤقت (D228 ن-3، spec/92): طالب سُجِّل من تقرير المعلم باسم مستخدم مؤقت tmp.NNNN وحساب موقوف.
// عند حفظ رقم هويته الحقيقي (بعد التحقق من صلاحية الكتابة وتخزينه مشفراً): يصير اسم المستخدم = الرقم (D170)،
// وتُضبط كلمة البداية (الافتراضية الموحَّدة)، ويُرفع الإيقاف، ثم تُختم القاعدة. فشل القاعدة يعيد حساب Auth كما كان.
import { AppError, mapPgError } from '@/lib/errors';
import { nationalIdToUsername, usernameToLoginEmail } from '@/lib/identity';
import type { AdminClient } from './admin-client';
import { PENDING_BAN } from './operations';
import { startingPassword } from './passwords';

export interface CompletedIdentity {
  username: string;
  /** كلمة البداية تُعرض مرة واحدة لمن أكمل الهوية ليسلّمها للطالب */
  temporary_password: string;
}

/** يكمل الهوية إن كان الطالب «بيانات ناقصة»، وإلا يعيد null (رقم هوية عادي لطالب مكتمل). */
export async function completePendingIdentity(
  admin: AdminClient,
  academyDomain: string,
  actorId: string,
  person: string,
  nationalId: string,
): Promise<CompletedIdentity | null> {
  const st = await admin.from('students').select('id, pending_identity').eq('profile_id', person).maybeSingle();
  if (st.error) throw new AppError('internal', { stage: 'pending_check' });
  if (!(st.data as { pending_identity?: boolean } | null)?.pending_identity) return null;

  const username = nationalIdToUsername(nationalId);
  if (!username) throw new AppError('validation_failed', { fields: ['national_id'], reason: 'invalid_national_id' });
  const taken = await admin.from('profiles').select('id').eq('username', username).neq('id', person).limit(1);
  if (taken.error) throw new AppError('internal', { stage: 'username_check' });
  if ((taken.data ?? []).length > 0) throw new AppError('conflict', { reason: 'username_taken' });

  const current = await admin.auth.admin.getUserById(person);
  if (current.error || !current.data.user) throw new AppError('not_found');
  const oldEmail = current.data.user.email ?? '';
  const password = startingPassword(false);

  // 1) Auth: بريد الدخول من اسم المستخدم الجديد، وكلمة البداية، ورفع الإيقاف
  const upd = await admin.auth.admin.updateUserById(person, {
    email: usernameToLoginEmail(username, academyDomain),
    email_confirm: true,
    password,
    ban_duration: 'none',
  });
  if (upd.error) throw new AppError('internal', { stage: 'auth_identity' });

  // 2) القاعدة: اسم المستخدم، وmust_change_password، وزوال العلامة؛ وإن فشلت يعود الحساب موقوفاً ببريده القديم
  const done = await admin.rpc('admin_complete_student_identity', { p_actor: actorId, p_person: person, p_username: username });
  if (done.error) {
    await admin.auth.admin
      .updateUserById(person, { email: oldEmail, email_confirm: true, ban_duration: PENDING_BAN })
      .catch(() => {
        /* تبقى المحاولة التالية لحفظ الهوية تعيد الضبط */
      });
    throw mapPgError(done.error);
  }
  return { username, temporary_password: password };
}
