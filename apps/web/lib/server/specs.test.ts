import { describe, expect, it } from 'vitest';
import { createUserBody, eraseStudentSpec } from './specs';

// D228: «سجّله طالباً جديداً» من تقرير المعلم يرسل start_date = أول الشهر. كان النمط بلا \d فرُفض كل تاريخ.
describe('createUserBody: طالب من تقرير المعلم', () => {
  const body = { kind: 'student', full_name: 'أمير رجائي حجاج', username: 'tmp.0001', pending_identity: true, circle_id: '00000000-0000-4000-8000-000000000001' };
  it('يقبل تاريخ البداية بصيغة YYYY-MM-DD', () => {
    expect(createUserBody.safeParse({ ...body, start_date: '2026-11-01' }).success).toBe(true);
  });
  it('ويرفض غيرها', () => {
    expect(createUserBody.safeParse({ ...body, start_date: '1/11/2026' }).success).toBe(false);
    expect(createUserBody.safeParse({ ...body, start_date: 'dddd-dd-dd' }).success).toBe(false);
  });
});

// spec/94: مسح الطالب بطلبه. الحمولة المربوطة بالتفويض تحمل معرف الطالب من المسار، والجسم صارم.
describe('eraseStudentSpec', () => {
  const body = { user_id: '00000000-0000-4000-8000-000000000011', reason: 'طلب ولي الأمر', requested_by: 'guardian', confirm_name: 'زيد' };
  it('يربط معرف الطالب من المسار بالحمولة', () => {
    const parsed = eraseStudentSpec.bodySchema.parse(body);
    expect(eraseStudentSpec.payload(parsed, { id: '00000000-0000-4000-8000-000000000001' })).toEqual({
      student_id: '00000000-0000-4000-8000-000000000001',
      ...body,
    });
    expect(eraseStudentSpec.operation).toBe('students.erase');
  });
  it('يرفض حقلاً زائداً أو طالباً غير محدد', () => {
    expect(eraseStudentSpec.bodySchema.safeParse({ ...body, force: true }).success).toBe(false);
    expect(eraseStudentSpec.bodySchema.safeParse({ ...body, requested_by: 'teacher' }).success).toBe(false);
    expect(eraseStudentSpec.bodySchema.safeParse({ ...body, reason: 'x' }).success).toBe(false);
  });
});
