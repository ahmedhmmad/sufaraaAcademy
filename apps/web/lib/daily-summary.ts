// رسالة «الإنجاز اليومي» لجروب المركز (D153، spec/64 §3): شكل رسالتَي المالك، ومحتوى إجابته.
// الأرقام لاتينية (D151)، والتاريخ يوم المركز، و«طالب/طالبة» من جنس الحلقة، و«المحفظ/المحفظة» من جنس المعلم.

export interface DailySummary {
  date: string; // يوم المركز YYYY-MM-DD
  type: 'hifz' | 'course';
  circle: string;
  circleGender: 'm' | 'f' | 'mixed';
  center: string;
  teacher: string;
  teacherGender: string | null;
  enrolled: number;
  present: number;
  newQuarters: number;
  reviewQuarters: number;
  /** صفحات كتاب الدورة اليوم (D142) */
  readingQuarters: number;
  /** صفحات التثبيت اليوم (D247) */
  tathbeetQuarters?: number;
  activities: string[];
  honors: { title: string; count: number }[];
}

/** الصفحات من الأرباع بمنزلتين على الأكثر: 69، 2.5، 0.3 */
export const pagesOf = (quarters: number) => String(Math.round((quarters / 4) * 100) / 100);

const weekday = (iso: string) => new Date(`${iso}T12:00:00Z`).toLocaleDateString('ar-EG-u-nu-latn', { weekday: 'long', timeZone: 'UTC' });

export function dailySummaryText(s: DailySummary): string {
  const f = s.circleGender === 'f';
  const unit = f ? 'طالبة' : 'طالب';
  const enrolledLabel = f ? 'عدد المسجلات' : 'عدد المسجلين';
  const presentLabel = f ? 'عدد الحاضرات' : 'عدد الحاضرين';
  const [y, m, d] = s.date.split('-');
  const honors = s.honors.filter((h) => h.count > 0);

  if (s.type === 'course') {
    return [
      'السلام عليكم ورحمة الله وبركاته',
      'الإنجاز اليومي',
      s.center,
      `اليوم ${weekday(s.date)} ${Number(m)}/${Number(d)}`,
      s.circle,
      `${enrolledLabel}/${s.enrolled} ${unit}`,
      `${presentLabel}/${s.present} ${unit}`,
      ...(s.readingQuarters > 0 ? [`الصفحات المنجزة/${pagesOf(s.readingQuarters)} صفحة`] : []),
      ...(s.activities.length ? [`الأنشطة/${s.activities.join('، ')}`] : []),
      ...honors.map((h) => `التكريم/${h.count} ${unit} (${h.title})`),
      `${s.teacherGender === 'f' ? 'مدرسة الدورة' : 'مدرس الدورة'} / ${s.teacher}`,
      s.center,
    ].join('\n');
  }

  return [
    `✨ ${weekday(s.date)} || ${d}-${m}-${y}م`,
    `👑 ${s.circle} 👑`,
    `• ${enrolledLabel}: ${s.enrolled} ${unit}`,
    `• ${presentLabel}: ${s.present} ${unit}`,
    `• صفحات الحفظ: ${pagesOf(s.newQuarters)} صفحة`,
    // D247: كل صنف على حدة؛ القراءة العربية والتثبيت يظهران إن سُجّل منهما شيء اليوم
    ...(s.readingQuarters > 0 ? [`• صفحات القراءة العربية: ${pagesOf(s.readingQuarters)} صفحة`] : []),
    `• صفحات المراجعة: ${pagesOf(s.reviewQuarters)} صفحة`,
    ...((s.tathbeetQuarters ?? 0) > 0 ? [`• صفحات التثبيت: ${pagesOf(s.tathbeetQuarters ?? 0)} صفحة`] : []),
    ...(s.activities.length ? [`• الأنشطة: ${s.activities.join('، ')}`] : []),
    ...honors.map((h) => `• التكريم: ${h.count} ${unit} (${h.title})`),
    `*${s.teacherGender === 'f' ? 'المحفظة' : 'المحفظ'}: ${s.teacher}`,
    s.center,
    '✨✨✨✨✨✨✨✨✨',
  ].join('\n');
}
