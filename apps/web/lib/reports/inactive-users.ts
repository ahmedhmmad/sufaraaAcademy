// تقرير استخدام الموقع بالمسمّى الوظيفي (D267 ثم D268، spec/112): كل الطاقم بحالة استخدام في الفترة، والفلترة بالحالة.
// يُبنى منه الشاشة وExcel وPDF بأرقام واحدة.
import { rate, slashDate, type ReportSection, type TableReport } from './table-report';

export type UsageStatus = 'worked' | 'entered' | 'never';
export interface InactiveUser {
  user_id: string;
  name: string;
  active: boolean;
  role: string;
  title: string;
  /** كل مسمّيات الشخص بعد التوحيد (D272)، وإلا فمسمّاه */
  titles?: string;
  centers: string;
  logins: number;
  actions: number;
  last_login: string | null;
  last_action: string | null;
  status: UsageStatus;
}
export interface InactiveResult {
  from: string;
  to: string;
  users: InactiveUser[];
}
export interface TitleSummary {
  role: string;
  title: string;
  total: number;
  worked: number;
  entered: number;
  never: number;
}

/**
 * صف واحد للشخص (D272، يلغي «صف لكل منصب ومركز» في D269): يقع تحت أعلى مسمّى له (الصفوف واردة مرتبة من الأعلى)،
 * وتُجمع مسمّياته ومراكزه في خانتين مفصولتين بفاصلة. حالة الاستخدام واحدة للشخص أصلاً.
 */
export function unifyPeople(res: InactiveResult): InactiveResult {
  const acc = new Map<string, { first: InactiveUser; titles: string[]; centers: string[] }>();
  for (const u of res.users) {
    const a = acc.get(u.user_id) ?? { first: u, titles: [], centers: [] };
    if (!a.titles.includes(u.title)) a.titles.push(u.title);
    for (const c of u.centers.split('، ')) if (c && !a.centers.includes(c)) a.centers.push(c);
    acc.set(u.user_id, a);
  }
  const users = [...acc.values()].map((a) => ({
    ...a.first,
    titles: a.titles.join('، '),
    centers: a.centers.sort((x, y) => x.localeCompare(y, 'ar')).join('، '),
  }));
  return { ...res, users };
}

export const STATUS_LABEL: Record<UsageStatus, string> = { worked: 'عمل', entered: 'دخل ولم يعمل', never: 'لم يدخل في الفترة' };

/** فلتر الاستخدام: الكل، أو من لم يستخدم (دخل ولم يعمل أو لم يدخل)، أو حالة بعينها */
export const USAGE_FILTERS = [
  { key: 'all', label: 'الكل' },
  { key: 'unused', label: 'لم يستخدم (لم يدخل أو لم يعمل)' },
  { key: 'never', label: 'لم يدخل' },
  { key: 'entered', label: 'دخل ولم يعمل' },
  { key: 'worked', label: 'عمل' },
] as const;
export type UsageFilter = (typeof USAGE_FILTERS)[number]['key'];

export const parseUsage = (s?: string): UsageFilter => (USAGE_FILTERS.some((f) => f.key === s) ? (s as UsageFilter) : 'all');
/** الترتيب داخل كل مسمّى: بالمركز ثم الاسم (والدور العام بلا مركز أولاً) */
export const byCenter = (a: InactiveUser, b: InactiveUser) => a.centers.localeCompare(b.centers, 'ar') || a.name.localeCompare(b.name, 'ar');
export const matchesUsage = (u: InactiveUser, f: UsageFilter) => (f === 'all' ? true : f === 'unused' ? u.status !== 'worked' : u.status === f);

/** ملخص لكل مسمّى من كل الطاقم (قبل فلتر الاستخدام) بترتيب الأدوار */
export function summarize(res: InactiveResult): TitleSummary[] {
  const byRole = new Map<string, TitleSummary>();
  for (const u of res.users) {
    const s = byRole.get(u.role) ?? { role: u.role, title: u.title, total: 0, worked: 0, entered: 0, never: 0 };
    s.total += 1;
    s[u.status] += 1;
    byRole.set(u.role, s);
  }
  return [...byRole.values()];
}

const SUMMARY_HEADERS = ['المسمى الوظيفي', 'العدد', 'عملوا', 'دخلوا ولم يعملوا', 'لم يدخلوا', 'نسبة العمل'];
const USER_HEADERS = ['م', 'الاسم', 'المسمّيات', 'المراكز', 'الحالة', 'آخر دخول', 'آخر عملية'];

export function buildInactiveReport(raw: InactiveResult, usage: UsageFilter): TableReport {
  const res = unifyPeople(raw);
  const sum = summarize(res);
  const all = sum.reduce((n, s) => n + s.total, 0);
  const t = (k: 'worked' | 'entered' | 'never') => sum.reduce((n, s) => n + s[k], 0);
  const sections: ReportSection[] = [
    {
      heading: 'الملخص حسب المسمى الوظيفي',
      headers: SUMMARY_HEADERS,
      textCols: [0],
      rows: sum.map((s) => [s.title, s.total, s.worked, s.entered, s.never, rate(s.worked, s.total)]),
      total: { label: 'المجموع', span: 1, values: [all, t('worked'), t('entered'), t('never'), rate(t('worked'), all)] },
      empty: 'لا عاملين في هذا النطاق.',
    },
  ];
  for (const s of sum) {
    const list = res.users.filter((u) => u.role === s.role && matchesUsage(u, usage)).sort(byCenter);
    if (!list.length) continue;
    sections.push({
      heading: `${s.title} (${list.length} من ${s.total})`,
      headers: USER_HEADERS,
      textCols: [1, 2, 3],
      rows: list.map((u, i) => [i + 1, u.active ? u.name : `${u.name} (معطَّل)`, u.titles ?? u.title, u.centers || '—', STATUS_LABEL[u.status], slashDate(u.last_login), slashDate(u.last_action)]),
    });
  }
  const shown = USAGE_FILTERS.find((f) => f.key === usage)?.label ?? 'الكل';
  return {
    title: 'استخدام الموقع حسب المسمى الوظيفي',
    file: `استخدام-الموقع-${res.from}-${res.to}`,
    meta: [['الفترة', `من ${slashDate(res.from)} إلى ${slashDate(res.to)}`], ['الاستخدام', shown]],
    note: 'العدد بالأشخاص كما في صفحة الطاقم: صف واحد للشخص تحت أعلى مسمّى له، بكل مسمّياته ومراكزه. عمل: نفّذ عملية (تسجيل أو تعديل) في الفترة. وآخر دخول وآخر عملية قد يكونان قبل الفترة. التصفح وحده لا يُسجَّل، فمن تصفّح بلا عملية يظهر «دخل ولم يعمل».',
    sections,
  };
}
