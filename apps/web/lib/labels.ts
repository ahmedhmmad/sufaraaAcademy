// تسميات عربية مشتركة لواجهة الإدارة
export const STUDENT_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'gray' | 'navy' }> = {
  active: { label: 'نشط', tone: 'green' },
  suspended: { label: 'موقوف', tone: 'gold' },
  left: { label: 'غادر', tone: 'gray' },
  graduated: { label: 'متخرج', tone: 'navy' },
  expelled: { label: 'مفصول', tone: 'gray' },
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
  program_final: 'اختبار برنامج',
};

export const EXAM_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'gray' | 'navy' | 'red' }> = {
  pending_approval: { label: 'بانتظار اعتماد المشرف', tone: 'gold' },
  draft: { label: 'مسودة', tone: 'gray' },
  scheduled: { label: 'مجدول', tone: 'navy' },
  scoring: { label: 'قيد الرصد', tone: 'gold' },
  scored: { label: 'مرصود', tone: 'gold' },
  pending_department: { label: 'بانتظار مدير القسم', tone: 'gold' },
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

/** حالات الطلبية (الاحتياجات) */
export const REQUEST_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'red' | 'navy' | 'gray' }> = {
  draft: { label: 'مسودة', tone: 'gray' },
  in_review: { label: 'قيد الاعتماد', tone: 'navy' },
  returned: { label: 'أُعيدت للتعديل', tone: 'gold' },
  approved: { label: 'معتمدة', tone: 'green' },
  rejected: { label: 'مرفوضة', tone: 'red' },
  in_execution: { label: 'قيد التنفيذ', tone: 'gold' },
  done: { label: 'تم التنفيذ', tone: 'green' },
  closed: { label: 'مغلقة', tone: 'gray' },
  cancelled: { label: 'ملغاة', tone: 'gray' },
};

/** جمهور وثائق الأرشيف */
export const DOC_AUDIENCE: Record<string, string> = {
  management: 'الإدارة فقط',
  supervisors: 'الإدارة والمشرفون',
  all_staff: 'كل الطاقم',
};

export const DOC_CATEGORY: Record<string, string> = { minutes: 'محضر اجتماع', circular: 'تعميم', plan: 'خطة' };

/** أنواع الشهادات وحالاتها (المرحلة 8) */
export const CERT_KIND: Record<string, string> = { course_completion: 'إتمام دورة', khatm: 'ختم القرآن', juz_pass: 'اجتياز جزء', honor: 'تكريم', ijazah: 'إجازة', program_completion: 'إنهاء برنامج' };
export const CERT_STATUS: Record<string, { label: string; tone: 'gray' | 'gold' | 'green' | 'red' | 'navy' }> = {
  pending_center: { label: 'بانتظار اعتماد المركز', tone: 'gold' },
  pending_department: { label: 'بانتظار مدير القسم', tone: 'gold' },
  pending_signatures: { label: 'بانتظار موافقة الإدارة', tone: 'gold' },
  rendering: { label: 'جاهزة للإصدار', tone: 'navy' },
  issued: { label: 'صادرة', tone: 'green' },
  rejected: { label: 'مرفوضة', tone: 'red' },
  revoked: { label: 'ملغاة', tone: 'red' },
};

/** بيانات الطالب التعليمية (نموذج «بيانات الطلاب») */
export const CURRICULUM: Record<string, string> = { reading_arabic: 'قراءة عربية', tajweed_improvement: 'تحسين تلاوة', memorization: 'حفظ', consolidation: 'تثبيت' };
export const DELIVERY: Record<string, string> = { in_person: 'وجاهي', online: 'إلكتروني' };
export const AHKAM: Record<string, string> = { arabic_reading: 'قراءة عربية', qualifying: 'تأهيلية', advanced: 'عليا', sanad_qualification: 'تأهيل سند', sanad: 'سند', qiraat: 'قراءات' };

/** برنامج الطالب داخل الحلقة (D104) */
export const STUDENT_PROGRAM: Record<string, string> = { hifz: 'تحفيظ (يشمل المراجعة)', arabic_reading: 'قراءة عربية', tathbeet: 'تثبيت القرآن الكريم' };
export const STUDENT_PROGRAM_SHORT: Record<string, string> = { hifz: 'تحفيظ', arabic_reading: 'قراءة عربية', tathbeet: 'تثبيت' };
export const STUDENT_PROGRAM_KEYS = ['hifz', 'arabic_reading', 'tathbeet'] as const;
