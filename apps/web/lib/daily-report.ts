// صورة «تقرير الحلقة اليومي» (D180، spec/74): من بيانات صفحة اليوم إلى صفوف الجدول.
// دالة نقية يختبرها daily-report.test.ts، ومثيلها في التطبيق apps/mobile/lib/core/daily_report.dart بالحالات نفسها.
// في السطر العربي: النطاق «من … إلى …» لا بشرطة (الشرطة تنقلب)، والتاريخ بشُرَط مائلة.
import { MISSED } from './guardian-message';
import { formatQuarters } from './quarters';
import { positionOf } from './quran';

export interface ReportWork {
  kind: string;
  quarters: number;
  note: string | null;
  start_idx: number | null;
  end_idx: number | null;
}

export interface ReportStudent {
  name: string;
  /** missed: «لم يحفظ» و«لم يراجع» لطالب حاضر (D185) */
  attendance: { status: string; note: string | null; missed?: string[]; activity?: string | null } | null;
  work: ReportWork[];
  /** طريقة قياس برنامج الطالب (D128): الكتاب والصفحات تُعرض صفحاتٍ لا آيات */
  measure?: 'quran' | 'book' | 'pages' | null;
}

export interface ReportRow {
  name: string;
  /** الحفظ المنجز (أو «غائب» و«معذور» و«لم يُسجَّل») */
  memorized: string;
  review: string;
  assignment: string;
  notes: string;
  /** لا يُسجَّل له شيء بعد: يُعرض باهتاً لينتبه المعلم */
  missing: boolean;
  /** في الدورة: الحضور بدل أعمدة الحفظ */
  attendance: string;
  /** «لم يحفظ» / «لم يراجع» (D185): الخلية بالأحمر في الصورة */
  missedNew: boolean;
  missedReview: boolean;
}

const ATTENDANCE: Record<string, string> = { present: 'حاضر', late: 'متأخر', absent: 'غائب', excused: 'معذور' };
const PREFIX: Record<string, string> = { new_memorization: '', tathbeet: 'تثبيت: ', reading: 'قراءة: ' };
const MEMORIZED_ORDER = ['new_memorization', 'tathbeet', 'reading'];

/** «الكهف من 1 إلى 15» أو «من الفاتحة 7 إلى البقرة 5» أو «الكهف 10» */
export function ayahRange(start: number | null, end: number | null): string | null {
  if (start == null || end == null) return null;
  const a = positionOf(start);
  const b = positionOf(end);
  if (!a || !b) return null;
  if (a.surah.number === b.surah.number) return a.ayah === b.ayah ? `${a.surah.name} ${a.ayah}` : `${a.surah.name} من ${a.ayah} إلى ${b.ayah}`;
  return `من ${a.surah.name} ${a.ayah} إلى ${b.surah.name} ${b.ayah}`;
}

/** خلية عمل واحد: النطاق إن سُجّل، وإلا المقدار */
export function workText(w: ReportWork, measure?: ReportStudent['measure']): string {
  if (w.kind === 'reading' && measure && measure !== 'quran' && w.start_idx != null && w.end_idx != null) {
    return w.start_idx === w.end_idx ? `صفحة ${w.start_idx}` : `من صفحة ${w.start_idx} إلى ${w.end_idx}`;
  }
  return ayahRange(w.start_idx, w.end_idx) ?? formatQuarters(w.quarters);
}

const join = (xs: string[]) => xs.filter(Boolean).join('، ');

export function reportRow(s: ReportStudent): ReportRow {
  const status = s.attendance?.status ?? null;
  const attendance = status ? ATTENDANCE[status] ?? '' : '';
  const notes = [...new Set([...s.work.map((w) => w.note), s.attendance?.note].map((n) => n?.trim()).filter((n): n is string => !!n))];
  if (status === 'late') notes.unshift('متأخر');
  const base = { name: s.name, attendance: attendance || 'لم يُسجَّل', notes: join(notes), missedNew: false, missedReview: false };
  if (status === 'absent' || status === 'excused') return { ...base, memorized: attendance, review: '', assignment: '', missing: false };
  // D246: يوم نشاط: حاضر، والنشاط بدل الحفظ والمراجعة
  if (s.attendance?.activity) return { ...base, attendance: 'حاضر (نشاط)', memorized: `نشاط: ${s.attendance.activity}`, review: '', assignment: '', missing: false };

  const of = (kinds: string[]) =>
    join(
      s.work
        .filter((w) => kinds.includes(w.kind))
        .sort((a, b) => kinds.indexOf(a.kind) - kinds.indexOf(b.kind))
        .map((w) => (PREFIX[w.kind] ?? '') + workText(w, s.measure)),
    );
  const done = of(MEMORIZED_ORDER);
  const rev = of(['review']);
  const assignment = of(['new_assignment']);
  // D185: «لم يحفظ» و«لم يراجع» حين لا عمل من نوعه
  const missedNew = !done && !!s.attendance?.missed?.includes('new_memorization');
  const missedReview = !rev && !!s.attendance?.missed?.includes('review');
  const memorized = missedNew ? MISSED.new_memorization : done;
  const review = missedReview ? MISSED.review : rev;
  const missing = !status || (!memorized && !review && !assignment && !notes.length);
  return { ...base, memorized: missing && !memorized ? 'لم يُسجَّل' : memorized, review, assignment, missing, missedNew, missedReview };
}

/** الصفوف بترتيب الطلاب في بيانات اليوم (مرتبة بالاسم في القاعدة)، فلا يختلف الويب والتطبيق في ترتيب الهمزات */
export function reportRows(students: ReportStudent[]): ReportRow[] {
  return students.map(reportRow);
}

/** اليوم والتاريخ الميلادي: «الأربعاء» و«26/11/2026» (يوم المركز YYYY-MM-DD بـUTC) */
export function reportDate(iso: string): { weekday: string; date: string } {
  const d = new Date(`${iso.slice(0, 10)}T12:00:00Z`);
  const weekday = d.toLocaleDateString('ar-EG', { weekday: 'long', timeZone: 'UTC' });
  const [y, m, day] = iso.slice(0, 10).split('-');
  return { weekday, date: `${day}/${m}/${y}` };
}

/** نص الرسالة المرافقة للصورة عند المشاركة */
export function reportCaption(circle: string, iso: string, week = false): string {
  const { weekday, date } = reportDate(iso);
  if (week) return `تقرير الدورة الأسبوعي: ${circle}، الأسبوع المنتهي ${weekday} ${date}`;
  return `تقرير الحلقة اليومي: ${circle}، يوم ${weekday} ${date}`;
}
