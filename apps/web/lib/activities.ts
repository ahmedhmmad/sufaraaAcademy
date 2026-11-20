// أنشطة الحلقة وفعالياتها (D141، spec/55): التسميات المشتركة بين الشاشات والتقرير.
export const ACTIVITY_KINDS = [
  ['honor', 'حفل تكريم'],
  ['competition', 'مسابقة'],
  ['trip', 'رحلة'],
  ['lecture', 'محاضرة أو درس'],
  ['open_day', 'يوم مفتوح'],
  ['other', 'نشاط آخر'],
] as const;
export type ActivityKind = (typeof ACTIVITY_KINDS)[number][0];

export const ACTIVITY_STATUS: Record<string, { label: string; tone: 'gray' | 'navy' | 'gold' | 'green' | 'red' | 'info' | 'amber' }> = {
  draft: { label: 'مسودة', tone: 'gray' },
  submitted: { label: 'بانتظار اعتماد المشرف', tone: 'gold' },
  approved: { label: 'معتمدة', tone: 'navy' },
  returned: { label: 'مُعادة للتعديل', tone: 'amber' },
  rejected: { label: 'مرفوضة', tone: 'red' },
  done_teacher: { label: 'أقرّ المعلم بالتنفيذ', tone: 'info' },
  done: { label: 'منفَّذة', tone: 'green' },
  not_done: { label: 'لم تُنفَّذ', tone: 'red' },
  cancelled: { label: 'ملغاة', tone: 'gray' },
};

export interface Activity {
  id: string;
  circle_id: string;
  center_id: string;
  kind: ActivityKind;
  kind_ar: string;
  title: string;
  details: string | null;
  date: string;
  time_from: string | null;
  time_to: string | null;
  place: string | null;
  needs: string | null;
  status: string;
  version: number;
  decision_note: string | null;
  decided_at: string | null;
  decided_by_name: string | null;
  created_by_name: string | null;
  teacher_done_at: string | null;
  teacher_done_by_name: string | null;
  teacher_report: string | null;
  attendees: number | null;
  supervisor_done_at: string | null;
  supervisor_done_by_name: string | null;
  close_reason: string | null;
  submitted_at: string | null;
  created_at: string;
  circle: { id: string; name: string; type: string };
  center: string;
  has_supervisor: boolean;
  honorees: { student_id: string; name: string; reason: string; photo_consent: boolean }[];
  photos: { id: string; file_name: string }[];
  can: Record<'edit' | 'submit' | 'decide' | 'cancel' | 'report_done' | 'confirm_done' | 'not_done' | 'honorees' | 'photos', boolean>;
}

export interface ActivityListItem {
  id: string;
  kind: ActivityKind;
  kind_ar: string;
  title: string;
  date: string;
  time_from: string | null;
  status: string;
  circle: string;
  circle_id: string;
  center: string;
  honorees: number;
}

/** فعالية الشهر كما في تقرير الحلقة (منفَّذة أو لم تُنفَّذ) */
export interface MonthActivity {
  id: string;
  date: string;
  kind: ActivityKind;
  kind_ar: string;
  title: string;
  status: 'done' | 'not_done';
  attendees: number | null;
  teacher_report: string | null;
  reason: string | null;
  honorees: { name: string; reason: string }[];
}

/** 2026-11-21 ← 2026/11/21 (لا ينقلب في سطر عربي) */
export const slashDay = (d: string) => d.slice(0, 10).replace(/-/g, '/');
/** «من 16:00 إلى 18:00» (CLAUDE.md: لا شرطة بين وقتين في سطر عربي) */
export function timeRange(from: string | null, to: string | null): string {
  if (!from) return '';
  return to ? `من ${from.slice(0, 5)} إلى ${to.slice(0, 5)}` : `الساعة ${from.slice(0, 5)}`;
}
