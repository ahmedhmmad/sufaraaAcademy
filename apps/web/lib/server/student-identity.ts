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

/**
 * D238: طالب قائم مكتمل البيانات (اسم دخوله مولَّد أو قديم) أدخل المعلم هويته: يصير اسم دخوله رقم الهوية.
 * كلمة المرور والإيقاف كما هما؛ ويتوقف الاسم القديم عن الدخول. يعيد null إن كان الاسم هو الرقم نفسه أو الطالب «بيانات ناقصة»
 * (فمساره completePendingIdentity). التعارض مع اسم آخر يُرفض قبل لمس Auth، وفشل القاعدة يعيد بريد Auth كما كان.
 */
export async function switchLoginToNationalId(
  admin: AdminClient,
  academyDomain: string,
  actorId: string,
  person: string,
  nationalId: string,
): Promise<{ username: string; old_username: string | null } | null> {
  const st = await admin.from('students').select('id, pending_identity').eq('profile_id', person).maybeSingle();
  if (st.error) throw new AppError('internal', { stage: 'student_check' });
  const row = st.data as { pending_identity?: boolean } | null;
  if (!row) throw new AppError('validation_failed', { fields: ['id'], reason: 'not_a_student' });
  if (row.pending_identity) return null;

  const username = nationalIdToUsername(nationalId);
  if (!username) throw new AppError('validation_failed', { fields: ['national_id'], reason: 'invalid_national_id' });
  const prof = await admin.from('profiles').select('username').eq('id', person).maybeSingle();
  if (prof.error) throw new AppError('internal', { stage: 'username_read' });
  const oldUsername = (prof.data as { username?: string | null } | null)?.username ?? null;
  if (oldUsername === username) return null;
  const taken = await admin.from('profiles').select('id').eq('username', username).neq('id', person).limit(1);
  if (taken.error) throw new AppError('internal', { stage: 'username_check' });
  if ((taken.data ?? []).length > 0) throw new AppError('conflict', { reason: 'username_taken' });

  const current = await admin.auth.admin.getUserById(person);
  if (current.error || !current.data.user) throw new AppError('not_found');
  const oldEmail = current.data.user.email ?? '';
  const followsUsername = oldEmail.endsWith(`@users.${academyDomain}`);
  if (followsUsername) {
    const upd = await admin.auth.admin.updateUserById(person, { email: usernameToLoginEmail(username, academyDomain), email_confirm: true });
    if (upd.error) throw new AppError('internal', { stage: 'auth_email' });
  }
  const done = await admin.rpc('admin_switch_student_login', { p_actor: actorId, p_person: person, p_username: username });
  if (done.error) {
    if (followsUsername) {
      await admin.auth.admin.updateUserById(person, { email: oldEmail, email_confirm: true }).catch(() => {
        /* تبقى المحاولة التالية تعيد الضبط */
      });
    }
    throw mapPgError(done.error);
  }
  return { username, old_username: oldUsername };
}
