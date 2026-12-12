// تعريف كل عملية في Admin API: الجسم المسموح، والحمولة المربوطة بالتفويض، والتنفيذ.
import { z } from 'zod';
import { E164_RE, PHONE_LOGIN_PREFIX, USERNAME_RE, normalizeUsername } from '@/lib/identity';
import type { Json } from './admin-operation';
import {
  executeChangeUsername,
  executeCreateUser,
  executeDeleteUser,
  executeDisableUser,
  executeEnableUser,
  executeEraseStudent,
  executeResetMfa,
  executeRestoreUser,
  executeResetPassword,
  executeRevokeDevice,
} from './operations';
import type { RouteSpec } from './route-helpers';

const GLOBAL_ROLES = [
  'admin',
  'academy_director',
  'general_supervisor',
  'secretary',
  'hifz_supervisor',
  'courses_supervisor',
  'accountant',
] as const;

// strict(): أي حقل غير معروف (مثل role أو active) يُرفض بدل أن يُتجاهل بصمت
export const createUserBody = z
  .object({
    kind: z.enum(['staff', 'student', 'guardian']),
    full_name: z.string().trim().min(2).max(120),
    center_id: z.string().uuid().nullish(),
    username: z.string().trim().toLowerCase().regex(USERNAME_RE).refine((v) => !v.startsWith(PHONE_LOGIN_PREFIX), 'محجوزة').optional(),
    phone: z.string().trim().regex(E164_RE).optional(),
    email: z.string().trim().toLowerCase().email().optional(),
    gender: z.enum(['m', 'f']).optional(),
    birth_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
    membership_role: z.enum(['center_supervisor', 'teacher', 'staff']).optional(),
    global_roles: z.array(z.enum(GLOBAL_ROLES)).max(6).optional(),
    // ولي أمر: معرّفات الطلاب (جدول students) الذين يُربط بهم عند الإنشاء
    guardian_of: z.array(z.string().uuid()).max(10).optional(),
    // D147: طالب يضيفه المعلم في حلقة يدرّسها (تتحقق منها قاعدة البيانات في التفويض)
    circle_id: z.string().uuid().optional(),
    // D228: طالب غير مسجل من تقرير المعلم باسم مستخدم مؤقت tmp.NNNN، يُسجَّل في الحلقة من start_date، وحسابه موقوف حتى هويته
    pending_identity: z.literal(true).optional(),
    start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
    program: z.string().regex(/^[a-z_]{2,40}$/).optional(),
  })
  .strict();
export type CreateUserBody = z.infer<typeof createUserBody>;

export const createUserSpec: RouteSpec<CreateUserBody> = {
  operation: 'users.create',
  bodySchema: createUserBody,
  centerId: (b) => b.center_id ?? null,
  payload: (b) => {
    const { center_id: _center, ...rest } = b;
    // نزيل المفاتيح الفارغة: الحمولة نفسها تُجزَّأ وتُربط بالتفويض
    return Object.fromEntries(Object.entries(rest).filter(([, v]) => v !== undefined)) as Json;
  },
  execute: executeCreateUser,
  successStatus: 201,
};

const reasonBody = z.object({ reason: z.string().trim().min(3).max(500) }).strict();
const emptyBody = z.object({}).strict();

export const disableUserSpec: RouteSpec<z.infer<typeof reasonBody>> = {
  operation: 'users.disable',
  bodySchema: reasonBody,
  centerId: () => null,
  payload: (b, p) => ({ user_id: p.id ?? '', reason: b.reason }),
  execute: executeDisableUser,
};

export const enableUserSpec: RouteSpec<z.infer<typeof reasonBody>> = {
  operation: 'users.enable',
  bodySchema: reasonBody,
  centerId: () => null,
  payload: (b, p) => ({ user_id: p.id ?? '', reason: b.reason }),
  execute: executeEnableUser,
};

export const deleteUserSpec: RouteSpec<z.infer<typeof reasonBody>> = {
  operation: 'users.delete',
  bodySchema: reasonBody,
  centerId: () => null,
  payload: (b, p) => ({ user_id: p.id ?? '', reason: b.reason }),
  execute: executeDeleteUser,
};

// مسح الطالب بطلبه (spec/94): user_id = ملف الطالب (حساب Auth)، وتتحقق القاعدة أنه ملف الطالب نفسه، وأن الاسم المكتوب يطابق
const eraseStudentBody = z
  .object({
    user_id: z.string().uuid(),
    reason: z.string().trim().min(3).max(500),
    requested_by: z.enum(['student', 'guardian']),
    confirm_name: z.string().trim().min(2).max(120),
  })
  .strict();
export const eraseStudentSpec: RouteSpec<z.infer<typeof eraseStudentBody>> = {
  operation: 'students.erase',
  bodySchema: eraseStudentBody,
  centerId: () => null,
  payload: (b, p) => ({
    student_id: p.id ?? '',
    user_id: b.user_id,
    reason: b.reason,
    requested_by: b.requested_by,
    confirm_name: b.confirm_name,
  }),
  execute: executeEraseStudent,
};

export const resetPasswordSpec: RouteSpec<z.infer<typeof emptyBody>> = {
  operation: 'users.reset_password',
  bodySchema: emptyBody,
  centerId: () => null,
  payload: (_b, p) => ({ user_id: p.id ?? '' }),
  execute: executeResetPassword,
};

const resetMfaBody = z
  .object({ reason: z.string().trim().min(3).max(500), identity_verified_by: z.string().trim().min(2).max(200) })
  .strict();
export const resetMfaSpec: RouteSpec<z.infer<typeof resetMfaBody>> = {
  operation: 'users.reset_mfa',
  bodySchema: resetMfaBody,
  centerId: () => null,
  payload: (b, p) => ({ user_id: p.id ?? '', reason: b.reason, identity_verified_by: b.identity_verified_by }),
  execute: executeResetMfa,
};

const usernameBody = z
  .object({ username: z.string().trim().toLowerCase().regex(USERNAME_RE).refine((v) => !v.startsWith(PHONE_LOGIN_PREFIX), 'محجوزة') })
  .strict();
export const changeUsernameSpec: RouteSpec<z.infer<typeof usernameBody>> = {
  operation: 'users.change_username',
  bodySchema: usernameBody,
  centerId: () => null,
  payload: (b, p) => ({ user_id: p.id ?? '', username: normalizeUsername(b.username) }),
  execute: executeChangeUsername,
};

const revokeDeviceBody = z
  .object({
    reason: z.enum(['lost', 'stolen', 'left_academy', 'other']),
    wipe: z.boolean(),
    note: z.string().trim().max(500).optional(),
  })
  .strict();
export const revokeDeviceSpec: RouteSpec<z.infer<typeof revokeDeviceBody>> = {
  operation: 'devices.revoke',
  bodySchema: revokeDeviceBody,
  centerId: () => null,
  payload: (b, p) => ({ device_id: p.id ?? '', reason: b.reason, wipe: b.wipe, ...(b.note ? { note: b.note } : {}) }),
  execute: executeRevokeDevice,
};

export const restoreUserSpec: RouteSpec<z.infer<typeof reasonBody>> = {
  operation: 'users.restore',
  bodySchema: reasonBody,
  centerId: () => null,
  payload: (b, p) => ({ user_id: p.id ?? '', reason: b.reason }),
  execute: executeRestoreUser,
};
