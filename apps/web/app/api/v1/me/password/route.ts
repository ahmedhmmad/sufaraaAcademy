// تغيير المستخدم كلمة مروره بنفسه (أول دخول بكلمة مؤقتة، أو تغيير لاحق).
// يتحقق من التوكن عند Auth، ويغيّر الكلمة بخادمنا، ثم يمسح علم الإجبار. لا يمر بنوايا Admin
// لأنه تصرف على حساب المستخدم نفسه فقط، والهوية من التوكن لا من الجسم.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError } from '@/lib/errors';
import { createAdminClient } from '@/lib/server/admin-client';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createUserClient } from '@/lib/server/user-client';

const body = z.object({ new_password: z.string().min(8).max(128) }).strict();

export async function POST(request: Request) {
  try {
    const token = readBearerToken(request);
    const { new_password } = await readJsonBody(request, body);

    const { data, error } = await createUserClient(token).auth.getUser(token);
    if (error || !data.user) throw new AppError('unauthenticated');

    const admin = createAdminClient();
    const upd = await admin.auth.admin.updateUserById(data.user.id, { password: new_password });
    if (upd.error) {
      // سياسة كلمات المرور في Auth (طول، كلمات مسربة): نعيدها كخطأ تحقق لا كخطأ داخلي
      if (upd.error.status === 422) throw new AppError('validation_failed', { fields: ['new_password'] });
      throw new AppError('internal', { stage: 'auth_password' });
    }
    const cleared = await admin.rpc('admin_clear_must_change_password', { p_user: data.user.id });
    if (cleared.error) throw new AppError('internal', { stage: 'clear_flag' });

    return NextResponse.json({ ok: true });
  } catch (e) {
    return errorResponse(e);
  }
}
