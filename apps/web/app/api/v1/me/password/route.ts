// تغيير المستخدم كلمة مروره بنفسه (أول دخول بكلمة مؤقتة، أو تغيير لاحق).
// يتحقق من التوكن عند Auth، ومن كلمة المرور الحالية، ثم يغيّر الكلمة بخادمنا ويمسح علم الإجبار ويُنهي الجلسات الأخرى.
// لا يمر بنوايا Admin لأنه تصرف على حساب المستخدم نفسه فقط، والهوية من التوكن لا من الجسم.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError } from '@/lib/errors';
import { createAdminClient } from '@/lib/server/admin-client';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createAnonClient, createUserClient } from '@/lib/server/user-client';
import { jwtClaims } from '@/lib/server/jwt';
import { defaultTempPassword } from '@/lib/server/passwords';

const body = z
  .object({ current_password: z.string().min(1).max(128), new_password: z.string().min(8).max(128) })
  .strict();

export async function POST(request: Request) {
  try {
    const token = readBearerToken(request);
    const { current_password, new_password } = await readJsonBody(request, body);

    const { data, error } = await createUserClient(token).auth.getUser(token);
    if (error || !data.user) throw new AppError('unauthenticated');
    const user = data.user;
    if (!user.email) throw new AppError('invalid_state', { reason: 'no_login_email' });
    if (new_password === current_password) throw new AppError('validation_failed', { fields: ['new_password'], reason: 'same_password' });
    // الكلمة الافتراضية الموحَّدة لا تُختار كلمةً جديدة، وإلا بقي الحساب مفتوحاً بها (D170)
    if (new_password === defaultTempPassword()) throw new AppError('validation_failed', { fields: ['new_password'], reason: 'default_password' });

    // التوكن تحقق منه Auth للتو؛ نقرأ منه مستوى الجلسة ومعرّفها فقط
    const claims = jwtClaims(token);
    // D77: التحقق بخطوتين اختياري؛ ومن فعّله لحسابه لا تُغيَّر كلمته إلا من جلسة أدخل فيها الرمز
    const hasVerifiedFactor = (user.factors ?? []).some((f) => f.status === 'verified');
    if (hasVerifiedFactor && claims.aal !== 'aal2') throw new AppError('mfa_required');

    // كلمة المرور الحالية: دخول بعميل لا يحفظ جلسة (جلسته تُنهى مع الجلسات الأخرى أدناه)
    const verify = await createAnonClient().auth.signInWithPassword({ email: user.email, password: current_password });
    if (verify.error) {
      if (verify.error.status === 429) throw new AppError('rate_limited');
      throw new AppError('validation_failed', { fields: ['current_password'], reason: 'wrong_current_password' });
    }

    const admin = createAdminClient();
    const upd = await admin.auth.admin.updateUserById(user.id, { password: new_password });
    if (upd.error) {
      // سياسة كلمات المرور في Auth (طول، كلمات مسربة): نعيدها كخطأ تحقق لا كخطأ داخلي
      if (upd.error.status === 422) throw new AppError('validation_failed', { fields: ['new_password'] });
      throw new AppError('internal', { stage: 'auth_password' });
    }
    const cleared = await admin.rpc('admin_clear_must_change_password', { p_user: user.id });
    if (cleared.error) throw new AppError('internal', { stage: 'clear_flag' });
    // من يملك جلسة مسروقة أخرى يخرج بتغيير الكلمة؛ وتبقى الجلسة الحالية
    const revoked = await admin.rpc('admin_revoke_other_sessions', { p_user: user.id, p_keep: claims.session_id ?? null });
    if (revoked.error) throw new AppError('internal', { stage: 'revoke_sessions' });

    return NextResponse.json({ ok: true });
  } catch (e) {
    return errorResponse(e);
  }
}
