import { describe, expect, it } from 'vitest';
import { attendanceRate, kindTables, METRICS, PAGE_MM, pendingSteps, recentWeeks, reportPages, rowProblem, siteMoved, toggleHidden, weekStartOf, type Fact, type Kind, type Metric, type WeeklyReport } from './weekly-admin';

const facts = (center: string, kind: Kind, v: Partial<Record<Metric, number>>, edited: Partial<Record<Metric, number>> = {}): Fact[] =>
  METRICS.map((metric) => ({ center_id: center, center, kind, metric, site: v[metric] ?? 0, edited: edited[metric] ?? null, site_at_edit: metric in edited ? v[metric] ?? 0 : null, note: null, by: null, at: null }));
const report = (p: Partial<WeeklyReport> = {}): WeeklyReport => ({
  id: 'r', week_start: '2026-12-19', week_end: '2026-12-25', summary: null, notes: null, works: [], next_steps: [], previous_steps: [], hidden: [], facts: [], facts_at: '2026-12-26T10:00:00Z',
  status: 'draft', version: 1, approved_at: null, approved_by: null, reopen_reason: null, can_approve: false, ...p,
});

describe('التقرير الإداري الأسبوعي (spec/127)', () => {
  it('الأسبوع من السبت إلى الجمعة', () => {
    expect(weekStartOf('2026-12-19')).toBe('2026-12-19');
    expect(weekStartOf('2026-12-25')).toBe('2026-12-19');
    expect(weekStartOf('2026-12-26')).toBe('2026-12-26');
    expect(recentWeeks('2027-01-01', 2)).toEqual(['2026-12-26', '2026-12-19']);
  });

  it('المجموع والنسبة من القيم النهائية، والمخفي مستثنى، والنوعان منفصلان', () => {
    const r = report({ hidden: ['hifz:ج'], facts: [...facts('أ', 'hifz', { present: 14, marks: 16 }, { present: 30, marks: 40 }), ...facts('ب', 'hifz', { present: 10, marks: 20 }), ...facts('ج', 'hifz', { present: 99, marks: 99 }), ...facts('أ', 'course', { present: 1, marks: 2 })] });
    const [hifz, course] = kindTables(r);
    expect(hifz!.total).toMatchObject({ present: 40, marks: 60 });
    expect(attendanceRate(hifz!.total)).toBe('67%');
    expect(course!.total.marks).toBe(2);
  });

  it('بلا تسجيل ليست 0%', () => {
    expect(attendanceRate({ present: 0, marks: 0 })).toBe('لا يوجد تسجيل');
    expect(attendanceRate({ present: 0, marks: 5 })).toBe('0%');
    expect(attendanceRate({ present: 999, marks: 1000 })).toBe('99%');
    expect(attendanceRate({ present: 5, marks: 5 })).toBe('100%');
  });

  it('القيم المتناقضة مرفوضة', () => {
    const v = { circles: 5, students: 10, recorded: 2, present: 3, marks: 4, reports_approved: 0, reports_draft: 0 };
    expect(rowProblem(v, 'hifz')).toBeNull();
    expect(rowProblem({ ...v, present: 5 }, 'hifz')).toContain('الحضور');
    expect(rowProblem({ ...v, recorded: 6 }, 'course')).toContain('الدورات');
    expect(rowProblem({ ...v, students: Number.NaN }, 'hifz')).toContain('أعداداً');
  });

  it('ينبّه إن تغيرت قيمة الموقع بعد التعديل فقط', () => {
    expect(siteMoved({ site: 3, edited: 9, site_at_edit: 2 })).toBe(true);
    expect(siteMoved({ site: 2, edited: 9, site_at_edit: 2 })).toBe(false);
    expect(siteMoved({ site: 3, edited: null, site_at_edit: null })).toBe(false);
  });

  it('الإخفاء والمتابعة السابقة', () => {
    expect(toggleHidden(['hifz'], 'hifz')).toEqual([]);
    expect(toggleHidden([], 'course')).toEqual(['course']);
    expect(pendingSteps([{ title: 'أ', owner: '', due: '' }, { title: 'ب', owner: '', due: '' }], [{ title: 'أ ' }]).map((s) => s.title)).toEqual(['ب']);
  });

  it('PDF: لا صفحة تتجاوز المساحة، ولا يضيع صف، والمجموع مرة واحدة، والعنوان لا يُترك آخر الصفحة', () => {
    const works = Array.from({ length: 40 }, (_, i) => ({ title: `عمل ${i}`, details: 'نص '.repeat((i * 37) % 300), status: 'done' as const }));
    const r = report({ summary: 'س'.repeat(2000), works, notes: 'ملاحظة\n'.repeat(200), facts: Array.from({ length: 30 }, (_, i) => facts(`م${i}`, 'hifz', { marks: 2 })).flat() });
    const pages = reportPages(r);
    pages.forEach((p, i) => {
      expect(p.reduce((n, b) => n + b.h, i ? 0 : 18)).toBeLessThanOrEqual(PAGE_MM);
      expect(p.at(-1)!.type).not.toBe('heading');
    });
    const all = pages.flat();
    expect(all.flatMap((b) => (b.type === 'works' ? b.rows.map((x) => x.n) : []))).toEqual(works.map((_, i) => i + 1));
    expect(all.flatMap((b) => (b.type === 'facts' ? b.rows : []))).toHaveLength(30);
    expect(all.filter((b) => b.type === 'facts' && b.total)).toHaveLength(1);
    expect(all.filter((b) => b.type === 'sign')).toHaveLength(1);
  });

  it('PDF: سطر «عدّلتها الإدارة» عند وجود تعديل ظاهر، والجدول المخفي لا يُطبع', () => {
    const f = facts('أ', 'hifz', { marks: 3 }, { marks: 4 });
    const notes = (r: WeeklyReport) => reportPages(r).flat().filter((b) => b.type === 'note').map((b) => (b.type === 'note' ? b.text : ''));
    expect(notes(report({ facts: f })).some((t) => t.startsWith('*'))).toBe(true);
    expect(notes(report({ facts: facts('أ', 'hifz', { marks: 3 }) })).some((t) => t.startsWith('*'))).toBe(false);
    expect(reportPages(report({ facts: f, hidden: ['hifz'] })).flat().some((b) => b.type === 'facts')).toBe(false);
  });
});
