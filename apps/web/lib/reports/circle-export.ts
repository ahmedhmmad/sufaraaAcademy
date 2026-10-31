// تقرير الحلقة/الدورة الشهري (D80): البيانات من get_circle_month_export، وتحويلها إلى قيم العرض الموحدة
// التي يستعملها ملف Excel ونسخة PDF معاً (فلا يختلف المخرجان).
import { positionOf } from '@/lib/quran';

export interface CircleExportRow {
  student_id: string;
  name: string;
  birth_date: string | null;
  new_quarters: number;
  review_quarters: number;
  from_idx: number | null;
  to_idx: number | null;
  memorized_juz: number | null;
  completed_quran: boolean;
  attendance_days: number;
  absence_days: number;
  notes: string | null;
}

export interface CircleExport {
  period: string;
  period_end: string;
  circle: {
    id: string;
    name: string;
    type: 'hifz' | 'course';
    curriculum: string | null;
    start_date: string | null;
    location: string | null;
    schedule_note: string | null;
  };
  center: { id: string; name: string } | null;
  teacher: { id: string; name: string; whatsapp: string | null } | null;
  report: { id: string; status: string; approved_at: string | null } | null;
  time: string | null;
  working_days: number;
  teacher_absent_days: number | null;
  rows: CircleExportRow[];
}

const DASH = '—';

/** «تقرير شهر(10) 2026» كما في نموذج الأكاديمية */
export function reportTitle(period: string): string {
  const [y, m] = period.split('-');
  return `تقرير شهر(${Number(m)}) ${y}`;
}

/** 2026-10-05 ← 2026/10/05 */
export function formatDate(d: string | null | undefined): string {
  return d ? d.slice(0, 10).replace(/-/g, '/') : DASH;
}

/** موضع الآية «السورة رقم الآية»: الفاتحة 1 */
export function formatAyah(idx: number | null | undefined): string {
  if (idx == null) return DASH;
  const p = positionOf(idx);
  return p ? `${p.surah.name} ${p.ayah}` : DASH;
}

/** الأرباع إلى صفحات رقماً (للعمود الرقمي في Excel) */
export function quartersToPages(q: number): number {
  return q / 4;
}

/** الحفظ بالكامل: «القرآن كاملاً» أو «7 أجزاء» */
export function formatMemorized(row: Pick<CircleExportRow, 'memorized_juz' | 'completed_quran'>): string {
  if (row.completed_quran) return 'القرآن كاملاً';
  const n = row.memorized_juz;
  if (!n) return DASH;
  if (n === 1) return 'جزء واحد';
  if (n === 2) return 'جزءان';
  if (n <= 10) return `${n} أجزاء`;
  return `${n} جزءاً`;
}

export interface HeaderField {
  label: string;
  value: string;
}

/**
 * حقول الترويسة: عمودان (يمين ويسار) كما في النموذج.
 * التحفيظ: المحفظ، رقم الواتساب، وقت التحفيظ | أيام الغياب، عدد أيام الدوام، اسم المركز.
 * الدورة: المعلم، اسم الدورة، وقت الدورة | الكتاب المقرر، عدد أيام الدوام، اسم المركز، تاريخ بداية الدورة
 * (ورقم الواتساب ينزل إلى أسفل الصفحة: footerFields).
 */
export function headerFields(d: CircleExport): { right: HeaderField[]; left: HeaderField[] } {
  const teacher = d.teacher?.name ?? DASH;
  const time = d.time ?? DASH;
  const center = d.center?.name ?? DASH;
  const days = String(d.working_days);
  if (d.circle.type === 'course') {
    return {
      right: [
        { label: 'اسم المعلم/ـة', value: teacher },
        { label: 'اسم الدورة', value: d.circle.name },
        { label: 'وقت الدورة', value: time },
      ],
      left: [
        { label: 'الكتاب المقرر', value: d.circle.curriculum ?? DASH },
        { label: 'عدد أيام الدوام', value: days },
        { label: 'اسم المركز', value: center },
        { label: 'تاريخ بداية الدورة', value: formatDate(d.circle.start_date) },
      ],
    };
  }
  return {
    right: [
      { label: 'اسم المحفظ/ـة', value: teacher },
      { label: 'رقم الواتساب', value: d.teacher?.whatsapp ?? DASH },
      { label: 'وقت التحفيظ', value: time },
    ],
    left: [
      { label: 'أيام الغياب', value: d.teacher_absent_days == null ? DASH : String(d.teacher_absent_days) },
      { label: 'عدد أيام الدوام', value: days },
      { label: 'اسم المركز', value: center },
    ],
  };
}

/** ما ينزل أسفل الصفحة (الدورة: رقم واتساب المعلم) */
export function footerFields(d: CircleExport): HeaderField[] {
  return d.circle.type === 'course' ? [{ label: 'رقم الواتساب', value: d.teacher?.whatsapp ?? DASH }] : [];
}

/** صف التحفيظ بقيم العرض */
export function hifzCells(r: CircleExportRow) {
  return {
    name: r.name,
    from: formatAyah(r.from_idx),
    to: formatAyah(r.to_idx),
    pages: quartersToPages(r.new_quarters),
    review: quartersToPages(r.review_quarters),
    memorized: formatMemorized(r),
    attendance: r.attendance_days,
    notes: r.notes ?? '',
  };
}

/** صف الدورة بقيم العرض */
export function courseCells(r: CircleExportRow) {
  return { name: r.name, birth: formatDate(r.birth_date), attendance: r.attendance_days, absence: r.absence_days };
}

/** اسم الملف: تقرير-حلقة الفجر-2026-10 */
export function exportFileBase(d: CircleExport): string {
  return `تقرير-${d.circle.name}-${d.period.slice(0, 7)}`.replace(/[\\/:*?"<>|]+/g, '-');
}

/** ?m=2026-10 ← 2026-10-01 (أو null إن لم يكن صالحاً) */
export function monthParam(m: string | null | undefined): string | null {
  if (!m || !/^\d{4}-(0[1-9]|1[0-2])$/.test(m)) return null;
  return `${m}-01`;
}
