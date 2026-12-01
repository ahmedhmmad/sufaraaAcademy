import { describe, expect, it } from 'vitest';
import { hifzCells, sheetWorkingDays, type CircleExportRow } from './circle-export';

const row = (notes: string, extra: Partial<CircleExportRow> = {}): CircleExportRow => ({
  student_id: 's', name: 'طالب', birth_date: null, new_quarters: 20, review_quarters: 40, from_idx: null, to_idx: null,
  memorized_juz: null, completed_quran: false, attendance_days: 0, absence_days: 0, notes, program: 'hifz', ...extra,
});

describe('صف التحفيظ من ملاحظات نموذج تقرير المعلمين (أكتوبر 2026)', () => {
  it('آخر ما وصل إليه في «إلى»، والأجزاء في «الحفظ بالكامل»، والمنهج في البرنامج، والباقي ملاحظة', () => {
    const c = hifzCells(row('المنهج: حفظ · آخر ما وصل إليه: القيامة 19 · الأجزاء المحفوظة: 1 · العمر: 12'), 0);
    expect(c.to).toBe('القيامة 19');
    expect(c.from).toBe('—');
    expect(c.memorized).not.toBe('—');
    expect(c.program).toBe('تحفيظ');
    expect(c.notes).toBe('العمر: 12');
    expect(c.pages).toBe(5);
    expect(c.review).toBe(10);
  });
  it('منهج غير الحفظ يظهر كما كتبه المعلم', () => {
    expect(hifzCells(row('المنهج: قراءة · آخر ما وصل إليه: النبأ 30'), 0).program).toBe('قراءة');
  });
});

describe('نطاق التثبيت في التقرير الشهري (D200)', () => {
  const tathbeet = { program: 'tathbeet', program_info: { name: 'تثبيت', measure: 'pages' as const, book_title: null, book_pages: null }, program_pages: 5, program_percent: 2.5 };
  it('«من» و«إلى» من أول بداية وآخر نهاية للتثبيت في الشهر', () => {
    const c = hifzCells(row('', { ...tathbeet, tathbeet_from_idx: 8, tathbeet_to_idx: 20 }));
    expect(c.from).toBe('البقرة 1');
    expect(c.to).toBe('البقرة 13');
    expect(c.pages).toBe(5);
  });
  it('التثبيت المسجَّل بالصفحات وحدها يبقى «—»', () => {
    const c = hifzCells(row('', tathbeet));
    expect(c.from).toBe('—');
    expect(c.to).toBe('—');
  });
});

describe('أيام دوام حلقة الركيزة (spec/99)', () => {
  it('حلقة الركيزة: الحضور من سجلات الطالب لا (أيام الدوام − الغياب)', () => {
    const wd = sheetWorkingDays({ working_days: 20, attendance_source: 'rakeeza' });
    expect(wd).toBeNull();
    expect(hifzCells(row('', { attendance_days: 16, absence_days: 2 }), wd).attendance).toBe(16);
  });
  it('الحلقة بجدولها: أيام الدوام − الغياب كما هي', () => {
    const wd = sheetWorkingDays({ working_days: 20, attendance_source: 'schedule' });
    expect(hifzCells(row('', { attendance_days: 16, absence_days: 2 }), wd).attendance).toBe(18);
  });
});
