// الأثر الخارجي لكل عملية في Admin API (بعد التفويض والحجز).
// كل دالة تُكمل النية بنفسها (finish أو apply) وتعوّض عند الفشل الجزئي.
import { AppError, mapPgError } from '@/lib/errors';
import { phoneToLoginEmail, usernameToLoginEmail } from '@/lib/identity';
import { startingPassword } from './passwords';
import type { Json, OperationContext, OperationOutcome } from './admin-operation';
import type { AdminClient } from './admin-client';

export interface Services {
  admin: AdminClient;
  academyDomain: string;
}

const PERMANENT_BAN = '876000h'; // ~100 سنة

interface AuthIdentity {
  email?: string;
  phone?: string;
}

/** كيف يُخزَّن الحساب في Supabase Auth حسب نوعه (spec/11 §2). */
/** حساب الطالب المؤقت موقوف حتى إكمال هويته (D228): مدة طويلة بدل «دائم» الذي لا تعرفه Auth */
export const PENDING_BAN = '876000h';

export function buildAuthIdentity(payload: Json, academyDomain: string): AuthIdentity {
  const kind = payload.kind;
  const username = typeof payload.username === 'string' ? payload.username : undefined;
  const email = typeof payload.email === 'string' ? payload.email : undefined;
  const phone = typeof payload.phone === 'string' ? payload.phone : undefined;
  // ولي الأمر: بريد اصطناعي مشتق من جوّاله (لا مزوّد SMS، انظر lib/identity.ts)
  if (kind === 'guardian') return { email: phoneToLoginEmail(phone ?? '', academyDomain) };
  if (kind === 'student') return { email: usernameToLoginEmail(username ?? '', academyDomain) };
  // staff: بريد حقيقي إن وُجد، وإلا بريد اصطناعي من اسم المستخدم
  return { email: email ?? usernameToLoginEmail(username ?? '', academyDomain) };
}

function isAlreadyRegistered(error: { code?: string; message?: string } | null): boolean {
  if (!error) return false;
  return (
    error.code === 'email_exists' ||
    error.code === 'phone_exists' ||
    error.code === 'user_already_exists' ||
    /already (been )?registered|already exists/i.test(error.message ?? '')
  );
}

/** يجد مستخدم Auth أنشأته محاولة سابقة بنفس مفتاح التكرار (انقطاع بين الإنشاء والإكمال). */
async function findOrphanByKey(admin: AdminClient, idempotencyKey: string): Promise<string | null> {
  for (let page = 1; page <= 10; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 200 });
    if (error) return null;
    const hit = data.users.find((u) => u.app_metadata?.idempotency_key === idempotencyKey);
    if (hit) return hit.id;
    if (data.users.length < 200) break;
  }
  return null;
}

export async function executeCreateUser(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const identity = buildAuthIdentity(ctx.payload, s.academyDomain);
  if (!identity.email && !identity.phone) throw new AppError('validation_failed', { reason: 'identifier' });

  // الكلمة الافتراضية الموحَّدة إن ضُبطت (D170)، إلا لحساب يُنشأ بدور عام فيبقى بكلمة عشوائية
  const globalRoles = Array.isArray(ctx.payload.global_roles) ? ctx.payload.global_roles : [];
  // D228: الطالب المؤقت (بلا هوية) حسابه موقوف وبكلمة عشوائية لا تُعرض؛ تُضبط الافتراضية عند إكمال هويته
  const pending = ctx.payload.pending_identity === true;
  const password = startingPassword(pending || globalRoles.length > 0);
  const appMetadata = { idempotency_key: ctx.idempotencyKey, intent_id: ctx.intentId };

  let userId: string;
  const created = await s.admin.auth.admin.createUser({
    ...identity,
    password,
    email_confirm: true,
    app_metadata: appMetadata,
    ...(pending ? { ban_duration: PENDING_BAN } : {}),
  });

  if (created.error) {
    if (!isAlreadyRegistered(created.error)) throw new AppError('internal', { stage: 'auth_create' });
    // محاولة سابقة لنفس الطلب أنشأت الحساب ثم انقطعت؟ نعيد استخدامه ونضبط كلمة مرور جديدة.
    const orphan = await findOrphanByKey(s.admin, ctx.idempotencyKey);
    if (!orphan) throw new AppError('conflict', { field: identity.email ? 'username_or_email' : 'phone' });
    const reset = await s.admin.auth.admin.updateUserById(orphan, { password, ...(pending ? { ban_duration: PENDING_BAN } : {}) });
    if (reset.error) throw new AppError('internal', { stage: 'auth_reuse' });
    userId = orphan;
  } else {
    userId = created.data.user.id;
  }

  const applied = await s.admin.rpc('admin_apply_user_create', { p_intent: ctx.intentId, p_user_id: userId });
  if (applied.error) {
    // تعويض: لا نترك مستخدم Auth بلا profile
    await s.admin.auth.admin.deleteUser(userId).catch(() => {
      /* المصالحة تلتقط اليتيم عبر app_metadata.idempotency_key */
    });
    const mapped = mapPgError(applied.error);
    // انتهاك فريد (اسم مستخدم أو جوال مكرر) يظهر كتعارض لا كخطأ داخلي
    if (applied.error.code === '23505') throw new AppError('conflict', { field: 'unique' });
    throw mapped;
  }

  const studentId = (applied.data as { student_id?: string | null } | null)?.student_id ?? null;
  if (pending) return { response: { user_id: userId, student_id: studentId, pending_identity: true } };
  return {
    response: {
      user_id: userId,
      ...(studentId ? { student_id: studentId } : {}),
      temporary_password: password, // تُعرض مرة واحدة
      must_change_password: true,
    },
  };
}

/** للحساب دور عام (مدير، مشرف عام، سكرتير...): يُستثنى من الكلمة الافتراضية الموحَّدة (D170). */
async function hasGlobalRole(admin: AdminClient, userId: string): Promise<boolean> {
  const { data, error } = await admin.from('user_global_roles').select('role').eq('user_id', userId).limit(1);
  if (error) throw new AppError('internal', { stage: 'global_roles' });
  return (data ?? []).length > 0;
}

async function revokeSessions(admin: AdminClient, userId: string): Promise<void> {
  const { error } = await admin.rpc('admin_revoke_sessions', { p_user: userId });
  if (error) throw new AppError('internal', { stage: 'revoke_sessions' });
}

function targetUserId(ctx: OperationContext): string {
  const id = ctx.payload.user_id;
  if (typeof id !== 'string') throw new AppError('validation_failed', { fields: ['user_id'] });
  return id;
}

export async function executeDisableUser(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  const ban = await s.admin.auth.admin.updateUserById(userId, { ban_duration: PERMANENT_BAN });
  if (ban.error) throw new AppError('internal', { stage: 'auth_ban' });
  await ctx.finish({ user_id: userId }); // profiles.active = false (RLS يرفضه فوراً)
  await revokeSessions(s.admin, userId);
  return { response: { user_id: userId, disabled: true } };
}

export async function executeEnableUser(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  const unban = await s.admin.auth.admin.updateUserById(userId, { ban_duration: 'none' });
  if (unban.error) throw new AppError('internal', { stage: 'auth_unban' });
  await ctx.finish({ user_id: userId }); // profiles.active = true
  return { response: { user_id: userId, disabled: false } };
}

export async function executeDeleteUser(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  // حذف ناعم: يُزال حساب الدخول من Auth، ويُؤرشف الملف في قاعدة البيانات فتبقى سجلاته التاريخية
  await revokeSessions(s.admin, userId);
  const del = await s.admin.auth.admin.deleteUser(userId);
  if (del.error && !/not.?found/i.test(del.error.message ?? '')) throw new AppError('internal', { stage: 'auth_delete' });
  await ctx.finish({ user_id: userId });
  return { response: { user_id: userId, deleted: true } };
}

/**
 * مسح الطالب نهائياً بطلبه (spec/94): يُحذف حساب الدخول أولاً، ثم يمسح finish_admin_intent كل سجلاته في معاملة واحدة
 * (erase_student). إن فشل المسح بعد حذف الحساب فإعادة المحاولة آمنة: حذف حساب غير موجود يُتجاوز.
 */
export async function executeEraseStudent(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  await revokeSessions(s.admin, userId);
  const del = await s.admin.auth.admin.deleteUser(userId);
  if (del.error && !/not.?found/i.test(del.error.message ?? '')) throw new AppError('internal', { stage: 'auth_delete' });
  await ctx.finish({ user_id: userId });
  return { response: { student_id: ctx.payload.student_id ?? null, erased: true } };
}

export async function executeResetPassword(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  const password = startingPassword(await hasGlobalRole(s.admin, userId));
  const upd = await s.admin.auth.admin.updateUserById(userId, { password });
  if (upd.error) throw new AppError('internal', { stage: 'auth_password' });
  await ctx.finish({ user_id: userId }); // must_change_password = true
  await revokeSessions(s.admin, userId);
  return { response: { user_id: userId, temporary_password: password, must_change_password: true } };
}

export async function executeChangeUsername(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  const username = String(ctx.payload.username);
  const current = await s.admin.auth.admin.getUserById(userId);
  if (current.error || !current.data.user) throw new AppError('not_found');
  const email = current.data.user.email ?? '';

  // 1) الاسم متاح في profiles قبل لمس Auth (لا يُغيَّر بريد الدخول لاسم محجوز)
  const taken = await s.admin.from('profiles').select('id').eq('username', username).neq('id', userId).limit(1);
  if (taken.error) throw new AppError('internal', { stage: 'username_check' });
  if ((taken.data ?? []).length > 0) throw new AppError('conflict', { field: 'username' });

  const synthetic = `@users.${s.academyDomain}`;
  const followsUsername = email.endsWith(synthetic);
  if (followsUsername) {
    // 2) حساب بريده اصطناعي: يتبع البريد اسم المستخدم الجديد
    const upd = await s.admin.auth.admin.updateUserById(userId, {
      email: usernameToLoginEmail(username, s.academyDomain),
      email_confirm: true,
    });
    if (upd.error) {
      if (isAlreadyRegistered(upd.error)) throw new AppError('conflict', { field: 'username' });
      throw new AppError('internal', { stage: 'auth_email' });
    }
  }

  // 3) الإكمال في profiles؛ إن فشل (مثل سباق على الاسم نفسه) يعود بريد Auth كما كان
  try {
    await ctx.finish({ user_id: userId, username });
  } catch (error) {
    if (followsUsername) {
      const revert = await s.admin.auth.admin.updateUserById(userId, { email, email_confirm: true });
      if (revert.error) {
        console.error('[admin-api] تعذّر إرجاع بريد الدخول بعد فشل تغيير اسم المستخدم', { userId, intentId: ctx.intentId });
        throw new AppError('internal', { stage: 'auth_email_revert' });
      }
    }
    throw error;
  }
  return { response: { user_id: userId, username } };
}

export async function executeResetMfa(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  const factors = await s.admin.auth.admin.mfa.listFactors({ userId });
  if (factors.error) throw new AppError('internal', { stage: 'mfa_list' });
  for (const factor of factors.data.factors) {
    const del = await s.admin.auth.admin.mfa.deleteFactor({ id: factor.id, userId });
    if (del.error) throw new AppError('internal', { stage: 'mfa_delete' });
  }
  await ctx.finish({ user_id: userId, factors_removed: factors.data.factors.length });
  await revokeSessions(s.admin, userId);
  return { response: { user_id: userId, factors_removed: factors.data.factors.length } };
}

export async function executeRevokeDevice(_s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const deviceId = String(ctx.payload.device_id);
  await ctx.finish({ device_id: deviceId });
  return { response: { device_id: deviceId, revoked: true } };
}

/** استعادة حساب محذوف حذفاً ناعماً (D271): يُعاد حساب الدخول في Auth بالمعرّف نفسه، ثم يُعاد الملف والأدوار في القاعدة. */
export async function executeRestoreUser(s: Services, ctx: OperationContext): Promise<OperationOutcome> {
  const userId = targetUserId(ctx);
  const { data, error } = await s.admin.from('profiles').select('account_kind, released_identity').eq('id', userId).maybeSingle();
  if (error) throw new AppError('internal', { stage: 'restore_read' });
  if (!data) throw new AppError('not_found');
  const kind = (data as { account_kind: string }).account_kind;
  const ident = ((data as { released_identity: Record<string, unknown> | null }).released_identity ?? {}) as {
    username?: string;
    email?: string;
    phone?: string;
    global_roles?: unknown[];
  };
  const loginEmail =
    kind === 'guardian'
      ? phoneToLoginEmail(ident.phone ?? '', s.academyDomain)
      : kind === 'student'
        ? usernameToLoginEmail(ident.username ?? '', s.academyDomain)
        : (ident.email ?? usernameToLoginEmail(ident.username ?? '', s.academyDomain));
  const password = startingPassword(Array.isArray(ident.global_roles) && ident.global_roles.length > 0);
  const created = await s.admin.auth.admin.createUser({
    id: userId,
    email: loginEmail,
    password,
    email_confirm: true,
    app_metadata: { idempotency_key: ctx.idempotencyKey, intent_id: ctx.intentId },
  });
  if (created.error) {
    if (isAlreadyRegistered(created.error)) throw new AppError('conflict', { field: 'username_or_email' });
    throw new AppError('internal', { stage: 'auth_restore' });
  }
  try {
    await ctx.finish({ user_id: userId });
  } catch (err) {
    // تعويض: لا نترك حساب Auth لملف ما زال مؤرشفاً
    await s.admin.auth.admin.deleteUser(userId).catch(() => {
      /* المصالحة تلتقط اليتيم */
    });
    throw err;
  }
  return { response: { user_id: userId, restored: true, temporary_password: password, must_change_password: true } };
}
