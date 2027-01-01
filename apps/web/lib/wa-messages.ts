// رسائل الواتساب في الأرشيف (spec/131): الأنواع المشتركة، وفحص النص قبل إرساله، وأسماء الحالات.

export type Audience = 'unrecorded' | 'staff' | 'guardians';
export type MissedState = 'never' | 'none' | 'partial' | 'weekly' | 'no_schedule';
export interface MissedTeacher { user_id: string; name: string; details: string; centers: string[]; kinds: string[]; state: MissedState; last_seen: string | null; has_phone: boolean; reminded_at: string | null }
export interface Unrecorded { teachers: MissedTeacher[]; no_teacher: string[] }
/** حالات «من لم يرصد» بترتيب عرضها (تطابق private.wa_missed_teachers وwa_unrecorded)؛ وكل معلم في واحدة منها */
export const MISSED_STATES: { key: MissedState; title: string; hint: string }[] = [
  { key: 'never', title: 'لم يدخلوا الموقع قط', hint: 'لا دخول لهم ولا عمل باسمهم، في الموقع ولا التطبيق' },
  { key: 'none', title: 'دخلوا ولم يرصدوا', hint: 'لم يسجّلوا شيئاً في هذه الفترة' },
  { key: 'partial', title: 'رصدوا بعض الأيام', hint: 'سجّلوا بعض الحصص وتركوا بعضها' },
  { key: 'weekly', title: 'رصدهم أسبوعي ومتأخر', hint: 'فات موعد رصد الأسبوع' },
  { key: 'no_schedule', title: 'حلقاتهم بلا جدول', hint: 'لم يسجّلوا شيئاً، ولا يُعرف ما فاتهم حتى تُحدَّد أيام الحلقة. لا يُختارون إلا بيدك' },
];
export interface StaffOption { user_id: string; name: string; titles: string[]; centers: string[]; has_phone: boolean }
export interface CircleOption { id: string; name: string; kind: 'hifz' | 'course'; center: string; students: number }
export interface StudentOption { id: string; name: string; circle: string }
export interface WaTemplate { id: string; code: string | null; title: string; body: string; updated_by: string | null }
export interface Preview { count: number; no_phone: string[]; own_phone: string[]; opted_out: number; names: string[]; sample_name: string | null; sample: string | null }
export interface SendOutcome { queued: number; rejected: number; failed: number; unconfirmed: number; no_phone: number; skipped?: number; duplicate: boolean; error: string | null }
export interface ArchiveItem {
  id: string; source: Source; at: string; name: string; title: string; body: string | null; phone: string | null;
  status: string; error: string | null; sender: string | null; retry: boolean;
}
export interface ArchivePage { counts: { all: number; sent: number; waiting: number; failed: number; opened: number }; total: number; items: ArchiveItem[] }

const COMMON = ['الاسم', 'المركز', 'التاريخ', 'الرابط', 'رابط_التطبيق'];
/** الخانات المتاحة لكل نوع مستلمين (يطابق private.wa_check_text) */
export const FIELDS: Record<Audience | 'template', string[]> = {
  unrecorded: [...COMMON, 'الحلقة', 'التفاصيل', 'من', 'إلى'],
  staff: COMMON,
  guardians: [...COMMON, 'الحلقة'],
  template: [...COMMON, 'الحلقة', 'التفاصيل', 'من', 'إلى'],
};
/** اسم الخانة كما يفهمه المستخدم على الزر */
export const FIELD_LABEL: Record<string, string> = {
  الاسم: 'الاسم', المركز: 'المركز', التاريخ: 'تاريخ اليوم', الرابط: 'رابط الموقع', رابط_التطبيق: 'رابط التطبيق',
  الحلقة: 'الحلقة', التفاصيل: 'ما لم يُرصد', من: 'بداية الفترة', إلى: 'نهاية الفترة',
};

export function unknownFields(body: string, audience: Audience | 'template'): string[] {
  return [...new Set([...body.matchAll(/\{([^{}]*)\}/g)].map((m) => m[1] as string).filter((f) => !FIELDS[audience].includes(f)))];
}

/** سبب يمنع الإرسال أو الحفظ، بجملة تقول ما العمل؛ أو null */
export function textProblem(body: string, audience: Audience | 'template'): string | null {
  const text = body.trim();
  if (text.length < 2) return 'اكتب نص الرسالة';
  if (text.length > 2000) return 'النص طويل: الحد 2000 حرف';
  const bad = unknownFields(text, audience);
  if (bad.length) return `احذف من النص ما لا يصلح لهؤلاء المستلمين: ${bad.map((f) => `{${f}}`).join(' ')}`;
  if (audience !== 'template' && /…|\.\.\./.test(text)) return 'أكمل الفراغات «…» في النص';
  return null;
}

/** القوالب التي تصلح لهؤلاء المستلمين */
export const templatesFor = (list: WaTemplate[], audience: Audience) =>
  list.filter((t) => !unknownFields(t.body, audience).length && (audience === 'unrecorded' || t.code !== 'recording_reminder'));

/** عدد الرسائل بالعربية: «رسالة واحدة»، «رسالتان»، «5 رسائل»، «12 رسالة» */
export function messagesCount(n: number): string {
  if (n === 1) return 'رسالة واحدة';
  if (n === 2) return 'رسالتين';
  return `${n} ${n >= 3 && n <= 10 ? 'رسائل' : 'رسالة'}`;
}

/** «اليوم»، «أمس»، «قبل 5 أيام» */
export function agoLabel(at: string, now = Date.now()): string {
  const day = (ms: number) => Math.floor((ms + 2 * 3_600_000) / 86_400_000); // توقيت القاهرة شتاءً يكفي لتمييز اليوم
  const d = day(now) - day(Date.parse(at));
  return d <= 0 ? 'اليوم' : d === 1 ? 'أمس' : d === 2 ? 'قبل يومين' : `قبل ${d} ${d <= 10 ? 'أيام' : 'يوماً'}`;
}
export const remindedLabel = (at: string, now = Date.now()) => `ذُكِّر ${agoLabel(at, now)}`;
/** من ذُكِّر خلال 24 ساعة لا يُحدَّد تلقائياً */
export const recentlyReminded = (at: string | null, now = Date.now()) => !!at && now - Date.parse(at) < 86_400_000;

/** من يظهر من القائمة بالحالة والمركز، ومن يُحدَّد منهم تلقائياً: لا من ذُكِّر اليوم، ولا من لا يُعرف ما فاته */
export const missedShown = (list: MissedTeacher[], state: MissedState | '', center: string) =>
  list.filter((t) => (!state || t.state === state) && (!center || t.centers.includes(center)));
export const autoSelected = (list: MissedTeacher[], state: MissedState | '' = '', center = '', now = Date.now()) =>
  new Set(missedShown(list, state, center).filter((t) => t.state !== 'no_schedule' && !recentlyReminded(t.reminded_at, now)).map((t) => t.user_id));

export type Source = 'manual' | 'letters' | 'exams' | 'reports' | 'summary' | 'learning';
export const SOURCE_LABEL: Record<Source, string> = {
  manual: 'مرسلة من هنا', letters: 'الكتب والمحاضر', exams: 'الاختبارات والشهادات', reports: 'تذكير التقرير الشهري', summary: 'ملخص تقدم الطالب', learning: 'التعلّم الإلكتروني',
};
export const STATUS_FILTER = { sent: 'أُرسلت أو وصلت', waiting: 'في الانتظار', failed: 'لم تُرسل', opened: 'فُتحت في واتساب', cancelled: 'أُلغيت' } as const;
export type StatusFilter = keyof typeof STATUS_FILTER;

const STATUS: Record<string, { label: string; tone: 'green' | 'info' | 'gold' | 'red' | 'gray' }> = {
  pending: { label: 'في الانتظار', tone: 'gold' }, queued: { label: 'في الانتظار', tone: 'gold' }, sending: { label: 'تُرسَل الآن', tone: 'gold' },
  unconfirmed: { label: 'غير مؤكدة', tone: 'gold' }, sent: { label: 'أُرسلت', tone: 'info' }, delivered: { label: 'وصلت', tone: 'green' }, read: { label: 'قُرئت', tone: 'green' },
  failed: { label: 'فشلت', tone: 'red' }, rejected: { label: 'رقم غير صالح', tone: 'red' }, nophone: { label: 'بلا رقم', tone: 'red' },
  opened: { label: 'فُتحت في واتساب', tone: 'gray' }, cancelled: { label: 'أُلغيت', tone: 'gray' },
};
export const statusOf = (s: string) => STATUS[s] ?? { label: s, tone: 'gray' as const };

export const waLink = (phone: string, text: string) => `https://wa.me/${phone.replace(/\D/g, '')}?text=${encodeURIComponent(text)}`;

/** ما حدث بعد «إرسال» بجملة واحدة */
export function outcomeText(o: SendOutcome): { ok: boolean; text: string } {
  if (o.duplicate) return { ok: false, text: 'سبق تسجيل هذه الرسالة ولم تُرسل مرة ثانية. راجع حالتها في الأرشيف.' };
  const parts: string[] = [];
  if (o.queued) parts.push(`خرجت ${o.queued === 2 ? 'رسالتان' : messagesCount(o.queued)}`);
  if (o.unconfirmed) parts.push(`${o.unconfirmed} غير مؤكدة: حدّث الحالات من الأرشيف بعد 3 دقائق`);
  if (o.failed) parts.push(`لم تُرسل ${o.failed}${o.error ? `: ${o.error}` : ''}`);
  if (o.rejected) parts.push(`${o.rejected} برقم غير صالح`);
  if (o.no_phone) parts.push(`${o.no_phone} بلا رقم`);
  if (o.skipped) parts.push(`${o.skipped} لم تعد قابلة للإعادة (أُعيدت من قبل، أو بلا رقم)`);
  return { ok: o.queued > 0 && !o.failed && !o.unconfirmed, text: parts.join('، ') || 'لم تخرج أي رسالة' };
}
