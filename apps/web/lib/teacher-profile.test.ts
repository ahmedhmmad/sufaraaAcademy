import { describe, expect, it } from 'vitest';
import { checkTeacherProfile, phoneProblem, savedPhonePreview } from './teacher-profile';

const run = (o: Record<string, string>) => checkTeacherProfile((k) => o[k] ?? '', '2026-12-22');
const good = { full_name: 'أحمد محمد', phone: '0599123456', whatsapp: '00970599123456' };

describe('checkTeacherProfile (D277)', () => {
  it('الحد الأدنى صالح: الاسم والجوال والواتساب، والباقي اختياري', () => {
    const r = run(good);
    expect(r.errors).toEqual({});
    expect(r.args).toMatchObject({ p_phone: '+970599123456', p_whatsapp: '+970599123456', p_birth_date: null, p_quran_memorized_parts: null });
  });
  it('كل الأخطاء تظهر دفعة واحدة', () => {
    expect(Object.keys(run({ birth_date: '2030-01-01', quran_memorized_parts: '31' }).errors).sort()).toEqual(['birth_date', 'full_name', 'phone', 'quran_memorized_parts', 'whatsapp']);
  });
  it('سبب رفض الرقم محدد', () => {
    expect(phoneProblem('', 'رقم الواتساب')).toContain('مطلوب');
    expect(phoneProblem('059912345', 'رقم الواتساب')).toContain('ناقص: كتبت 9');
    expect(phoneProblem('05991234567', 'رقم الواتساب')).toContain('زائد: كتبت 11');
    expect(phoneProblem('0599 abc', 'رقم الواتساب')).toContain('حروف');
    expect(phoneProblem('0791234567', 'رقم الواتساب')).toContain('رمز الدولة');
    expect(phoneProblem('٠٥٩٩١٢٣٤٥٦', 'رقم الواتساب')).toBeNull();
  });
  it('معاينة الصيغة المحفوظة', () => {
    expect(savedPhonePreview('01012345678')).toBe('00201012345678');
    expect(savedPhonePreview('05')).toBeNull();
  });
  it('الأجزاء بالأرقام العربية، والدورات سطراً سطراً', () => {
    const r = run({ ...good, quran_memorized_parts: '٣٠', tajweed_courses: 'تجويد | دار القرآن\n\nأحكام' });
    expect(r.errors).toEqual({});
    expect(r.args).toMatchObject({ p_quran_memorized_parts: 30, p_tajweed_courses: [{ courseName: 'تجويد', issuer: 'دار القرآن' }, { courseName: 'أحكام', issuer: null }] });
  });
});
