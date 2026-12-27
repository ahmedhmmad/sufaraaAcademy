import { describe, expect, it } from 'vitest';
import ExcelJS from 'exceljs';
import { argb, BRAND } from '@/lib/brand';
import { buildAdminReportWorkbook } from './admin-report-xlsx';
import { attendanceRate, draftLoss, isLandscape, kindTables, LAND_MM, metricLabel, METRICS, PAGE_MM, paperTitle, pendingSteps, pendingWorks, periodEnd, recentPeriods, recentWeeks, reportFileBase, reportPages, reportTitle, rowProblem, siteMoved, statusLabel, toggleHidden, weekStartOf, type Fact, type Kind, type Metric, type Values, type WeeklyReport } from './weekly-admin';

const facts = (center: string, kind: Kind, v: Partial<Record<Metric, number>>, edited: Partial<Record<Metric, number>> = {}): Fact[] =>
  METRICS.map((metric) => ({ center_id: center, center, kind, metric, site: v[metric] ?? 0, edited: edited[metric] ?? null, site_at_edit: metric in edited ? v[metric] ?? 0 : null, note: null, by: null, at: null }));
const report = (p: Partial<WeeklyReport> = {}): WeeklyReport => ({
  id: 'r', period_type: 'week', scope: 'both', source_works: [], records_from: null, week_start: '2026-12-19', week_end: '2026-12-25', summary: null, notes: null, works: [], next_steps: [], previous_steps: [], hidden: [], facts: [], facts_at: '2026-12-26T10:00:00Z',
  status: 'draft', version: 1, approved_at: null, approved_by: null, reopen_reason: null, can_approve: false, printed_at: null, printed_by: null, printed_stale: false, can_delete: false, edits: 0, ...p,
});

describe('التقرير الإداري الأسبوعي (spec/127)', () => {
  it('الأسبوع من السبت إلى الجمعة', () => {
    expect(weekStartOf('2026-12-19')).toBe('2026-12-19');
    expect(weekStartOf('2026-12-25')).toBe('2026-12-19');
    expect(weekStartOf('2026-12-26')).toBe('2026-12-26');
    expect(recentWeeks('2027-01-01', 2)).toEqual(['2026-12-26', '2026-12-19']);
  });

  it('ما طبعه مدير القسم «بانتظار الاعتماد»، وتزول العبارة بالاعتماد (spec/129)', () => {
    const printed = { scope: 'hifz' as const, printed_at: '2026-12-26T10:00:00Z' };
    expect(paperTitle(report())).toBe('التقرير الإداري الأسبوعي (مسودة)');
    expect(paperTitle(report(printed))).toBe('التقرير الإداري الأسبوعي: حلقات التحفيظ (بانتظار الاعتماد)');
    expect(paperTitle(report({ ...printed, status: 'approved' }))).toBe('التقرير الإداري الأسبوعي: حلقات التحفيظ');
    expect(statusLabel(report({ ...printed, status: 'approved' }))).toBe('معتمد');
  });

  it('تنبيه حذف المسودة يذكر ما سيُمحى فعلاً (D293)', () => {
    expect(draftLoss({ works: 0, edits: 0 })).toBe('سيُحذف نهائياً كل ما كُتب في المسودة، ولا يمكن التراجع.');
    expect(draftLoss({ works: 3, edits: 2 })).toBe('سيُحذف نهائياً كل ما كُتب في المسودة، ومنه الأعمال المكتوبة (3) والأرقام المعدّلة يدوياً (2)، ولا يمكن التراجع.');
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
    const v = { circles: 5, students: 10, recorded: 2, present: 3, marks: 4, reports_approved: 0, reports_draft: 0 } as Values;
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

  it('PDF: 7 مراكز تحفيظ و3 دورات بلا أعمال في ورقة واحدة (بلاغ المالك 2026-12-26)', () => {
    const f = [...Array.from({ length: 7 }, (_, i) => facts(`م${i}`, 'hifz', {})), ...Array.from({ length: 3 }, (_, i) => facts(`م${i}`, 'course', {}))].flat();
    expect(reportPages(report({ facts: f }))).toHaveLength(1);
  });

  it('PDF: الورقة الأخيرة لا تحمل المصدر والتوقيع وحدهما، ولا يضيع صف', () => {
    for (let h = 0; h <= 24; h++) for (let c = 0; c <= 6; c += 3) for (let w = 0; w <= 12; w += 4) for (const notes of [null, 'ملاحظة '.repeat(60)]) {
      const r = report({ notes, works: Array.from({ length: w }, (_, i) => ({ title: `عمل ${i}`, details: 'نص '.repeat((i * 37) % 200), status: 'done' as const })),
        facts: [...Array.from({ length: h }, (_, i) => facts(`م${i}`, 'hifz', {})), ...Array.from({ length: c }, (_, i) => facts(`م${i}`, 'course', {}))].flat() });
      const pages = reportPages(r);
      const at = `h=${h} c=${c} w=${w}`;
      if (pages.length > 1) expect(pages.at(-1)!.some((b) => b.type !== 'note' && b.type !== 'sign'), at).toBe(true);
      pages.forEach((p, i) => {
        expect(p.reduce((n, b) => n + b.h, i ? 0 : 18), at).toBeLessThanOrEqual(PAGE_MM + 0.001);
        expect(p.at(-1)?.type, at).not.toBe('heading');
      });
      const all = pages.flat();
      expect(all.flatMap((b) => (b.type === 'works' ? b.rows.map((x) => x.n) : [])), at).toEqual(Array.from({ length: w }, (_, i) => i + 1));
      expect(all.reduce((n, b) => n + (b.type === 'facts' ? b.rows.length : 0), 0), at).toBe(h + c);
      expect(all.filter((b) => b.type === 'facts' && b.total), at).toHaveLength((h ? 1 : 0) + (c ? 1 : 0));
      expect(all.at(-1)!.type, at).toBe('sign');
    }
  });

  it('PDF: سطر «عدّلتها الإدارة» عند وجود تعديل ظاهر، والجدول المخفي لا يُطبع', () => {
    const f = facts('أ', 'hifz', { marks: 3 }, { marks: 4 });
    const notes = (r: WeeklyReport) => reportPages(r).flat().filter((b) => b.type === 'note').map((b) => (b.type === 'note' ? b.text : ''));
    expect(notes(report({ facts: f })).some((t) => t.startsWith('*'))).toBe(true);
    expect(notes(report({ facts: facts('أ', 'hifz', { marks: 3 }) })).some((t) => t.startsWith('*'))).toBe(false);
    expect(reportPages(report({ facts: f, hidden: ['hifz'] })).flat().some((b) => b.type === 'facts')).toBe(false);
  });

  // spec/128
  const TYPES = ['reading', 'qualifying', 'advanced', 'tafsir', 'sanad_prep', 'sanad', 'other'] as const;
  const manual = ['sard_events', 'sard_students'];
  /** أرقام شهر أو سنة كما ترجعها القاعدة */
  const big = (center: string, kind: Kind, v: Partial<Record<Metric, number>> = {}, edited: Partial<Record<Metric, number>> = {}): Fact[] =>
    (kind === 'hifz' ? [...METRICS, 'sard_events', 'sard_students', 'other_events'] : [...METRICS.filter((m) => m !== 'circles'), 'other_events', ...TYPES.flatMap((t) => [`c_${t}`, `g_${t}`])] as string[])
      .map((m) => m as Metric).map((metric) => ({ ...facts(center, kind, v, edited)[0]!, metric, site: manual.includes(metric) ? null : v[metric] ?? 0, edited: edited[metric] ?? null, site_at_edit: null }));
  const year = (p: Partial<WeeklyReport> = {}) => report({ period_type: 'year', week_start: '2026-01-01', week_end: '2026-12-31', records_from: '2026-10-28', ...p });

  it('الفترات: الشهر والسنة وعناوينها واسم الملف', () => {
    expect(recentPeriods('month', '2027-01-15', 3)).toEqual(['2027-01-01', '2026-12-01', '2026-11-01']);
    expect(recentPeriods('year', '2027-01-15', 2)).toEqual(['2027-01-01', '2026-01-01']);
    expect(['2028-02-01', '2026-12-01'].map((d) => periodEnd('month', d))).toEqual(['2028-02-29', '2026-12-31']);
    expect(periodEnd('year', '2026-01-01')).toBe('2026-12-31');
    expect(reportTitle({ period_type: 'month', scope: 'hifz' })).toBe('التقرير الإداري الشهري: حلقات التحفيظ');
    expect(reportTitle({ period_type: 'week', scope: 'both' })).toBe('التقرير الإداري الأسبوعي');
    expect(reportFileBase({ period_type: 'year', scope: 'course', week_start: '2026-01-01' })).toBe('التقرير الإداري السنوي الدورات 2026');
  });

  it('السنوي: عدد الدورات مجموع أنواعها، والفارغ «—» لا صفر', () => {
    const [hifz, course] = kindTables(year({ facts: [...big('أ', 'hifz', { circles: 3 }, { sard_events: 2 }), ...big('ب', 'hifz'), ...big('أ', 'course', { c_reading: 5, c_other: 2, g_reading: 11 }, { c_reading: 6 })] }));
    expect(course!.rows[0]!.values.circles).toBe(8);
    expect(course!.views.map((v) => v.key)).toEqual(['types', 'attendance']);
    expect(course!.views.map((v) => v.metrics.includes('students'))).toEqual([true, false]);
    expect(metricLabel('students', 'course', 'month')).toBe('عدد الطلاب الملتحقين\nبالدورات خلال الشهر');
    expect([metricLabel('students', 'course'), metricLabel('students', 'hifz', 'year')]).toEqual(['الطلاب\nالمنضمون', 'الطلاب\nالملتحقون']);
    expect(course!.views[0]!.computed.map((c) => c.get(course!.total))).toEqual(['8', '11']);
    expect(hifz!.rows[1]!.values.sard_events).toBeNull();
    expect([hifz!.total.sard_events, hifz!.total.sard_students]).toEqual([2, null]);
    const v = course!.rows[0]!.values;
    expect(rowProblem({ ...v, recorded: 8 }, 'course', ['recorded'])).toBeNull();
    expect(rowProblem({ ...v, recorded: 8, c_other: 1 }, 'course', ['c_other'])).toContain('الدورات');
    expect(rowProblem(hifz!.rows[1]!.values, 'hifz', ['sard_events'], ['sard_events'])).toBeNull();
    expect(rowProblem(hifz!.rows[1]!.values, 'hifz', ['sard_events'])).toContain('أعداداً');
  });

  it('نقل الأعمال: لا يكرر ما نُقل ولا المتطابق', () => {
    const w = (title: string, details = '') => ({ title, details, status: 'done' as const, period_type: 'week' as const, scope: 'both' as const, start: '2026-12-05', end: '2026-12-11' });
    expect(pendingWorks([w('أ'), w('ب', 'س'), w('أ'), w('ج')], [{ title: 'ج ', details: '', status: 'ongoing' }]).map((x) => x.title)).toEqual(['أ', 'ب']);
  });

  it('PDF السنوي: الدورات في صفحة عرضية وحدها، ولا تجاوز، ولا يضيع صف، والسطور الموضّحة', () => {
    for (const n of [1, 8, 9, 14, 30]) for (const hidden of [[], ['course-attendance'], ['hifz'], ['hifz', 'course-attendance']]) for (const works of [0, 6]) {
      const r = year({ hidden, works: Array.from({ length: works }, (_, i) => ({ title: `عمل ${i}`, details: 'نص '.repeat(60), status: 'done' as const })),
        facts: [...Array.from({ length: n }, (_, i) => big(`م${i}`, 'hifz')), ...Array.from({ length: n }, (_, i) => big(`م${i}`, 'course'))].flat() });
      const pages = reportPages(r);
      const at = `n=${n} hidden=${hidden} works=${works}`;
      pages.forEach((p, i) => {
        expect(p.reduce((a, b) => a + b.h, i ? 0 : 18), at).toBeLessThanOrEqual((isLandscape(p) ? LAND_MM : PAGE_MM) + 0.001);
        if (isLandscape(p)) expect(p.every((b) => ['heading', 'note', 'sign'].includes(b.type) || (b.type === 'facts' && b.view.key === 'types')), at).toBe(true);
      });
      if (pages.length > 1) expect(pages.at(-1)!.some((b) => b.type !== 'note' && b.type !== 'sign'), at).toBe(true);
      const all = pages.flat();
      expect(all.reduce((a, b) => a + (b.type === 'facts' && b.view.key === 'types' ? b.rows.length : 0), 0), at).toBe(n);
      expect(all.filter((b) => b.type === 'facts' && b.total), at).toHaveLength(4 - (hidden.includes('hifz') ? 2 : 0) - (hidden.includes('course-attendance') ? 1 : 0));
    }
    const notes = (r: WeeklyReport) => reportPages(r).flat().flatMap((b) => (b.type === 'note' ? [b.text] : [])).join('\n');
    const text = notes(year({ facts: [...big('أ', 'hifz', {}, { sard_events: 2 }), ...big('أ', 'course')] }));
    for (const part of ['الأرقام حتى 26 ديسمبر 2026', 'تبدأ من أكتوبر 2026', 'إفادة المراكز', '«—»', 'الخريج']) expect(text).toContain(part);
    expect(text).not.toContain('* قيمة');
    expect(notes(year({ facts: big('أ', 'course', {}, { c_other: 1 }) }))).toContain('* قيمة');
  });

  it('Excel على النموذج: ورقة لكل جدول ظاهر، والقيم النهائية والمجموع', async () => {
    const r = year({ hidden: ['course-attendance', 'course:ج'], facts: [...big('أ', 'hifz', { circles: 3 }), ...big('أ', 'course', { students: 40, c_reading: 5, g_reading: 11 }, { c_reading: 6 }), ...big('ب', 'course', { c_reading: 1 }), ...big('ج', 'course', { c_reading: 100 })] });
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load((await buildAdminReportWorkbook(r).xlsx.writeBuffer()) as ArrayBuffer);
    expect(wb.worksheets.map((w) => w.name)).toEqual(['التحفيظ', 'السرد والفعاليات', 'الدورات']);
    const ws = wb.getWorksheet('الدورات')!;
    expect([ws.getCell('C4').value, ws.getCell('D4').value, ws.getCell('D5').value, ws.getCell('E5').value, ws.getCell('O5').value]).toEqual(['عدد الطلاب الملتحقين\nبالدورات خلال العام', 'القراءة\nالعربية', 'العدد', 'الخريجون', 'أتموا']);
    expect(JSON.stringify(ws.getSheetValues())).not.toMatch(/سرد/);
    expect(ws.getRow(6).values).toEqual([undefined, 1, 'أ', 40, 6, 11, ...Array(12).fill(0), 0, 6, 11]);
    expect([ws.getCell('B8').value, ws.getCell('C8').value, ws.getCell('D8').value, ws.getCell('S8').value]).toEqual(['المجموع', 40, 7, 7]);
    expect(wb.getWorksheet('السرد والفعاليات')!.getCell('C5').value).toBe('—');
    expect(ws.getCell('A4').fill).toMatchObject({ fgColor: { argb: argb(BRAND.gold) } });
  });
});
