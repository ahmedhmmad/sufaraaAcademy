// رقم الهوية المشفر (D29/D82): PUT يحفظ (أو يمسح بـ null)، و GET يعيد الرقم كاملاً لمن يحق له.
// {id} معرّف الحساب أو معرّف الطالب. الصلاحية في القاعدة بصفة المستخدم، والتشفير هنا.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError } from '@/lib/errors';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { readNationalId, writeNationalId } from '@/lib/server/national-id';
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
    return NextResponse.json({ saved: true, last4: out.last4 });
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
