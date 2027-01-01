/**
 * «بانتظار إجرائي» قرارات لا سجلات (D306، spec/137): شهادات المركز الواحد قرار واحد، وتقارير المركز في الشهر
 * سطر واحد (التحفيظ والدورات منفصلان، D284)، وما سواهما بند لكل سجل. والعدد المعروض في كل مكان عدد القرارات.
 */
export interface PendingItem {
  kind: string;
  type: string;
  title: string;
  detail: string;
  link: string;
  since: string;
  center_id?: string | null;
  center?: string | null;
  source_id?: string | null;
  source?: string | null;
  period?: string | null;
  circle_type?: string | null;
}
export interface PendingTask {
  key: string;
  kind: string;
  /** العنوان في قائمة مختلطة (الرئيسية) */
  title: string;
  /** العنوان تحت عنوان قسمه (صفحة «بانتظار إجرائي») */
  name: string;
  detail: string;
  link: string;
  action: string;
  since: string;
}

export const PENDING_SECTIONS: [string, string][] = [
  ['certificate', 'شهادات تنتظر موافقتك'],
  ['monthly_report', 'تقارير شهرية تنتظر اعتمادك'],
  ['monthly_report_send', 'تقارير شهرية عليك إرسالها'],
  ['exam', 'اختبارات تنتظر اعتمادك'],
  ['transfer', 'طلبات نقل تنتظر قرارك'],
  ['approval', 'طلبات تنتظر اعتمادك'],
  ['expense', 'مصروفات تنتظر موافقتك'],
  ['reward', 'مكافآت تنتظر موافقتك'],
  ['activity', 'فعاليات تنتظر إجراءك'],
  ['student_data', 'بيانات طلاب تحتاج إلى إكمال'],
];

/** المعدود مؤنث أو مذكر بصيغه: [مفرد، مثنى، جمع، تمييز ما فوق العشرة] */
type Noun = [string, string, string, string];
const CERT: Noun = ['شهادة واحدة', 'شهادتان', 'شهادات', 'شهادة'];
const SOURCE: Noun = ['دورة أو اختبار', 'دورتين أو اختبارين', 'دورات أو اختبارات', 'دورة أو اختباراً'];
const REPORT: Noun = ['تقرير واحد', 'تقريران', 'تقارير', 'تقريراً'];
export function counted(n: number, [one, two, few, many]: Noun): string {
  if (n === 1) return one;
  if (n === 2) return two;
  return `${n} ${n % 100 >= 3 && n % 100 <= 10 ? few : many}`;
}

const ACTIVITY_ACTION: Record<string, string> = { submitted: 'مراجعة واعتماد', done_teacher: 'تأكيد التنفيذ', returned: 'تعديل الفعالية', approved: 'إقرار التنفيذ' };
function actionOf(i: PendingItem): string {
  if (i.kind === 'exam') return i.type === 'pending_approval' ? 'مراجعة الإنشاء' : 'مراجعة النتائج';
  if (i.kind === 'activity') return ACTIVITY_ACTION[i.type] ?? 'فتح الفعالية';
  if (i.kind === 'student_data') return 'إكمال البيانات';
  if (i.kind === 'certificate') return 'مراجعة واعتماد';
  if (i.kind === 'monthly_report') return 'مراجعة التقرير';
  if (i.kind === 'monthly_report_send') return 'مراجعة وإرسال';
  return 'مراجعة الطلب';
}

const single = (i: PendingItem, n: number): PendingTask => ({
  key: `${i.kind}:${i.link}:${n}`, kind: i.kind, title: i.title, name: i.title, detail: i.detail, link: i.link, action: actionOf(i), since: i.since,
});

function certificates(list: PendingItem[]): PendingTask {
  const { center_id, center } = list[0]!;
  const sources = new Set(list.map((i) => i.source_id ?? i.source ?? ''));
  const from = sources.size > 1 ? `من ${counted(sources.size, SOURCE)}` : list[0]!.source ?? '';
  return {
    key: `certificate:${center_id}`, kind: 'certificate', title: `شهادات · ${center}`, name: center ?? '',
    detail: [counted(list.length, CERT), from].filter(Boolean).join(' · '),
    link: `/certificates?${new URLSearchParams({ tab: 'pending', center: center_id! })}`,
    action: 'مراجعة واعتماد', since: oldest(list),
  };
}

function reports(list: PendingItem[]): PendingTask {
  const { center, period, circle_type } = list[0]!;
  const course = circle_type === 'course';
  const one = list.length === 1;
  const [y, m] = period!.split('-');
  return {
    key: `monthly_report:${list[0]!.center_id}:${period}:${circle_type}`, kind: 'monthly_report',
    title: one ? list[0]!.title : `تقارير شهرية · ${center}`, name: one ? list[0]!.title : center ?? '',
    detail: [one ? center : `${counted(list.length, REPORT)} ${course ? 'للدورات' : 'لحلقات التحفيظ'}`, `شهر ${m}/${y}`].filter(Boolean).join(' · '),
    link: one ? list[0]!.link : `/reports/monthly?${new URLSearchParams({ m: period!, t: course ? 'course' : 'hifz', c: center ?? '', status: period! < '2026-12' ? 'draft' : 'submitted' })}`,
    action: one ? 'مراجعة التقرير' : 'مراجعة التقارير', since: oldest(list),
  };
}

const oldest = (list: PendingItem[]) => list.reduce((a, i) => (i.since < a ? i.since : a), list[0]!.since);

/** الترتيب: الأقدم انتظاراً أولاً */
export function groupPending(items: PendingItem[]): PendingTask[] {
  const groups = new Map<string, PendingItem[]>();
  const tasks: PendingTask[] = [];
  items.forEach((i, n) => {
    const key = !i.center_id ? null
      : i.kind === 'certificate' ? `c:${i.center_id}`
        : i.kind === 'monthly_report' && i.period ? `m:${i.center_id}:${i.period}:${i.circle_type}` : null;
    if (key) groups.set(key, [...(groups.get(key) ?? []), i]);
    else tasks.push(single(i, n));
  });
  for (const list of groups.values()) tasks.push(list[0]!.kind === 'certificate' ? certificates(list) : reports(list));
  return tasks.sort((a, b) => a.since.localeCompare(b.since));
}

/** أقسام الصفحة؛ وما لا قسم له يُعرض في «أخرى» فلا يُعدّ ما لا يُرى */
export function pendingSections(tasks: PendingTask[]): { kind: string; label: string; list: PendingTask[] }[] {
  const known = new Set(PENDING_SECTIONS.map(([k]) => k));
  return [
    ...PENDING_SECTIONS.map(([kind, label]) => ({ kind, label, list: tasks.filter((t) => t.kind === kind) })),
    { kind: 'other', label: 'أخرى', list: tasks.filter((t) => !known.has(t.kind)) },
  ].filter((s) => s.list.length);
}
