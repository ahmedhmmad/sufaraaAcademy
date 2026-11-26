// حسم صف محجوز من استيراد الطلاب (D184، spec/77): link = ربط بطالب قائم وإثراؤه، create = طالب جديد (اسم الدخول = الهوية والكلمة الافتراضية)،
// skip = تخطٍّ. الصلاحيات في القاعدة بصفة المستخدم نفسه؛ والخادم يُشفّر الهوية وينشئ مستخدم Auth ويحذفه إن فشلت القاعدة.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError, mapPgError } from '@/lib/errors';
import { usernameToLoginEmail } from '@/lib/identity';
import { parseDate, parseNationalId } from '@/lib/import/students-form';
import { createAdminClient } from '@/lib/server/admin-client';
import { academyDomain } from '@/lib/server/config';
import { startingPassword } from '@/lib/server/passwords';
import { decryptPii, encryptPii, hashNationalId, lastFour } from '@/lib/server/pii';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createUserClient } from '@/lib/server/user-client';
import { UUID_RE } from '@/lib/uuid';

const body = z
  .object({
    review_id: z.string().regex(UUID_RE),
    action: z.enum(['link', 'create', 'skip']),
    target: z.string().regex(UUID_RE).optional(),
    /** تصحيحات المدير في الصندوق: الفارغ يعني «بلا تغيير» */
    birth_date: z.string().max(20).optional(),
    gender: z.enum(['m', 'f']).optional(),
    national_id: z.string().max(40).optional(),
  })
  .strict();

export async function POST(request: Request) {
  try {
    const token = readBearerToken(request);
    const user = createUserClient(token);
    const { data: auth, error: authError } = await user.auth.getUser(token);
    if (authError || !auth.user) throw new AppError('unauthenticated');
    const input = await readJsonBody(request, body);

    // الصف مرئي للمستخدم وفق RLS (صلاحيته على مركز الصف)
    const seen = await user.from('student_import_review').select('id, status').eq('id', input.review_id).maybeSingle();
    if (seen.error) throw mapPgError(seen.error);
    if (!seen.data) throw new AppError('not_found');

    const overrides: Record<string, unknown> = {};
    if (input.birth_date) {
      const d = parseDate(input.birth_date);
      if (!d.value) return NextResponse.json({ code: 'validation_failed', message: d.error ?? 'تاريخ الميلاد غير صالح' }, { status: 422 });
      overrides.birth_date = d.value;
    }
    if (input.gender) overrides.gender = input.gender;
    let username: string | null = null;
    if (input.national_id) {
      const id = parseNationalId(input.national_id);
      if (!id.value) return NextResponse.json({ code: 'validation_failed', message: id.error ?? 'رقم الهوية غير صالح' }, { status: 422 });
      username = id.value;
      Object.assign(overrides, { id_enc: encryptPii(id.value), id_last4: lastFour(id.value), id_hash: hashNationalId(id.value) });
    }

    if (input.action === 'skip' || input.action === 'link') {
      if (input.action === 'link' && !input.target) throw new AppError('validation_failed', { fields: ['target'] });
      const { data, error } = await user.rpc('review_resolve', { p_review: input.review_id, p_action: input.action, p_target: input.target ?? null, p_overrides: overrides });
      if (error) throw mapPgError(error);
      const out = data as { ok: boolean; messages?: string[] };
      if (!out.ok) return NextResponse.json({ code: 'validation_failed', message: (out.messages ?? ['تعذّر التطبيق']).join('، ') }, { status: 422 });
      return NextResponse.json(out);
    }

    // create: الهوية اسم الدخول؛ من الصندوق، وإلا من الصف نفسه (مشفَّرة في القاعدة)
    const admin = createAdminClient();
    if (!username) {
      const row = await admin.from('student_import_review').select('payload').eq('id', input.review_id).single();
      const enc = (row.data?.payload as { id_enc?: string } | null)?.id_enc;
      username = enc ? decryptPii(enc) : null;
    }
    if (!username || !/^(\d{9}|\d{14})$/.test(username)) {
      return NextResponse.json({ code: 'validation_failed', message: 'اكتب رقم هوية صحيحاً (9 أو 14 رقماً) لإنشاء الحساب: هو اسم الدخول' }, { status: 422 });
    }
    const password = startingPassword(false);
    const created = await admin.auth.admin.createUser({ email: usernameToLoginEmail(username, academyDomain()), password, email_confirm: true });
    if (created.error) {
      const taken = /already|registered|exists/i.test(created.error.message);
      return NextResponse.json({ code: 'conflict', message: taken ? 'رقم الهوية هذا مسجَّل اسم دخول لحساب آخر: لا يمكن إنشاء حساب به' : 'تعذّر إنشاء حساب الدخول' }, { status: taken ? 409 : 500 });
    }
    const userId = created.data.user.id;
    const { data, error } = await user.rpc('review_create', { p_review: input.review_id, p_user: userId, p_username: username, p_overrides: overrides });
    if (error) {
      await admin.auth.admin.deleteUser(userId).catch(() => {});
      throw mapPgError(error);
    }
    return NextResponse.json({ ...(data as object), temporary_password: password, username });
  } catch (e) {
    return errorResponse(e);
  }
}
