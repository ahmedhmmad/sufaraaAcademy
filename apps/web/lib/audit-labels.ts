// D197 (spec/84): تسميات «سجل التعديلات» بالعربية: الجداول المُدقَّقة، والأحداث المسمّاة، والحقول الشائعة، وعرض القيم.
// الاختبار audit-labels.test.ts يفشل إن رُكِّب trg_audit على جدول بلا تسمية هنا.

export const AUDIT_TABLES: Record<string, string> = {
  accounts: 'الحسابات المالية',
  activity_honorees: 'المكرَّمون في الأنشطة',
  activity_photos: 'صور الأنشطة',
  ai_settings: 'إعداد الذكاء الاصطناعي',
  app_settings: 'إعدادات النظام',
  archive_documents: 'وثائق الأرشيف',
  center_memberships: 'عضويات المراكز',
  center_programs: 'برامج المراكز',
  centers: 'المراكز',
  certificate_templates: 'قوالب الشهادات',
  certificates: 'الشهادات',
  certificate_versions: 'النسخ السابقة للشهادات',
  circle_activities: 'أنشطة الحلقات',
  circle_day_activities: 'نشاط الحلقة اليومي',
  circle_cancellations: 'إلغاء مواعيد الحلقات',
  circle_schedule_slots: 'مواعيد الحلقات',
  circle_teachers: 'معلمو الحلقات',
  circles: 'الحلقات والدورات',
  consents: 'الموافقات',
  course_assessments: 'تقييمات الدورات',
  course_committee_members: 'لجان الدورات',
  course_grades: 'درجات الدورات',
  weekly_attendance: 'الحضور الأسبوعي',
  wa_campaigns: 'رسالة واتساب',
  wa_templates: 'قالب واتساب',
  weekly_admin_reports: 'التقرير الإداري',
  weekly_admin_report_facts: 'أرقام التقرير الإداري',
  course_week_records: 'أسابيع الدورات',
  courses: 'الدورات',
  course_requests: 'طلبات الدورات',
  day_closures: 'إغلاق الأيام',
  devices: 'الأجهزة',
  donations: 'التبرعات',
  employee_advances: 'سلف الموظفين',
  employee_compensation: 'رواتب الموظفين',
  enrollments: 'تسجيل الطلاب في الحلقات',
  enrollment_program_periods: 'فترات برنامج الطالب',
  program_exam_results: 'اختبارات برامج التحفيظ',
  evaluation_templates: 'قوالب التقييم',
  exam_results: 'نتائج الاختبارات',
  exams: 'الاختبارات',
  exam_committee: 'لجان الاختبارات',
  expenses: 'المصروفات',
  finance_pay_settings: 'إعدادات الرواتب حسب الفترة',
  finance_payroll: 'كشوف رواتب المراكز',
  finance_receipts: 'دفعات توريد المراكز',
  finance_vouchers: 'سندات الصرف',
  finance_voucher_files: 'مستندات سندات الصرف',
  finance_voucher_reversals: 'عكس سندات الصرف',
  finance_academy_transfers: 'تحويلات خزينة الأكاديمية',
  finance_academy_transfer_reversals: 'عكس تحويلات خزينة الأكاديمية',
  finance_academy_receipt_reversals: 'عكس دفعات الأكاديمية',
  guardian_students: 'أولياء الأمور والطلاب',
  guardian_wa_queue: 'رسائل واتساب لأولياء الأمور',
  hifz_programs: 'برامج التحفيظ',
  import_jobs: 'عمليات الاستيراد',
  journal_entries: 'القيود اليومية',
  journal_lines: 'سطور القيود',
  letter_images: 'صور الخطابات',
  monthly_report_rows: 'صفوف التقارير الشهرية',
  monthly_reports: 'التقارير الشهرية',
  pay_lines: 'بنود الرواتب',
  pay_rates: 'فئات الأجور',
  payroll_advance_settlements: 'تسويات السلف',
  payroll_items: 'بنود مسيرات الرواتب',
  payroll_runs: 'مسيرات الرواتب',
  profiles: 'المستخدمون',
  programs: 'برامج الأكاديمية',
  request_attachments: 'مرفقات الطلبيات',
  request_items: 'بنود الطلبيات',
  request_types: 'أنواع الطلبيات',
  requests: 'الطلبيات',
  role_hidden_screens: 'إخفاء الشاشات للأدوار',
  role_permission_overrides: 'تعديل صلاحيات الأدوار',
  role_permissions: 'صلاحيات الأدوار',
  role_titles: 'مسميات الأدوار',
  signatories: 'المفوَّضون بالتوقيع',
  staff_details: 'بيانات الطاقم',
  student_attendance: 'حضور الطلاب',
  student_details: 'بيانات الطلاب',
  student_import_batches: 'دفعات استيراد الطلاب',
  student_import_review: 'مراجعة الاستيراد',
  student_juz_completions: 'إتمام الأجزاء',
  student_month_plans: 'خطط الطلاب الشهرية',
  student_rewards: 'مكافآت الطلاب',
  student_work: 'أعمال التسميع',
  students: 'الطلاب',
  teacher_attendance: 'حضور المعلمين',
  transfer_requests: 'طلبات النقل',
  user_global_roles: 'الأدوار العامة',
  user_permission_denials: 'سحب صلاحيات من مستخدم',
  user_permission_grants: 'منح صلاحيات لمستخدم',
  user_screen_overrides: 'شاشات المستخدمين',
  user_signatures: 'التوقيعات',
  workflow_definitions: 'مسارات الاعتماد',
  workflow_instances: 'طلبات الاعتماد',
  workflow_steps: 'خطوات الاعتماد',
  // كيانات الأحداث المسمّاة
  auth: 'الدخول والخروج',
  admin_intents: 'عمليات تحتاج اعتماداً',
  audit_log: 'سجل التعديلات',
  data_purge: 'حذف البيانات بين تاريخين',
  fiscal_period: 'الفترات المالية',
};

export const AUDIT_ACTIONS: Record<string, string> = {
  program_separation_applied: 'تطبيق فصل تقدّم البرامج',
  'finance.payroll_document.view': 'عرض مستند رواتب',
  'finance.invoice.view': 'عرض فاتورة شراء',
  'finance.voucher_file.view': 'عرض مستند سند صرف',
  ai_settings_updated: 'تعديل إعداد الذكاء الاصطناعي',
  ai_key_set: 'ضبط مفتاح OpenRouter',
  ai_key_cleared: 'حذف مفتاح OpenRouter',
  rakeeza_settings_updated: 'تعديل إعداد التكامل مع الركيزة',
  rakeeza_key_set: 'ضبط مفتاح التكامل مع الركيزة',
  rakeeza_key_cleared: 'حذف مفتاح التكامل مع الركيزة',
  circle_default_program_set: 'تغيير البرنامج الافتراضي للحلقة',
  student_login_to_national_id: 'اعتماد رقم الهوية اسماً لدخول الطالب',
  rakeeza_section_program: 'تغيير برنامج شعب الركيزة',
  enrollments_program_bulk: 'تغيير برنامج عدة طلاب دفعة واحدة',
  rakeeza_sync_options: 'خيارات مزامنة الركيزة',
  rakeeza_link_set: 'قرار ربط في التكامل مع الركيزة',
  rakeeza_section_type: 'نوع شعبة في التكامل مع الركيزة',
  rakeeza_program_type: 'نوع برنامج في التكامل مع الركيزة',
  rakeeza_conflict_resolved: 'حسم تعارض في مزامنة الركيزة',
  student_created_from_rakeeza: 'إنشاء طالب من مزامنة الركيزة',
  teacher_sheet_imported: 'رفع تقرير شهر المعلم',
  sheet_unsaved_dismissed: 'إزالة اسم من قائمة «لم يُحفظوا» في تقرير الشهر',
  insert: 'إضافة',
  update: 'تعديل',
  delete: 'حذف',
  auth_login: 'تسجيل دخول',
  auth_logout: 'تسجيل خروج',
  auth_login_failed: 'محاولة دخول فاشلة',
  audit_exported: 'تصدير سجل التعديلات',
  view_as_started: 'بدء معاينة «عرض ك»',
  view_as_ended: 'إنهاء معاينة «عرض ك»',
  admin_intent_authorized: 'اعتماد عملية حساسة',
  'admin_intent_users.delete': 'حذف مستخدم',
  'admin_intent_users.restore': 'استعادة مستخدم محذوف',
  student_erased: 'مسح طالب نهائياً بطلبه',
  circle_type_changed: 'تغيير نوع الحلقة',
  'circle.transfer_center': 'نقل حلقة إلى مركز آخر',
  data_purge: 'حذف بيانات بين تاريخين',
  mfa_policy_changed: 'تغيير سياسة التحقق الثنائي',
  national_id_bulk_read: 'عرض أرقام هوية (جماعي)',
  national_id_migrated: 'ترحيل رقم الهوية',
  national_id_read: 'عرض رقم هوية',
  progress_recomputed_all: 'إعادة حساب الإنجاز للجميع',
  progress_direction_fixed: 'تصحيح اتجاه الحفظ من الرصد',
  circle_return_requested: 'طلب معلم إعادة حلقته',
  staff_circles_restored: 'إعادة حلقات معلم إليه',
  staff_transferred: 'نقل موظف بين مركزين',
  staff_removed_from_center: 'إخراج موظف من مركز',
  student_created_by_import: 'إنشاء طالب بالاستيراد',
  student_created_from_review: 'إنشاء طالب من مراجعة الاستيراد',
  student_edit_with_approved_report: 'تعديل طالب له تقرير معتمد',
  student_login_from_national_id: 'دخول طالب برقم الهوية',
  student_progress_edited: 'تعديل إنجاز طالب',
  students_form_import: 'استيراد نموذج الطلاب',
  teacher_login_from_national_id: 'دخول معلم برقم الهوية',
  student_identity_completed: 'إكمال هوية طالب مؤقت وتفعيل حسابه',
  ui_template_changed: 'تغيير قالب الواجهة',
  use: 'استعمال',
};

/** مرشح «نوع الحركة» في الصفحة (يطابق p_action في audit_log_page) */
export const ACTION_FILTERS: [string, string][] = [
  ['insert', 'إضافة'],
  ['update', 'تعديل'],
  ['delete', 'حذف'],
  ['auth', 'الدخول والخروج'],
  ['event', 'أحداث أخرى'],
];

export const AUDIT_FIELDS: Record<string, string> = {
  id: 'المعرّف',
  api_key: 'مفتاح OpenRouter',
  model: 'النموذج المجاني',
  fallback_model: 'النموذج الاحتياطي المدفوع',
  monthly_limit: 'الحد الشهري للطلبات',
  name: 'الاسم',
  transferred_from: 'منقولة من',
  full_name: 'الاسم الكامل',
  username: 'اسم الدخول',
  title: 'العنوان',
  code: 'الرمز',
  status: 'الحالة',
  active: 'نشط',
  type: 'النوع',
  kind: 'النوع',
  role: 'الدور',
  permission: 'الصلاحية',
  screen: 'الشاشة',
  hidden: 'مخفي',
  notes: 'ملاحظات',
  note: 'ملاحظة',
  description: 'الوصف',
  phone: 'الجوال',
  email: 'البريد',
  gender: 'الجنس',
  birth_date: 'تاريخ الميلاد',
  nationality: 'الجنسية',
  residence: 'السكن',
  national_id_enc: 'رقم الهوية',
  account_kind: 'نوع الحساب',
  disabled_at: 'تاريخ التعطيل',
  deleted_at: 'تاريخ الحذف',
  center_id: 'المركز',
  circle_id: 'الحلقة',
  student_id: 'الطالب',
  teacher_id: 'المعلم',
  user_id: 'المستخدم',
  profile_id: 'الحساب',
  program_id: 'البرنامج',
  home_center_id: 'المركز الأساسي',
  entered_by: 'أدخله',
  created_by: 'أنشأه',
  approved_by: 'اعتمده',
  approved_at: 'تاريخ الاعتماد',
  granted_by: 'منحه',
  work_date: 'التاريخ',
  start_date: 'تاريخ البدء',
  end_date: 'تاريخ الانتهاء',
  period: 'الفترة',
  date: 'التاريخ',
  amount: 'المبلغ',
  currency: 'العملة',
  quarters: 'الأرباع',
  score: 'الدرجة',
  grade: 'التقدير',
  late_minutes: 'دقائق التأخير',
  excuse: 'العذر',
  reason: 'السبب',
  value: 'القيمة',
  key: 'المفتاح',
  created_at: 'تاريخ الإنشاء',
  timezone: 'المنطقة الزمنية',
  country_code: 'الدولة',
  capacity: 'السعة',
  surah_from: 'من سورة',
  ayah_from: 'من آية',
  surah_to: 'إلى سورة',
  ayah_to: 'إلى آية',
  rating: 'التقدير',
  identifier: 'المعرّف المُدخَل',
  ip: 'العنوان',
  agent: 'المتصفح',
  provider: 'الطريقة',
};

export const tableLabel = (t: string) => AUDIT_TABLES[t] ?? t;
export const fieldLabel = (f: string) => AUDIT_FIELDS[f] ?? f;
export function actionLabel(action: string): string {
  if (AUDIT_ACTIONS[action]) return AUDIT_ACTIONS[action]!;
  if (action.startsWith('admin_intent_')) return `عملية معتمدة: ${action.slice('admin_intent_'.length)}`;
  return action;
}
export type ActionTone = 'green' | 'gold' | 'red' | 'info' | 'gray';
export function actionTone(action: string): ActionTone {
  if (action === 'insert' || action === 'auth_login') return 'green';
  if (action === 'update') return 'gold';
  if (action === 'delete' || action === 'auth_login_failed' || action === 'data_purge') return 'red';
  if (action.startsWith('auth_')) return 'info';
  return 'gray';
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** عرض قيمة حقل في سطر واحد */
export function formatValue(v: unknown): string {
  if (v === null || v === undefined || v === '') return '—';
  if (typeof v === 'boolean') return v ? 'نعم' : 'لا';
  if (typeof v === 'number') return String(v);
  if (typeof v === 'string') {
    if (UUID.test(v)) return `#${v.slice(0, 8)}`;
    if (/^\d{4}-\d{2}-\d{2}T/.test(v)) return v.slice(0, 16).replace('T', ' ').replace(/-/g, '/');
    if (/^\d{4}-\d{2}-\d{2}$/.test(v)) return v.replace(/-/g, '/');
    return v;
  }
  return JSON.stringify(v);
}

/** ملخص قيم السطر: في التعديل «الحقل: قبل ← بعد»، وفي الإضافة والحذف «الحقل: القيمة» */
export function valueLines(action: string, old: Record<string, unknown> | null, next: Record<string, unknown> | null): { field: string; before?: string; after?: string }[] {
  if (action === 'update' && old && next) {
    return Object.keys(next).sort().map((k) => ({ field: fieldLabel(k), before: formatValue(old[k]), after: formatValue(next[k]) }));
  }
  const row = next ?? old;
  if (!row) return [];
  return Object.keys(row)
    .filter((k) => !['version', 'updated_at', 'updated_by'].includes(k) && row[k] !== null && row[k] !== '')
    .sort()
    .map((k) => (next ? { field: fieldLabel(k), after: formatValue(row[k]) } : { field: fieldLabel(k), before: formatValue(row[k]) }));
}

/** رابط صفحة الكيان إن كان له صفحة */
export function entityHref(type: string, id: string | null): string | null {
  if (!id || !UUID.test(id)) return null;
  switch (type) {
    case 'students':
    case 'student_details':
      return `/students/${id}`;
    case 'centers':
      return `/centers/${id}`;
    case 'circles':
      return `/circles/${id}`;
    case 'staff_details':
      return `/staff/${id}`;
    default:
      return null;
  }
}
