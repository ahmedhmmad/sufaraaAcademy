// تقرير «من لم يستخدم الموقع» (D267، spec/112): تحويل ناتج inactive_users_report إلى ملخص بالمسمّى الوظيفي
// وجداول لكل مسمّى، لتُبنى منه الشاشة وExcel وPDF بأرقام واحدة.
import { rate, slashDate, type ReportSection, type TableReport } from './table-report';

export interface InactiveUser {
  user_id: string;
  name: string;
  role: string;
  title: string;
  centers: string;
  logins: number;
  actions: number;
  last_login: string | null;
  last_action: string | null;
  status: 'never' | 'entered';
}
export interface InactiveResult {
  from: string;
  to: string;
  users: InactiveUser[];
  /** عدد النشطين لكل دور (المقام) */
  totals: Record<string, number>;
}
export interface TitleSummary {
  role: string;
  title: string;
  total: number;
  never: number;
  entered: number;
}

export const STATUS_LABEL: Record<InactiveUser['status'], string> = { never: 'لم يدخل', entered: 'دخل ولم يعمل' };

/** ملخص لكل مسمّى بترتيب الواجهة (من يظهر فيه من لم يستخدم فقط، والمقام كل نشطي المسمّى) */
export function summarize(res: InactiveResult): TitleSummary[] {
  const byRole = new Map<string, TitleSummary>();
  for (const u of res.users) {
    const s = byRole.get(u.role) ?? { role: u.role, title: u.title, total: res.totals[u.role] ?? 0, never: 0, entered: 0 };
    if (u.status === 'never') s.never += 1;
    else s.entered += 1;
    byRole.set(u.role, s);
  }
  return [...byRole.values()];
}

const SUMMARY_HEADERS = ['المسمى الوظيفي', 'عدد النشطين', 'لم يدخلوا', 'دخلوا ولم يعملوا', 'نسبة عدم الاستخدام'];
const USER_HEADERS = ['م', 'الاسم', 'المراكز', 'الحالة', 'آخر دخول', 'آخر عملية'];

export function buildInactiveReport(res: InactiveResult, scopeLabel: string): TableReport {
  const sum = summarize(res);
  const sections: ReportSection[] = [
    {
      heading: 'الملخص حسب المسمى الوظيفي',
      headers: SUMMARY_HEADERS,
      textCols: [0],
      rows: sum.map((s) => [s.title, s.total, s.never, s.entered, rate(s.never + s.entered, s.total)]),
      total: {
        label: 'المجموع',
        span: 1,
        values: [
          sum.reduce((n, s) => n + s.total, 0),
          sum.reduce((n, s) => n + s.never, 0),
          sum.reduce((n, s) => n + s.entered, 0),
          rate(res.users.length, sum.reduce((n, s) => n + s.total, 0)),
        ],
      },
      empty: 'كل النشطين استخدموا الموقع في هذه الفترة.',
    },
  ];
  for (const s of sum) {
    const list = res.users.filter((u) => u.role === s.role);
    sections.push({
      heading: `${s.title} (${list.length} من ${s.total})`,
      headers: USER_HEADERS,
      textCols: [1, 2],
      rows: list.map((u, i) => [i + 1, u.name, u.centers || '—', STATUS_LABEL[u.status], slashDate(u.last_login), slashDate(u.last_action)]),
    });
  }
  return {
    title: 'من لم يستخدم الموقع',
    file: `من-لم-يستخدم-الموقع-${res.from}-${res.to}`,
    meta: [['الفترة', `من ${slashDate(res.from)} إلى ${slashDate(res.to)}`], ...(scopeLabel ? [['النطاق', scopeLabel] as [string, string]] : [])],
    note: 'المستخدم من دخل أو نفّذ عملية (تسجيل أو تعديل) في الفترة. التصفح وحده لا يُسجَّل، فمن تصفّح بلا عملية يظهر «دخل ولم يعمل».',
    sections,
  };
}
