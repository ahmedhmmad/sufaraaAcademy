import { describe, expect, it } from 'vitest';
import { staffWaText, type StaffWaItem } from './staff-message';

const item = (p: Partial<StaffWaItem>): StaffWaItem => ({ kind: 'exam_scored', title: 'نهائي التأهيلية', link: '/exams/1', center: 'مركز أ', exam_kind: 'course_final', total: 20, passed: 18, certificates: 0, ...p });
const msg = (items: StaffWaItem[]) => staffWaText({ id: 'x', phone: '+970', name: 'هديل', honorific: 'أ.', items }, 'https://app.example/');

describe('رسائل الطاقم (spec/121)', () => {
  it('الرصد: المطلوب والعدد والرابط', () => {
    expect(msg([item({})])).toBe(
      'السلام عليكم ورحمة الله أ. هديل،\nانتهى رصد نتائج «نهائي التأهيلية» في مركز أ، وهي بانتظار اعتمادك.\nعدد الناجحين: 18 من 20\nيُرجى الدخول إلى الموقع ومراجعة النتائج واعتمادها:\nhttps://app.example/exams/1',
    );
  });
  it('خطوتان لشخص واحد في رسالة واحدة', () => {
    const t = msg([item({ kind: 'exam_approved' }), item({ kind: 'certificate_pending', certificates: 18, link: '/certificates' })]);
    expect(t.match(/السلام عليكم/g)).toHaveLength(1);
    expect(t).toContain('للعلم والمتابعة');
    expect(t).toContain('عدد الشهادات: 18');
    expect(t).toContain('https://app.example/certificates');
  });
  it('لكل خطوة نصها، ولا قيمة فارغة في النص', () => {
    for (const kind of ['exam_scored', 'program_cert_center', 'exam_department', 'exam_returned', 'exam_approved', 'certificate_pending', 'certificates_issued', 'certificate_rejected', 'x']) {
      expect(msg([item({ kind, center: null, total: 0, link: null })])).not.toMatch(/null|undefined|NaN/);
    }
  });
});
