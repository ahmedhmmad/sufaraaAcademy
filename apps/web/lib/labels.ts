// تسميات عربية مشتركة لواجهة الإدارة
export const STUDENT_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'gray' | 'navy' }> = {
  active: { label: 'نشط', tone: 'green' },
  suspended: { label: 'موقوف', tone: 'gold' },
  left: { label: 'غادر', tone: 'gray' },
  graduated: { label: 'متخرج', tone: 'navy' },
};

export const GUARDIAN_RELATION: Record<string, string> = { father: 'الأب', mother: 'الأم', other: 'ولي أمر' };
export const GENDER: Record<string, string> = { m: 'ذكر', f: 'أنثى' };

/** أيام الأسبوع بالترتيب العربي للعمل. القيمة = ISO (1 الإثنين ... 7 الأحد) */
export const WEEKDAYS_ORDERED: [number, string][] = [
  [6, 'السبت'],
  [7, 'الأحد'],
  [1, 'الإثنين'],
  [2, 'الثلاثاء'],
  [3, 'الأربعاء'],
  [4, 'الخميس'],
  [5, 'الجمعة'],
];
export const WEEKDAY_AR = Object.fromEntries(WEEKDAYS_ORDERED) as Record<number, string>;

export const EXAM_KIND_AR: Record<string, string> = {
  juz_test: 'اختبار جزء',
  monthly: 'اختبار شهري',
  recital: 'تسميع',
  khatm: 'ختمة',
  course_final: 'نهائي دورة',
  course_test: 'اختبار دورة',
};

export const EXAM_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'gray' | 'navy' | 'red' }> = {
  draft: { label: 'مسودة', tone: 'gray' },
  scheduled: { label: 'مجدول', tone: 'navy' },
  scoring: { label: 'قيد الرصد', tone: 'gold' },
  scored: { label: 'مرصود', tone: 'gold' },
  approved: { label: 'معتمد', tone: 'green' },
  reopened: { label: 'أُعيد فتحه', tone: 'red' },
  cancelled: { label: 'ملغى', tone: 'gray' },
};

/** طريقة انعقاد الحلقة/الدورة */
export const DELIVERY_MODE: Record<string, { label: string; tone: 'green' | 'navy' | 'gold' }> = {
  in_person: { label: 'وجاهي', tone: 'green' },
  online: { label: 'أونلاين', tone: 'navy' },
  hybrid: { label: 'وجاهي وأونلاين', tone: 'gold' },
};
