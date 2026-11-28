// D196 (spec/83): نسخة Excel مما سيُحذف قبل الحذف النهائي: ورقة لكل بند بكل أعمدة سجلاته وأسماء الطلاب والحلقات،
// بهوية الأكاديمية (عنوان كحلي، ورأس ذهبي بنص كحلي، وتظليل كحلي فاتح متناوب، وحدود كحلية رفيعة، وxlsx-polish).
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { STUDENT_PROGRAM_SHORT } from '@/lib/labels';
import { PURGE_KIND_AR, type PurgeKind, type PurgeParams } from '@/lib/purge';
import { formatAyah } from './circle-export';
import { polishWorkbook } from './xlsx-polish';

type Row = Record<string, unknown>;
export type PurgeRows = Partial<Record<PurgeKind, Row[]>> & { token?: string };

const DASH = '—';
const ATT: Record<string, string> = { present: 'حاضر', absent: 'غائب', late: 'متأخر', excused: 'معذور' };
const WORK: Record<string, string> = { new_memorization: 'حفظ جديد', review: 'مراجعة', new_assignment: 'واجب', reading: 'قراءة', tathbeet: 'تثبيت' };
const ENR: Record<string, string> = { active: 'نشط', ended: 'منتهٍ', transferred: 'منقول' };
const SRC: Record<string, string> = { self: 'إقرار المعلم', correction: 'تصحيح إداري' };

/** 2026-10-05 ← 2026/10/05 (لا ينقلب في سطر عربي) */
const day = (v: unknown) => (typeof v === 'string' && v ? v.slice(0, 10).replace(/-/g, '/') : DASH);
/** الوقت «2026/10/05 16:00» */
const stamp = (v: unknown) => (typeof v === 'string' && v ? `${day(v)} ${v.slice(11, 16)}` : DASH);
const str = (v: unknown) => (v === null || v === undefined || v === '' ? DASH : String(v));
const map = (m: Record<string, string>, v: unknown) => (typeof v === 'string' ? (m[v] ?? v) : DASH);

const SHEETS: Record<PurgeKind, { headers: string[]; cells: (r: Row) => (string | number)[] }> = {
  student_attendance: {
    headers: ['التاريخ', 'الطالب', 'الحلقة', 'المركز', 'الحالة', 'الملاحظة', 'أدخله', 'وقت الإدخال'],
    cells: (r) => [day(r.date), str(r.student), str(r.circle), str(r.center), map(ATT, r.status), str(r.note), str(r.entered_by), stamp(r.entered_at)],
  },
  teacher_attendance: {
    headers: ['التاريخ', 'المعلم', 'المركز', 'الحالة', 'المصدر', 'سبب التصحيح', 'وقت الإدخال'],
    cells: (r) => [day(r.date), str(r.teacher), str(r.center), map(ATT, r.status), map(SRC, r.source), str(r.reason), stamp(r.entered_at)],
  },
  student_work: {
    headers: ['التاريخ', 'الطالب', 'الحلقة', 'المركز', 'النوع', 'البرنامج', 'الأرباع', 'من', 'إلى', 'المعلم', 'ملغى', 'الملاحظة', 'وقت الإدخال'],
    cells: (r) => [
      day(r.date), str(r.student), str(r.circle), str(r.center), map(WORK, r.kind),
      typeof r.program === 'string' ? (STUDENT_PROGRAM_SHORT[r.program] ?? r.program) : DASH,
      typeof r.quarters === 'number' ? r.quarters : DASH,
      formatAyah(r.start_idx as number | null), formatAyah(r.end_idx as number | null),
      str(r.teacher), r.voided ? 'نعم' : 'لا', str(r.note), stamp(r.entered_at),
    ],
  },
  enrollments: {
    headers: ['الطالب', 'الحلقة', 'المركز', 'تاريخ البداية', 'تاريخ النهاية', 'الحالة', 'البرنامج'],
    cells: (r) => [
      str(r.student), str(r.circle), str(r.center), day(r.start_date), day(r.end_date), map(ENR, r.status),
      typeof r.program === 'string' ? (STUDENT_PROGRAM_SHORT[r.program] ?? r.program) : DASH,
    ],
  },
};

export function purgeSheetCells(kind: PurgeKind, rows: Row[]): (string | number)[][] {
  return rows.map((r, i) => [i + 1, ...SHEETS[kind].cells(r)]);
}

export function buildPurgeWorkbook(p: PurgeParams, data: PurgeRows, scope: { center?: string | null; circle?: string | null; at: string }): ExcelJS.Workbook {
  const navy = { argb: argb(BRAND.navy) };
  const edge = { style: 'thin' as const, color: navy };
  const border: Partial<ExcelJS.Borders> = { top: edge, left: edge, bottom: edge, right: edge };
  const center: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', readingOrder: 'rtl' };
  const label = (t: string) => ({ text: t, font: { bold: true, color: { argb: argb(BRAND.goldText) } } });
  const value = (t: string) => ({ text: t, font: { bold: true, color: navy } });

  const wb = new ExcelJS.Workbook();
  for (const kind of p.kinds) {
    const sheet = SHEETS[kind];
    const rows = data[kind] ?? [];
    const headers = ['م', ...sheet.headers];
    const last = String.fromCharCode(64 + headers.length);
    const ws = wb.addWorksheet(PURGE_KIND_AR[kind].label.slice(0, 31), {
      views: [{ rightToLeft: true }],
      pageSetup: { paperSize: 9, orientation: 'landscape', fitToPage: true, fitToWidth: 1, fitToHeight: 0 },
    });
    ws.mergeCells(`A1:${last}1`);
    const title = ws.getCell('A1');
    title.value = `نسخة قبل الحذف: ${PURGE_KIND_AR[kind].label}`;
    title.font = { bold: true, size: 16, color: navy };
    title.alignment = center;
    ws.getRow(1).height = 26;
    ws.mergeCells(`A2:${last}2`);
    const sub = ws.getCell('A2');
    sub.value = {
      richText: [
        label('المدة : '), value(`من ${day(p.from)} إلى ${day(p.to)}`),
        label('   المركز : '), value(scope.center ?? 'كل المراكز'),
        label('   الحلقة : '), value(scope.circle ?? 'كل الحلقات'),
        label('   عدد السجلات : '), value(String(rows.length)),
        label('   أُعدَّت : '), value(stamp(scope.at)),
      ],
    };
    sub.alignment = center;

    const head = ws.getRow(4);
    head.values = headers;
    head.eachCell((c) => {
      c.font = { bold: true, color: navy };
      c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
      c.alignment = center;
      c.border = border;
    });
    purgeSheetCells(kind, rows).forEach((vals, i) => {
      const row = ws.getRow(5 + i);
      row.values = vals;
      row.eachCell({ includeEmpty: true }, (c, col) => {
        if (col > headers.length) return;
        c.font = { color: navy };
        c.alignment = center;
        c.border = border;
        if (i % 2 === 1) c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
      });
    });
    ws.views = [{ rightToLeft: true, state: 'frozen', ySplit: 4 }];
  }
  return polishWorkbook(wb);
}
