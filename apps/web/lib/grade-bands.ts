// تقديرات القالب (grade_bands): حدود دنيا للدرجة من 100، ويلزم تقدير يبدأ من 0.
// مشتركة بين قوالب التقييم وقالب اختبار البرنامج (spec/107).
export interface GradeBand {
  min: number;
  label: string;
}

export const DEFAULT_BANDS: GradeBand[] = [
  { min: 90, label: 'ممتاز' },
  { min: 80, label: 'جيد جداً' },
  { min: 70, label: 'جيد' },
  { min: 60, label: 'مقبول' },
  { min: 0, label: 'راسب' },
];

const num = (v: unknown) => (typeof v === 'string' && v.trim() === '' ? Number.NaN : Number(v));

/** رسالة الخطأ الأولى، أو null إن كانت التقديرات ودرجة النجاح صحيحة */
export function gradeBandsError(bands: GradeBand[], passMark: number): string | null {
  const pm = num(passMark);
  if (Number.isNaN(pm) || pm < 0 || pm > 100) return 'درجة النجاح بين 0 و100';
  if (!bands.length) return 'أضف تقديراً واحداً على الأقل';
  const mins = bands.map((b) => num(b.min));
  if (mins.some((m) => Number.isNaN(m) || m < 0 || m > 100)) return 'الحد الأدنى لكل تقدير بين 0 و100';
  if (bands.some((b) => !b.label.trim())) return 'اكتب اسم كل تقدير';
  if (new Set(mins).size !== mins.length) return 'لا يتكرر الحد الأدنى لتقديرين';
  if (!mins.includes(0)) return 'يلزم تقدير يبدأ من 0';
  return null;
}

export function normalizeBands(bands: GradeBand[]): GradeBand[] {
  return bands.map((b) => ({ min: Number(b.min), label: b.label.trim() })).sort((a, b) => b.min - a.min);
}
