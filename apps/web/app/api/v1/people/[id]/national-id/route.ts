// رقم الهوية المشفر (D29/D82): PUT يحفظ (أو يمسح بـ null)، و GET يعيد الرقم كاملاً لمن يحق له.
// {id} معرّف الحساب أو معرّف الطالب. الصلاحية في القاعدة بصفة المستخدم، والتشفير هنا.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError } from '@/lib/errors';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createAdminClient } from '@/lib/server/admin-client';
import { academyDomain } from '@/lib/server/config';
import { readNationalId, writeNationalId } from '@/lib/server/national-id';
import { normalizeNationalId } from '@/lib/server/pii';
import { completePendingIdentity } from '@/lib/server/student-identity';
import { createUserClient } from '@/lib/server/user-client';
import { UUID_RE } from '@/lib/uuid';

const body = z.object({ national_id: z.string().max(40).nullable() }).strict();

async function actor(request: Request, params: Promise<{ id: string }>) {
  const { id } = await params;
  if (!UUID_RE.test(id)) throw new AppError('validation_failed', { fields: ['id'] });
  const token = readBearerToken(request);
  const user = createUserClient(token);
  const { data, error } = await user.auth.getUser(token);
  if (error || !data.user) throw new AppError('unauthenticated');
  return { id, user, actorId: data.user.id };
}

export async function PUT(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const { id, user, actorId } = await actor(request, context.params);
    const { national_id } = await readJsonBody(request, body);
    const out = await writeNationalId(user, actorId, id, national_id);
    // D228: الطالب «بيانات ناقصة» يكتمل حسابه بحفظ هويته (اسم المستخدم = الرقم، وكلمة البداية، ورفع الإيقاف)
    const normalized = national_id == null ? null : normalizeNationalId(national_id);
    const identity = normalized ? await completePendingIdentity(createAdminClient(), academyDomain(), actorId, out.person, normalized) : null;
    return NextResponse.json({ saved: true, last4: out.last4, ...(identity ? { identity } : {}) }, { headers: { 'cache-control': 'private, no-store' } });
  } catch (e) {
    return errorResponse(e);
  }
}

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const { id, user, actorId } = await actor(request, context.params);
    const national_id = await readNationalId(user, actorId, id);
    return NextResponse.json({ national_id }, { headers: { 'cache-control': 'private, no-store' } });
  } catch (e) {
    return errorResponse(e);
  }
}
