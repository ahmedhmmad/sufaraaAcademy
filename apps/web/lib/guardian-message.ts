// نص ملخص تقدم الطالب لولي أمره بواتساب (D146، spec/59). نص واحد للمرسِل والاختبار.
// في السطر العربي: التاريخ بشُرَط مائلة، والآيات «من … إلى …» لا بشرطة (الشرطة تنقلب في سطر عربي).
import { formatQuarters } from './quarters';
import { positionOf } from './quran';

export interface GuardianPayload {
  student: string;
  gender: string | null;
  circle: string;
  circle_type: string;
  teacher: string | null;
  work_date: string;
  attendance: string | null;
  /** ملاحظة الحضور (الدورات) */
  attendance_note?: string | null;
  work: { kind: string; quarters: number; start_idx: number | null; end_idx: number | null; note: string | null; book: string | null }[];
}

const KIND: Record<string, string> = {
  new_memorization: 'الحفظ الجديد',
  tathbeet: 'التثبيت',
  review: 'المراجعة',
  reading: 'القراءة',
};
const ORDER = ['new_memorization', 'tathbeet', 'review', 'reading'];
const ATTENDANCE: Record<string, string> = { present: 'حاضر', late: 'متأخر' };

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

export function guardianMessage(p: GuardianPayload): string {
  const d = new Date(`${p.work_date}T00:00:00Z`);
  const weekday = d.toLocaleDateString('ar-EG', { weekday: 'long', timeZone: 'UTC' });
  const date = p.work_date.replace(/-/g, '/');
  const lines = [
    'السلام عليكم ورحمة الله وبركاته',
    `ولي أمر ${p.gender === 'f' ? 'الطالبة' : 'الطالب'}: ${p.student}`,
    `تقرير ${p.circle} ليوم ${weekday} ${date}:`,
  ];
  if (p.attendance && ATTENDANCE[p.attendance]) lines.push(`• الحضور: ${ATTENDANCE[p.attendance]}`);
  const work = [...p.work].sort((a, b) => ORDER.indexOf(a.kind) - ORDER.indexOf(b.kind));
  for (const w of work) {
    const label = KIND[w.kind];
    if (!label) continue;
    const amount = formatQuarters(w.quarters);
    const range = rangeText(w.start_idx, w.end_idx);
    const what = w.kind === 'reading' && w.book ? `${w.book}: ${amount}` : range ? `${range} (${amount})` : amount;
    lines.push(`• ${label}: ${what}`);
  }
  const notes = [...new Set([...work.map((w) => w.note), p.attendance_note].map((n) => n?.trim()).filter((n): n is string => !!n))];
  for (const n of notes) lines.push(`• ملاحظة المعلم: ${n}`);
  lines.push(`${p.teacher ? `المعلم: ${p.teacher} — ` : ''}أكاديمية سفراء القرآن`);
  return lines.join('\n');
}
