// استيراد بيانات الطلاب من ملف النموذج (D182، spec/75): POST {apply:false} تخطيط بلا كتابة، و{apply:true} تطبيق ذري.
// رقم الهوية يُشفَّر ويُبصَّم هنا (المفتاح خارج Postgres، D29/D82)، والصلاحيات كلها في القاعدة بصفة المستخدم نفسه.
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { AppError, mapPgError } from '@/lib/errors';
import { encryptPii, hashNationalId, lastFour, normalizeNationalId } from '@/lib/server/pii';
import { errorResponse, readBearerToken, readJsonBody } from '@/lib/server/route-helpers';
import { createUserClient } from '@/lib/server/user-client';
import { UUID_RE } from '@/lib/uuid';

const nullable = <T extends z.ZodTypeAny>(t: T) => t.nullable();
const row = z
  .object({
    row: z.number().int().min(1),
    source_rows: z.array(z.number().int().min(1)).max(50),
    center_id: z.string().regex(UUID_RE),
    full_name: z.string().min(2).max(120),
    birth_date: nullable(z.string().regex(/^\d{4}-\d{2}-\d{2}$/)),
    gender: nullable(z.enum(['m', 'f'])),
    national_id: nullable(z.string().max(40)),
    whatsapp: nullable(z.string().regex(/^\+[1-9][0-9]{6,14}$/)),
    program_label: nullable(z.string().max(60)),
    program_code: nullable(z.string().max(40)),
    delivery_mode: nullable(z.enum(['in_person', 'online'])),
    juz: nullable(z.number().int().min(0).max(30)),
    plan_quarters: nullable(z.number().int().min(0).max(2400)),
    ahkam: z.array(z.enum(['arabic_reading', 'qualifying', 'advanced', 'sanad_qualification', 'sanad', 'qiraat'])).max(6),
    other_courses: z.boolean(),
    joined_at: nullable(z.string().regex(/^\d{4}-\d{2}-\d{2}$/)),
    teacher_name: nullable(z.string().max(120)),
    warnings: z.array(z.string().max(500)).max(30),
  })
  .passthrough();
const body = z
  .object({
    apply: z.boolean(),
    file_sha256: z.string().regex(/^[0-9a-f]{64}$/),
    file_name: z.string().max(200),
    total: z.number().int().min(0).max(5000),
    rows: z.array(row).min(1).max(2000),
  })
  .strict();

export async function POST(request: Request) {
  try {
    const token = readBearerToken(request);
    const user = createUserClient(token);
    const { data: auth, error: authError } = await user.auth.getUser(token);
    if (authError || !auth.user) throw new AppError('unauthenticated');
    const input = await readJsonBody(request, body);

    const rows = input.rows.map((r) => {
      const { national_id, ...rest } = r;
      let sealed: Record<string, string> = {};
      if (national_id) {
        let id: string | null;
        try {
          id = normalizeNationalId(national_id);
        } catch {
          throw new AppError('validation_failed', { fields: ['national_id'], row: r.row });
        }
        if (id) sealed = { id_enc: encryptPii(id), id_last4: lastFour(id), id_hash: hashNationalId(id) };
      }
      return { ...rest, ...sealed };
    });

    const { data, error } = await user.rpc('students_form_run', {
      p_rows: rows,
      p_apply: input.apply,
      p_file_sha256: input.file_sha256,
      p_file_name: input.file_name,
      p_total: input.total,
    });
    if (error) throw mapPgError(error);
    return NextResponse.json(data, { headers: { 'cache-control': 'private, no-store' } });
  } catch (e) {
    return errorResponse(e);
  }
}
