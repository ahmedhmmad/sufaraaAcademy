/** متابعة التقارير الشهرية على الحلقات لا على المسودات (spec/141): ما لم يُعدّ له تقرير يظهر أيضاً. */
export type ReportState = 'approved' | 'submitted' | 'returned' | 'draft' | 'none' | 'no_records';
export interface ReportStatus {
  circle_id: string;
  circle: string;
  circle_type: 'hifz' | 'course';
  center_id: string;
  center: string;
  report_id: string | null;
  state: ReportState;
  teacher: string | null;
  submitted_at: string | null;
  approved_at: string | null;
  month_ended: boolean;
  can_manage: boolean;
  reminded_at: string | null;
  reminded_whatsapp: boolean | null;
}

export const STATE_LABEL: Record<ReportState, { label: string; tone: 'green' | 'info' | 'gold' | 'red' | 'gray' }> = {
  approved: { label: 'معتمد', tone: 'green' },
  submitted: { label: 'ينتظر الاعتماد', tone: 'info' },
  returned: { label: 'أُعيد إلى المعلم', tone: 'red' },
  draft: { label: 'لم يُرسل', tone: 'gold' },
  none: { label: 'لم يُعدّ', tone: 'gold' },
  no_records: { label: 'بلا تسجيلات', tone: 'gray' },
};

/** لم يصل إلى من يعتمده: عند المعلم */
export const isUnsent = (s: ReportState) => s === 'returned' || s === 'draft' || s === 'none';

export interface CenterTally { center_id: string; center: string; type: 'hifz' | 'course'; approved: number; submitted: number; unsent: number; noRecords: number }

/** سطر لكل مركز ونوع: التحفيظ والدورات لا يُخلطان في عدد واحد (D284) */
export function tallyCenters(rows: ReportStatus[]): CenterTally[] {
  const map = new Map<string, CenterTally>();
  for (const r of rows) {
    const key = `${r.center_id}:${r.circle_type}`;
    const t = map.get(key) ?? { center_id: r.center_id, center: r.center, type: r.circle_type, approved: 0, submitted: 0, unsent: 0, noRecords: 0 };
    if (r.state === 'approved') t.approved++;
    else if (r.state === 'submitted') t.submitted++;
    else if (r.state === 'no_records') t.noRecords++;
    else t.unsent++;
    map.set(key, t);
  }
  return [...map.values()].sort((a, b) => a.center.localeCompare(b.center, 'ar') || (a.type === b.type ? 0 : a.type === 'hifz' ? -1 : 1));
}

/** اكتمل: كل ما له تسجيلات أو تقرير معتمد؛ وما لا تسجيلات له لا يمنع */
export const isComplete = (t: CenterTally) => t.approved > 0 && !t.submitted && !t.unsent;

/** الشهر الذي انتهى آخراً، بصيغة YYYY-MM */
export function lastMonth(now: Date): string {
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1)).toISOString().slice(0, 7);
}

export const monthLabel = (m: string) =>
  new Date(`${m.slice(0, 7)}-01T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });

export const monthlyHref = (m: string, t: string, center?: string, status?: string) =>
  `/reports/monthly?${new URLSearchParams({ m, t, ...(center ? { c: center } : {}), ...(status ? { status } : {}) })}`;

export interface RemindResult { reminded: number; whatsapp: number; no_phone: number; no_teacher: number; recent: number; done: number }

/** ما حدث بعد «تذكير» بجملة واحدة: الواتساب يوضع في صف الإرسال ولا يُقال إنه وصل */
export function remindText(r: RemindResult, whatsapp: boolean): { ok: boolean; text: string } {
  const parts: string[] = [];
  if (r.reminded) parts.push(`وصل التذكير داخل النظام: ${r.reminded}`);
  if (whatsapp && r.whatsapp) parts.push(`رسائل واتساب في صف الإرسال: ${r.whatsapp}`);
  if (whatsapp && r.no_phone) parts.push(`بلا رقم واتساب: ${r.no_phone}`);
  if (r.recent) parts.push(`ذُكِّروا اليوم من قبل: ${r.recent}`);
  if (r.no_teacher) parts.push(`بلا معلم يُذكَّر: ${r.no_teacher}`);
  if (r.done) parts.push(`أُرسل تقريرهم أو اعتُمد: ${r.done}`);
  return { ok: r.reminded > 0, text: parts.join('، ') || 'لا أحد يحتاج إلى تذكير' };
}
