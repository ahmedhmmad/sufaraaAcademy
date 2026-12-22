// spec/115: أسبوع الدورة. دوال نقية للشاشة والصورة والرسالة (بلا React، فتُستدعى من الخادم أيضاً).
import { normalizeArabic } from './arabic';
import { SURAHS, type Surah } from './quran';

/** حاضر = كل لقاءات الأسبوع، وغائب = لا لقاء، وجزئي = غاب عن بعضها */
export type WeekStatus = 'present' | 'partial' | 'absent';
export interface WeekMark {
  status: WeekStatus;
  /** ما غابه من اللقاءات (للجزئي وحده) */
  missed: number;
}
export interface WeekCounts {
  days_present: number;
  days_absent: number;
}

export function markOf(c: WeekCounts | null | undefined): WeekMark | null {
  if (!c || c.days_present + c.days_absent === 0) return null;
  if (!c.days_absent) return { status: 'present', missed: 0 };
  if (!c.days_present) return { status: 'absent', missed: 0 };
  return { status: 'partial', missed: c.days_absent };
}

/** عددا الحضور والغياب للحفظ؛ null إن لم يُحدَّد الطالب أو لم يعد الجزئي ممكناً بعدد اللقاءات */
export function countsOf(m: WeekMark | null | undefined, sessions: number): WeekCounts | null {
  if (!m || !Number.isInteger(sessions) || sessions < 1 || sessions > 7) return null;
  if (m.status === 'present') return { days_present: sessions, days_absent: 0 };
  if (m.status === 'absent') return { days_present: 0, days_absent: sessions };
  if (!Number.isInteger(m.missed) || m.missed < 1 || m.missed >= sessions) return null;
  return { days_present: sessions - m.missed, days_absent: m.missed };
}

/** «حاضر» أو «غائب» أو «جزئي (غاب 1 من 2)» */
export function weekStatusText(c: WeekCounts | null | undefined): string | null {
  const m = markOf(c);
  if (!m) return null;
  if (m.status === 'present') return 'حاضر';
  if (m.status === 'absent') return 'غائب';
  return `جزئي (غاب ${m.missed} من ${c!.days_present + c!.days_absent})`;
}

const key = (s: string) => normalizeArabic(s).replace(/^سوره? /, '');
const bare = (s: string) => s.replace(/^ال(?=\S)/, '');

/** إكمال اسم السورة: «الب» و«بق» ← البقرة. ما يبدأ بالمكتوب أولاً ثم ما يحتويه، بترتيب المصحف */
export function suggestSurahs(query: string, limit = 6): Surah[] {
  const q = key(query);
  if (!q) return [];
  const starts = SURAHS.filter((s) => key(s.name).startsWith(q) || bare(key(s.name)).startsWith(q));
  const has = SURAHS.filter((s) => !starts.includes(s) && key(s.name).includes(q));
  return [...starts, ...has].slice(0, limit);
}

/** السورة المكتوبة كاملة (بلا اعتبار للهمزات و«ال» و«سورة»)، أو null */
export function findSurah(text: string): Surah | null {
  const q = key(text);
  if (!q) return null;
  return SURAHS.find((s) => key(s.name) === q) ?? SURAHS.find((s) => bare(key(s.name)) === q) ?? null;
}
