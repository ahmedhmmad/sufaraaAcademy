// D186: بحث المعلم برقم الهوية عن طالب مركزه غير المسجَّل، لإضافته إلى حلقته (الويب والتطبيق).
// بصمة الرقم بمفتاح الخادم (D82/D148) فتُحسب هنا، ثم teacher_find_student بصفة المستخدم: الصلاحية والنطاق في القاعدة.
// ويُرسَل الرقم المطبَّع اسمَ دخول أيضاً (اسم الدخول = رقم الهوية، D170/D183) لمن لم تُحفظ بصمته.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError, mapPgError } from '@/lib/errors';
import { hashNationalId, normalizeNationalId } from '@/lib/server/pii';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createUserClient } from '@/lib/server/user-client';
import { UUID_RE } from '@/lib/uuid';

const body = z.object({ national_id: z.string().min(1).max(40) }).strict();

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  try {
    const { id } = await context.params;
    if (!UUID_RE.test(id)) throw new AppError('validation_failed', { fields: ['id'] });
    const token = readBearerToken(request);
    const user = createUserClient(token);
    const { national_id } = await readJsonBody(request, body);
    let normalized: string | null;
    try {
      normalized = normalizeNationalId(national_id);
    } catch {
      normalized = null;
    }
    if (!normalized) throw new AppError('validation_failed', { fields: ['national_id'], reason: 'invalid_national_id' });
    const { data, error } = await user.rpc('teacher_find_student', {
      p_circle: id,
      p_username: normalized.toLowerCase(),
      p_hash: hashNationalId(normalized),
    });
    if (error) throw mapPgError(error);
    return NextResponse.json(data, { headers: { 'cache-control': 'private, no-store' } });
  } catch (e) {
    return errorResponse(e);
  }
}
