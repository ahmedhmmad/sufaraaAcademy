// بدء معاينة «عرض ك» (spec/118): رقم الهوية يصل في جسم الطلب، وبصمته تُحسب هنا (المفتاح لا يدخل Postgres، D82).
// الصلاحية (مدير النظام وحده) وحال الموظف والتسجيل في سجل التعديلات في القاعدة.
import { cookies } from 'next/headers';
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError, mapPgError } from '@/lib/errors';
import { hashNationalId, normalizeNationalId } from '@/lib/server/pii';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createUserClient } from '@/lib/server/user-client';
import { VIEW_AS_COOKIE, VIEW_AS_ROLE_COOKIE } from '@/lib/view-as';

const body = z.object({ national_id: z.string().min(1).max(40) }).strict();

export async function POST(request: Request) {
  try {
    const user = createUserClient(readBearerToken(request));
    const { national_id } = await readJsonBody(request, body);
    let id: string | null;
    try {
      id = normalizeNationalId(national_id);
    } catch {
      id = null;
    }
    if (!id) throw new AppError('validation_failed', { fields: ['national_id'], reason: 'invalid_national_id' });
    const { data, error } = await user.rpc('view_as_start', { p_username: id.toLowerCase(), p_hash: hashNationalId(id) });
    if (error) throw mapPgError(error);
    const store = await cookies();
    const options = { path: '/', sameSite: 'lax' as const, httpOnly: true, secure: process.env.NODE_ENV === 'production' };
    store.set(VIEW_AS_COOKIE, (data as { session: string }).session, options);
    store.delete(VIEW_AS_ROLE_COOKIE);
    return NextResponse.json({ ok: true }, { headers: { 'cache-control': 'private, no-store' } });
  } catch (e) {
    return errorResponse(e);
  }
}
