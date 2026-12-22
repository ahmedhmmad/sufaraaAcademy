// نص ملخص تقدم الطالب لولي أمره بواتساب (D146، spec/59). نص واحد للمرسِل والاختبار.
// في السطر العربي: التاريخ بشُرَط مائلة، والآيات «من … إلى …» لا بشرطة (الشرطة تنقلب في سطر عربي).
import { weekStatusText } from './course-week';
import { formatQuarters } from './quarters';
import { positionOf } from './quran';

export interface GuardianPayload {
  student: string;
  gender: string | null;
  circle: string;
  circle_type: string;
  /** اسم المركز (D195) */
  center?: string | null;
  teacher: string | null;
  work_date: string;
  attendance: string | null;
  /** ملاحظة الحضور (الدورات) */
  attendance_note?: string | null;
  work: { kind: string; quarters: number; start_idx: number | null; end_idx: number | null; note: string | null; book: string | null }[];
  /** «لم يحفظ» و«لم يراجع» لطالب حاضر (D185) */
  missed?: string[];
  /** D246: نشاط اليوم بدل الحفظ والمراجعة */
  activity?: string | null;
  /** spec/115: أسبوع الدورة المنتهي بتاريخ الرسالة */
  week?: { start: string; end: string; days_present: number; days_absent: number; note: string | null; lessons: string | null; surah: string | null } | null;
  /** نوع الرسالة: يومية بعد الحفظ (D146)، أو شهرية من زر «إرسال لولي الأمر» (D157) */
  kind?: 'daily' | 'monthly';
  monthly?: GuardianMonthly;
}

export interface GuardianMonthly {
  current_juz: number | null;
  /** عدد الأجزاء المحفوظة من خريطة المصحف (D195) */
  memorized_juz?: number;
  total_new_quarters: number;
  month_new_quarters: number;
  month_review_quarters?: number;
  /** D247: قراءة الشهر (كتاب البرنامج أو الدورة) وتثبيته */
  month_reading_quarters?: number;
  month_tathbeet_quarters?: number;
  /** أيام حضوره من أيام انعقاد الحلقة المسجَّلة هذا الشهر (D195) */
  present_days?: number;
  recorded_days?: number;
  teacher_notes?: string | null;
  attendance: { present: number; late: number; absent: number; excused: number };
  plan_kind: string | null;
  plan_quarters: number | null;
  plan_done: number | null;
}

const KIND: Record<string, string> = {
  new_memorization: 'الحفظ الجديد',
  tathbeet: 'التثبيت',
  review: 'المراجعة',
  reading: 'القراءة',
};
const ORDER = ['new_memorization', 'tathbeet', 'review', 'reading'];
const ATTENDANCE: Record<string, string> = { present: 'حاضر', late: 'متأخر' };
/** D185: نص «لم يحفظ» و«لم يراجع» (مشترك مع صورة التقرير اليومي) */
export const MISSED: Record<'new_memorization' | 'review', string> = { new_memorization: 'لم يحفظ', review: 'لم يراجع' };

/** «من سورة البقرة آية 1 إلى آية 5» أو «من سورة البقرة آية 280 إلى سورة آل عمران آية 10» */
export function rangeText(start: number | null, end: number | null): string | null {
  if (start == null || end == null) return null;
  const a = positionOf(start);
  const b = positionOf(end);
  if (!a || !b) return null;
  if (a.surah.number === b.surah.number) {
    return a.ayah === b.ayah ? `سورة ${a.surah.name} آية ${a.ayah}` : `من سورة ${a.surah.name} آية ${a.ayah} إلى آية ${b.ayah}`;
  }
  return `من سورة ${a.surah.name} آية ${a.ayah} إلى سورة ${b.surah.name} آية ${b.ayah}`;
}

const PLAN_KIND: Record<string, string> = { new_memorization: 'حفظ', reading: 'قراءة', tathbeet: 'تثبيت' };
const ACADEMY = 'أكاديمية سفراء القرآن';
/** «مركز النور / أكاديمية سفراء القرآن» (من دفتر المعلم)؛ بلا مركز: الأكاديمية وحدها */
const footer = (center: string | null | undefined) => (center ? `مركز ${center} / ${ACADEMY}` : ACADEMY);
const guardianLine = (p: GuardianPayload) => `ولي أمر ${p.gender === 'f' ? 'الطالبة' : 'الطالب'}: ${p.student}`;
const EMPTY = 'لا يوجد';

/** الرسالة الشهرية (D157، D195): «التقرير الشهري للطالب — بطاقة إنجاز الطالب» بمكوّنات دفتر المعلم. */
export function guardianMonthlyMessage(p: GuardianPayload): string {
  const m = p.monthly!;
  const month = new Date(`${p.work_date}T00:00:00Z`).toLocaleDateString('ar-EG-u-nu-latn', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const lines = [
    'التقرير الشهري للطالب',
    'بطاقة إنجاز الطالب',
    'السلام عليكم ورحمة الله وبركاته',
    guardianLine(p),
    `تقرير أداء الطالب خلال شهر ${month}`,
  ];
  if (p.circle_type !== 'course') {
    lines.push(`الجزء الحالي: ${m.current_juz ?? '—'}`);
    lines.push(`عدد الأجزاء المحفوظة: ${m.memorized_juz ?? 0}`);
    lines.push(`مجموع حفظ الشهر: ${formatQuarters(m.month_new_quarters)}`);
    lines.push(`مجموع مراجعة الشهر: ${formatQuarters(m.month_review_quarters ?? 0)}`);
    if ((m.month_tathbeet_quarters ?? 0) > 0) lines.push(`مجموع تثبيت الشهر: ${formatQuarters(m.month_tathbeet_quarters ?? 0)}`);
  }
  // D247: القراءة (القراءة العربية في التحفيظ، وكتاب الدورة) لا تُغفل
  if ((m.month_reading_quarters ?? 0) > 0) lines.push(`${p.circle_type === 'course' ? 'مجموع صفحات الشهر' : 'مجموع القراءة العربية للشهر'}: ${formatQuarters(m.month_reading_quarters ?? 0)}`);
  lines.push(`عدد أيام الحضور: ${m.recorded_days ? `${m.present_days ?? 0} من ${m.recorded_days}` : 'لم يُسجَّل بعد'}`);
  if (m.plan_quarters && m.plan_quarters > 0) {
    const done = Number(m.plan_done ?? 0);
    const pct = Math.round((done / m.plan_quarters) * 100);
    const kind = PLAN_KIND[m.plan_kind ?? 'new_memorization'] ?? 'حفظ';
    lines.push(`خطة الشهر (${kind}): ${formatQuarters(m.plan_quarters)}، أُنجز منها ${formatQuarters(done)} (${pct}%)`);
  }
  lines.push(`ملاحظات المعلم: ${m.teacher_notes?.trim() || EMPTY}`);
  if (p.teacher) lines.push(`المعلم: ${p.teacher}`);
  lines.push(footer(p.center));
  return lines.join('\n');
}

/** نص الرسالة بحسب نوعها */
export const guardianText = (p: GuardianPayload) =>
  p.kind === 'monthly' && p.monthly ? guardianMonthlyMessage(p) : p.week ? guardianWeekMessage(p) : guardianMessage(p);

/** رسالة أسبوع الدورة (spec/115): حضور الأسبوع والدروس المنجزة وسورة الدورة */
export function guardianWeekMessage(p: GuardianPayload): string {
  const w = p.week!;
  const day = (d: string) => d.replace(/-/g, '/');
  return [
    'التقرير الأسبوعي للطالب',
    'السلام عليكم ورحمة الله وبركاته',
    guardianLine(p),
    `الدورة: ${p.circle}`,
    `الأسبوع: من ${day(w.start)} إلى ${day(w.end)}`,
    `الحضور: ${weekStatusText(w) ?? EMPTY}`,
    `الدروس المنجزة: ${w.lessons?.replace(/\s*\n+\s*/g, '، ') || EMPTY}`,
    ...(w.surah ? [`سورة الدورة الحالية: ${w.surah}`] : []),
    `ملاحظات المعلم: ${w.note?.trim() || EMPTY}`,
    footer(p.center),
  ].join('\n');
}

/** الرسالة اليومية (D146، D195): «التقرير اليومي للطالب» — بلا سطر «تقرير الحلقة ليوم…» ولا اسم المعلم؛ اليوم والتاريخ في الذيل. */
export function guardianMessage(p: GuardianPayload): string {
  const d = new Date(`${p.work_date}T00:00:00Z`);
  const weekday = d.toLocaleDateString('ar-EG', { weekday: 'long', timeZone: 'UTC' });
  const date = p.work_date.replace(/-/g, '/');
  const work = [...p.work].filter((w) => w.kind !== 'new_assignment').sort((a, b) => ORDER.indexOf(a.kind) - ORDER.indexOf(b.kind));
  const text = (w: GuardianPayload['work'][number]) => {
    const amount = formatQuarters(w.quarters);
    const range = rangeText(w.start_idx, w.end_idx);
    return w.kind === 'reading' && w.book ? `${w.book}: ${amount}` : range ? `${range} (${amount})` : amount;
  };
  const of = (kind: string) => work.filter((w) => w.kind === kind).map(text).join('، ');
  const missed = (k: 'new_memorization' | 'review') => (p.missed?.includes(k) ? MISSED[k] : '');
  const assignment = p.work.filter((w) => w.kind === 'new_assignment').map((w) => (w.quarters || w.start_idx != null ? text(w) : '')).filter(Boolean).join('، ');
  const lines = [
    'التقرير اليومي للطالب',
    'السلام عليكم ورحمة الله وبركاته',
    guardianLine(p),
    'تقرير أداء الطالب اليومي',
    `الحضور: ${p.attendance && ATTENDANCE[p.attendance] ? ATTENDANCE[p.attendance] : EMPTY}`,
  ];
  if (p.activity) {
    lines.push(`النشاط: ${p.activity}`);
  } else if (p.circle_type !== 'course') {
    lines.push(`الحفظ المنجز: ${of('new_memorization') || missed('new_memorization') || EMPTY}`);
    lines.push(`المراجعة: ${of('review') || missed('review') || EMPTY}`);
    lines.push(`الواجب: ${assignment || EMPTY}`);
  }
  for (const k of ['tathbeet', 'reading']) {
    const v = of(k);
    if (v) lines.push(`${KIND[k]}: ${v}`);
  }
  const notes = [...new Set([...p.work.map((w) => w.note), p.attendance_note].map((n) => n?.trim()).filter((n): n is string => !!n))];
  lines.push(`ملاحظات المعلم: ${notes.join('، ') || EMPTY}`);
  lines.push(footer(p.center));
  lines.push(`${weekday} ${date}`);
  return lines.join('\n');
}
