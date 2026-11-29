import { describe, expect, it } from 'vitest';
import { circleLabel } from './circle-label';
import { ayahRange, reportCaption, reportDate, reportRow, reportRows, workText } from './daily-report';
import { quranIndex } from './quran';

const idx = (s: number, a: number) => quranIndex(s, a)!;
const w = (kind: string, quarters: number, start: number | null = null, end: number | null = null, note: string | null = null) => ({ kind, quarters, start_idx: start, end_idx: end, note });
const present = { status: 'present', note: null };

describe('daily report (D180)', () => {
  it('formats ayah ranges without dashes', () => {
    expect(ayahRange(idx(18, 1), idx(18, 15))).toBe('الكهف من 1 إلى 15');
    expect(ayahRange(idx(18, 10), idx(18, 10))).toBe('الكهف 10');
    expect(ayahRange(idx(1, 7), idx(2, 5))).toBe('من الفاتحة 7 إلى البقرة 5');
    expect(ayahRange(null, 5)).toBeNull();
  });

  it('falls back to the amount, and book programs show pages', () => {
    expect(workText(w('review', 8))).toBe('صفحتان');
    expect(workText(w('reading', 4, 12, 15), 'book')).toBe('من صفحة 12 إلى 15');
    expect(workText(w('reading', 1, 7, 7), 'pages')).toBe('صفحة 7');
  });

  it('fills the five columns from the day records', () => {
    const r = reportRow({
      name: 'أحمد',
      attendance: present,
      work: [w('review', 8, idx(67, 1), idx(67, 30), 'ممتاز'), w('new_memorization', 2, idx(18, 1), idx(18, 15)), w('new_assignment', 2, idx(18, 16), idx(18, 31)), w('tathbeet', 4)],
    });
    expect(r).toMatchObject({
      memorized: 'الكهف من 1 إلى 15، تثبيت: صفحة',
      review: 'الملك من 1 إلى 30',
      assignment: 'الكهف من 16 إلى 31',
      notes: 'ممتاز',
      missing: false,
    });
  });

  it('marks absent, excused, late and unrecorded students', () => {
    expect(reportRow({ name: 'س', attendance: { status: 'absent', note: null }, work: [] })).toMatchObject({ memorized: 'غائب', review: '', missing: false });
    expect(reportRow({ name: 'س', attendance: { status: 'excused', note: 'مريض' }, work: [] })).toMatchObject({ memorized: 'معذور', notes: 'مريض' });
    expect(reportRow({ name: 'س', attendance: { status: 'late', note: null }, work: [w('review', 4)] })).toMatchObject({ review: 'صفحة', notes: 'متأخر' });
    expect(reportRow({ name: 'س', attendance: null, work: [] })).toMatchObject({ memorized: 'لم يُسجَّل', attendance: 'لم يُسجَّل', missing: true });
    expect(reportRow({ name: 'س', attendance: present, work: [] })).toMatchObject({ memorized: 'لم يُسجَّل', missing: true });
  });

  it('merges duplicate notes and keeps the day order', () => {
    const r = reportRow({ name: 'س', attendance: { status: 'present', note: 'جيد' }, work: [w('review', 4, null, null, 'جيد'), w('new_memorization', 1, null, null, ' انتبه ')] });
    expect(r.notes).toBe('جيد، انتبه');
    expect(reportRows([{ name: 'يوسف', attendance: null, work: [] }, { name: 'أحمد', attendance: null, work: [] }]).map((x) => x.name)).toEqual(['يوسف', 'أحمد']);
  });

  it('«لم يحفظ» و«لم يراجع» (D185): نص الخلية والعلامة الحمراء، والعمل المسجَّل يغلب', () => {
    const r = reportRow({ name: 'س', attendance: { status: 'present', note: null, missed: ['new_memorization', 'review'] }, work: [] });
    expect([r.memorized, r.review, r.missedNew, r.missedReview, r.missing]).toEqual(['لم يحفظ', 'لم يراجع', true, true, false]);
    const w = reportRow({
      name: 'س',
      attendance: { status: 'present', note: null, missed: ['review'] },
      work: [{ kind: 'review', quarters: 4, note: null, start_idx: null, end_idx: null }],
    });
    expect([w.review, w.missedReview, w.missedNew]).toEqual(['صفحة', false, false]);
  });

  it('formats the gregorian day and caption', () => {
    expect(reportDate('2026-11-26')).toEqual({ weekday: 'الخميس', date: '26/11/2026' });
    expect(reportCaption('حلقة الفجر', '2026-11-26')).toBe('تقرير الحلقة اليومي: حلقة الفجر، يوم الخميس 26/11/2026');
    expect(reportCaption(circleLabel('دورة القراءة العربية', 'التاسع أ'), '2026-11-26')).toBe('تقرير الحلقة اليومي: دورة القراءة العربية - التاسع أ، يوم الخميس 26/11/2026');
  });
});
