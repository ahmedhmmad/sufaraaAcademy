import { describe, expect, it } from 'vitest';
import { createUserBody } from './specs';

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
