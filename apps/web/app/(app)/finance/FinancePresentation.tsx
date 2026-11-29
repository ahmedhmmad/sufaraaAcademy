import type { ReactNode } from 'react';
import Link from 'next/link';
import { AcademyIcon, type AcademyIconName } from '@/components/AcademyIcon';
import { Badge, Empty } from '@/components/ui';
import { financeAmount, type FinanceData } from '@/lib/finance-workflows';
import { FinanceDialog } from './FinanceDialog';
import { ReverseEntry } from './FinanceForms';
import type { Expense } from './Expenses';
import type { RA } from './RewardsAdvances';

export interface LegacyExpenses {
  expenses: Expense[];
  can_decide: boolean;
  can_pay: boolean;
}

export interface FinanceEntry {
  id: string;
  number: number;
  entry_date: string;
  currency: string;
  description: string;
  amount: number;
  posted_by: string | null;
  reverses_id: string | null;
  reversed: boolean;
  lines: { account: string; debit: number; credit: number }[];
}

export interface TreasuryBalance {
  id: string;
  name: string;
  currency: string;
  amount: string;
  center?: string;
  canDisburse?: boolean;
}

const href = (tab: string, query = '') => `/finance?tab=${tab}${query}`;

const links = [
  ['overview', 'نظرة عامة', 'home'],
  ['revenue', 'الإيرادات', 'money'],
  ['expenses', 'المصروفات', 'plan'],
  ['payroll', 'الرواتب', 'calendar'],
  ['donations', 'التبرعات', 'award'],
  ['rewards', 'المكافآت والسلف', 'trophy'],
  ['reports', 'التقارير', 'report'],
] as const;

const toolLinks = [
  ['transfers', 'تحويلات خزينة الأكاديمية', 'transfer'],
  ['tools', 'أدوات المحاسب', 'settings'],
  ['expenses-legacy', 'المصروفات السابقة', 'history'],
  ['payroll-legacy', 'إعدادات الرواتب السابقة', 'calendar'],
] as const;

const headings: Record<string, [string, string]> = {
  overview: ['المالية', 'تابع أرصدة الخزائن والعمليات والأعمال التي تحتاج إلى إجراء.'],
  revenue: ['الإيرادات', 'سجّل الإيرادات وتابع الدفعات والأرصدة المتاحة.'],
  expenses: ['المصروفات وسندات الصرف', 'تابع المصروف من الطلب والاعتماد حتى الصرف وإرفاق الفاتورة.'],
  payroll: ['الرواتب', 'أعدّ كشوف المراكز وتابع اعتمادها وسندات صرفها.'],
  donations: ['التبرعات', 'سجّل التبرعات النقدية والعينية واعرض إيصالاتها.'],
  rewards: ['المكافآت والسلف', 'تابع مكافآت الطلاب وسلف الموظفين.'],
  reports: ['التقارير المالية', 'اختر التقرير أو كشف الحساب الذي تحتاج إليه.'],
  transfers: ['تحويلات خزينة الأكاديمية', 'انقل مبلغًا بين صندوقين وتابع سجل التحويلات.'],
  'expenses-legacy': ['المصروفات السابقة', 'تابع المصروفات المسجلة قبل العمل بسندات الصرف.'],
  'payroll-legacy': ['إعدادات الرواتب السابقة', 'بنود الرواتب والاستيراد والتوقعات والكشوف السابقة.'],
  tools: ['أدوات المحاسب', 'دليل الحسابات والإقفال والقيود اليدوية.'],
};

const panel = 'min-w-0 rounded-2xl border border-line bg-white p-4 shadow-card sm:p-5';

export function FinanceFrame({ tab, financeAccess, academyAccess, action, children }: {
  tab: string; financeAccess: boolean; academyAccess: boolean; action?: ReactNode; children: ReactNode;
}) {
  const [title, description] = headings[tab]!;
  const toolActive = toolLinks.some(([key]) => key === tab);
  const visibleLinks = links.filter(([key]) => financeAccess || key === tab || key === 'payroll');
  const navigationLink = ([key, label, icon]: readonly [string, string, AcademyIconName]) => (
    <Link key={key} href={href(key)} aria-current={tab === key ? 'page' : undefined}
      className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-lg px-3 text-sm font-bold ${tab === key
        ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}>
      <AcademyIcon name={icon} size={17} />{label}
    </Link>
  );

  return (
    <div dir="rtl" className="min-w-0 space-y-5">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-3xl font-extrabold text-navy">{title}</h1>
          <div aria-hidden="true" className="mt-1 h-0.5 w-9 rounded-full bg-gold" />
          <p className="mt-2 text-sm text-ink-muted">{description}</p>
        </div>
        {action}
      </header>
      {visibleLinks.length > 1 || financeAccess ? (
        <nav aria-label="أقسام المالية" className="rounded-xl border border-line bg-white p-2 shadow-card">
          <div className="flex flex-wrap gap-1">{visibleLinks.map(navigationLink)}</div>
          {financeAccess ? (
            <details open={toolActive} className="mx-1 mt-1 border-t border-line px-2">
              <summary className="min-h-11 cursor-pointer py-2.5 text-sm font-bold text-navy">الخزائن والإعدادات والمصروفات السابقة</summary>
              <div className="mb-1 flex flex-wrap gap-1">
                {toolLinks.filter(([key]) => key !== 'transfers' || academyAccess).map(navigationLink)}
              </div>
            </details>
          ) : null}
        </nav>
      ) : null}
      {children}
    </div>
  );
}

const expenseScope = (data: FinanceData, centerId: string | null) => centerId === null
  ? data.academy : data.centers.find((c) => c.id === centerId);

export function OverviewActions({ revenue, expenses, canDonate, canTransfer }: {
  revenue: FinanceData | null; expenses: FinanceData | null; canDonate: boolean; canTransfer: boolean;
}) {
  const canRecord = revenue?.academy?.can_record || revenue?.centers.some((c) => c.can_record);
  const canRequest = expenses?.academy?.can_create || expenses?.centers.some((c) => c.can_create);
  const launchers = [
    { show: canRecord, icon: 'money', label: 'تسجيل إيراد', description: 'إيراد للأكاديمية أو توريد لمركز', url: href('revenue', '&action=record') },
    { show: canRequest, icon: 'plan', label: 'طلب مصروف', description: 'إرسال الطلب للاعتماد قبل الصرف', url: href('expenses', '&action=request') },
    { show: canDonate, icon: 'award', label: 'تسجيل تبرع', description: 'تبرع نقدي أو عيني مع إيصال', url: href('donations', '&action=record') },
    { show: canTransfer, icon: 'transfer', label: 'نقل بين صندوقين', description: 'تحويل بين صناديق خزينة الأكاديمية', url: href('transfers', '&action=record') },
  ] satisfies { show: boolean | undefined; icon: AcademyIconName; label: string; description: string; url: string }[];
  const available = launchers.filter((item) => item.show);
  if (!available.length) return null;

  return (
    <section className={panel} aria-labelledby="finance-quick">
      <h2 id="finance-quick" className="text-lg font-extrabold text-navy">ابدأ عملية جديدة</h2>
      <div className="mt-3 grid grid-cols-2 gap-2">
        {available.map((item) => (
          <Link key={item.url} href={item.url}
            className="flex min-w-0 flex-col items-start gap-1 rounded-xl border border-line p-3 text-navy hover:border-gold hover:bg-paper">
            <span className="mb-1 rounded-lg bg-gold-soft p-2 text-gold-700"><AcademyIcon name={item.icon} size={19} /></span>
            <span className="font-extrabold leading-snug">{item.label}</span>
            <span className="text-xs leading-snug text-ink-muted">{item.description}</span>
          </Link>
        ))}
      </div>
    </section>
  );
}

export function OverviewQueue({ expenses, payroll, legacyExpenses, rewards }: {
  expenses: FinanceData | null; payroll: FinanceData | null; legacyExpenses: LegacyExpenses | null; rewards: RA | null;
}) {
  const vouchers = expenses?.vouchers ?? [];
  const pending = expenses ? vouchers.filter((v) => v.status === 'pending' && expenseScope(expenses, v.center_id)?.can_decide).length : 0;
  const approved = expenses ? vouchers.filter((v) => v.status === 'approved' && expenseScope(expenses, v.center_id)?.can_pay).length : 0;
  const submitted = payroll?.payroll.filter((b) => b.status === 'submitted' && b.can_approve).length ?? 0;
  const items = [
    { count: pending, label: 'سندات تنتظر الاعتماد', url: href('expenses', '&status=pending'), icon: 'plan' },
    { count: approved, label: 'سندات جاهزة للصرف', url: href('expenses', '&status=approved'), icon: 'wallet' },
    {
      count: legacyExpenses?.can_decide ? legacyExpenses.expenses.filter((e) => e.status === 'pending').length : 0,
      label: 'مصروفات سابقة تنتظر الموافقة', url: href('expenses-legacy', '&status=pending'), icon: 'history',
    },
    {
      count: legacyExpenses?.can_pay ? legacyExpenses.expenses.filter((e) => e.status === 'approved').length : 0,
      label: 'مصروفات سابقة جاهزة للصرف', url: href('expenses-legacy', '&status=approved'), icon: 'history',
    },
    {
      count: rewards?.can_decide ? rewards.rewards.filter((r) => r.status === 'proposed').length : 0,
      label: 'مكافآت تنتظر الموافقة', url: href('rewards', '&status=proposed'), icon: 'trophy',
    },
    {
      count: rewards?.can_pay ? rewards.rewards.filter((r) => r.status === 'approved').length : 0,
      label: 'مكافآت جاهزة للصرف', url: href('rewards', '&status=approved'), icon: 'award',
    },
    { count: submitted, label: 'كشوف رواتب تنتظر اعتمادك', url: href('payroll', '&status=submitted'), icon: 'calendar' },
  ] satisfies { count: number; label: string; url: string; icon: AcademyIconName }[];

  const unavailable = !expenses || !payroll || !legacyExpenses || !rewards;
  return (
    <section className={panel} aria-labelledby="finance-queue">
      <h2 id="finance-queue" className="text-lg font-extrabold text-navy">يحتاج إلى إجراء</h2>
      {unavailable ? <p className="mt-2 text-sm text-ink-muted">تعذّر تحميل بعض الأعمال المعلّقة. يمكنك فتح القسم للتحقق منها.</p> : null}
      {items.some(({ count }) => count > 0) ? (
        <ul className="mt-3 divide-y divide-line">
          {items.filter(({ count }) => count > 0).map(({ count, label, url, icon }) => (
            <li key={url}>
              <Link href={url} className="flex min-h-12 items-center gap-3 rounded-lg p-2 text-sm font-bold text-navy hover:bg-paper">
                <span className="rounded-lg bg-navy-50 p-2"><AcademyIcon name={icon} size={18} /></span>
                <span className="flex-1">{label}</span>
                <span className="rounded-full bg-gold-soft px-2 text-gold-700">{count}</span>
                <AcademyIcon name="chevron" size={15} />
              </Link>
            </li>
          ))}
        </ul>
      ) : !unavailable ? <p className="mt-2 text-sm text-ink-muted">لا توجد أعمال تنتظر إجراءً منك.</p> : null}
    </section>
  );
}

export function TreasuryCards({ balances }: { balances: TreasuryBalance[] }) {
  const card = (a: TreasuryBalance, featured = false) => (
    <li key={a.id} className={`min-w-0 rounded-2xl border p-4 shadow-card sm:p-5 ${featured ? 'border-navy bg-navy text-white' : 'border-line bg-white text-navy'}`}>
      <div className="flex items-start justify-between gap-2">
        <span className={`rounded-lg p-2 ${featured ? 'bg-white/10 text-gold' : 'bg-gold-soft text-gold-700'}`}><AcademyIcon name="wallet" /></span>
        <span className={`rounded-md px-2 text-xs font-bold ${featured ? 'bg-white/10 text-white' : 'bg-navy-50 text-navy'}`}>{a.currency}</span>
      </div>
      <h3 className="mt-3 text-sm font-bold">{a.name}</h3>
      <bdi className="block break-words text-right text-2xl font-extrabold tabular-nums" dir="ltr">{financeAmount(a.amount)}</bdi>
      <div className={`mt-1 flex flex-wrap gap-2 text-xs ${featured ? 'text-white/90' : 'text-ink-muted'}`}>
        <span>{a.center ?? 'خزينة الأكاديمية'}</span>
        {a.canDisburse === false ? <span className="font-bold">· الصرف موقوف</span> : null}
      </div>
    </li>
  );
  return (
    <section aria-labelledby="finance-balances">
      <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="finance-balances" className="text-lg font-extrabold text-navy">أرصدة الخزائن</h2>
        <Link href={href('revenue', '#finance-available')} className="text-sm font-bold text-navy underline underline-offset-4">تفاصيل الأرصدة والدفعات</Link>
      </div>
      {balances.length ? (
        <>
          <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{balances.slice(0, 3).map((a, i) => card(a, i === 0))}</ul>
          {balances.length > 3 ? (
            <details className="mt-3">
              <summary className="min-h-11 cursor-pointer py-2 text-sm font-bold text-navy">عرض بقية الخزائن ({balances.length - 3})</summary>
              <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{balances.slice(3).map((a) => card(a))}</ul>
            </details>
          ) : null}
        </>
      ) : <Empty>لا توجد خزائن متاحة للعرض.</Empty>}
    </section>
  );
}

function EntryList({ entries, canReverse }: { entries: FinanceEntry[]; canReverse: boolean }) {
  return (
    <ul className="divide-y divide-line">
      {entries.map((entry) => (
        <li key={entry.id} className="flex flex-wrap items-center gap-x-4 gap-y-2 py-3">
          <div className="min-w-0 flex-1 basis-36">
            <div className="break-words font-extrabold text-navy">{entry.description}</div>
            <div className="text-xs text-ink-muted">{entry.entry_date}</div>
          </div>
          <bdi dir="ltr" className="text-sm font-bold tabular-nums text-navy">{financeAmount(String(entry.amount))} {entry.currency}</bdi>
          {entry.reversed ? <Badge tone="gray">أُلغيت</Badge> : entry.reverses_id ? <Badge tone="red">قيد عكسي</Badge> : null}
          <FinanceDialog title={`تفاصيل القيد رقم ${entry.number}`} trigger="عرض التفاصيل"
            triggerLabel={`عرض تفاصيل القيد رقم ${entry.number}`}
            triggerClass="min-h-11 text-sm font-bold text-navy underline underline-offset-4">
            <dl className="grid gap-3 rounded-xl bg-paper p-4 text-sm sm:grid-cols-2">
              <div><dt className="font-bold text-navy">البيان</dt><dd className="break-words">{entry.description}</dd></div>
              <div><dt className="font-bold text-navy">التاريخ</dt><dd>{entry.entry_date}</dd></div>
              <div><dt className="font-bold text-navy">المبلغ</dt><dd><bdi dir="ltr">{financeAmount(String(entry.amount))} {entry.currency}</bdi></dd></div>
              <div><dt className="font-bold text-navy">سجّله</dt><dd>{entry.posted_by ?? '—'}</dd></div>
            </dl>
            <ul className="divide-y divide-line text-sm">
              {entry.lines?.map((line, i) => <li key={i} className="flex flex-wrap justify-between gap-2 py-2">
                <span>{line.account}</span>
                <span>{Number(line.debit) ? 'مدين' : 'دائن'} <bdi dir="ltr">{financeAmount(String(Number(line.debit) ? line.debit : line.credit))} {entry.currency}</bdi></span>
              </li>)}
            </ul>
            {!entry.reversed && !entry.reverses_id && canReverse ? <ReverseEntry id={entry.id} /> : null}
          </FinanceDialog>
        </li>
      ))}
    </ul>
  );
}

export function RecentEntries({ entries, canReverse }: { entries: FinanceEntry[]; canReverse: boolean }) {
  return (
    <section className={panel} aria-labelledby="finance-recent">
      <h2 id="finance-recent" className="mb-2 text-lg font-extrabold text-navy">آخر العمليات</h2>
      {entries.length ? <EntryList entries={entries.slice(0, 5)} canReverse={canReverse} /> : <Empty>لا توجد عمليات للعرض.</Empty>}
      {entries.length > 5 ? (
        <details className="border-t border-line">
          <summary className="min-h-11 cursor-pointer py-2.5 text-sm font-bold text-navy">عرض المزيد من العمليات</summary>
          <EntryList entries={entries.slice(5)} canReverse={canReverse} />
        </details>
      ) : null}
    </section>
  );
}
