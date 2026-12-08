// أسماء أعداد تقرير مزامنة الركيزة (D231)، للنموذج وسجل التشغيلات
export const COUNT_LABELS: Record<string, string> = {
  teachers: 'محفّظون في التصدير',
  teachers_linked: 'محفّظ رُبط بالجوال',
  teachers_review: 'محفّظ للمراجعة',
  sections: 'شعب',
  hifz_created: 'حلقة تحفيظ أُنشئت',
  hifz_updated: 'حلقة تحفيظ حُدّثت',
  courses_linked: 'شعبة رُبطت بدورة',
  courses_created: 'دورة أُنشئت',
  courses_review: 'شعبة للمراجعة',
  courses_renamed: 'دورة سُمّيت «قراءة عربية - <الشعبة>»',
  teachers_assigned: 'محفّظ عُيّن لحلقة',
  students: 'طلاب في التصدير',
  students_linked: 'طالب مربوط حُدّث',
  students_auto: 'طالب رُبط بالهوية',
  students_review: 'طالب للمراجعة',
  students_skipped: 'طالب متخطّى',
  students_updated: 'طالب تغيّرت بياناته',
  students_created: 'طالب جديد أُنشئ',
  enrolled: 'تسجيل جديد',
  ended: 'تسجيل انتهى (نقل/انسحاب/فصل)',
  students_deleted: 'طالب محذوف في الركيزة',
  students_merged: 'طالب مدموج في الركيزة',
  attendance: 'سجلات حضور',
  attendance_written: 'يوم حضور كُتب',
  attendance_unchanged: 'يوم بلا تغيير',
  attendance_deleted: 'يوم حُذف',
  attendance_unlinked: 'يوم لطالب أو شعبة غير مربوطة',
  attendance_hifz: 'يوم كُتب في حلقة التحفيظ',
  conflicts: 'تعارض (معدَّل في الطرفين)',
  new_conflicts: 'تعارض جديد',
  pending_reviews: 'ينتظر المراجعة',
  changes: 'أحداث في سجل التغييرات',
};

/** أيام الأسبوع للجدولة الأسبوعية (0 الأحد … 6 السبت، كما في القاعدة) */
export const DOW_LABELS = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'] as const;

/** أسماء حقول التعارض */
export const FIELD_LABELS: Record<string, string> = {
  full_name: 'الاسم',
  birth_date: 'تاريخ الميلاد',
  gender: 'الجنس',
  whatsapp: 'جوال الطالب',
  guardian_phone: 'جوال ولي الأمر',
  national_id: 'رقم الهوية (آخر 4)',
  name: 'اسم الحلقة',
  teacher: 'المحفّظ',
  attendance: 'الحضور',
};

// spec/110: أجزاء المزامنة وسياسات الحقول الشخصية
export type SyncPart = 'structure' | 'students_new' | 'enrollments' | 'profile' | 'attendance';
export type SyncParts = Record<SyncPart, boolean>;
export const PART_LABELS: Record<SyncPart, string> = {
  structure: 'المحفّظون والشعب',
  students_new: 'الطلاب الجدد',
  enrollments: 'التسجيل والنقل والفصل',
  profile: 'البيانات الشخصية',
  attendance: 'الحضور والغياب',
};
export const PARTS = Object.keys(PART_LABELS) as SyncPart[];
export const ALL_PARTS: SyncParts = { structure: true, students_new: true, enrollments: true, profile: true, attendance: true };
export const ATTENDANCE_ONLY: SyncParts = { structure: false, students_new: false, enrollments: false, profile: false, attendance: true };

export type FieldPolicy = 'off' | 'empty' | 'default' | 'always';
export const POLICY_LABELS: Record<FieldPolicy, string> = {
  off: 'لا يُحدَّث',
  empty: 'يملأ الفارغ فقط',
  default: 'من الركيزة ما لم يُعدَّل في سفراء',
  always: 'الركيزة دائماً (يكتب فوق سفراء)',
};
export const POLICY_FIELDS = ['full_name', 'birth_date', 'gender', 'whatsapp', 'guardian_phone', 'national_id'] as const;
