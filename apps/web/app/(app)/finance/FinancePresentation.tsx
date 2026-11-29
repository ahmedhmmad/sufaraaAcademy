import type { ReactNode } from 'react';
import Link from 'next/link';
import { AcademyIcon, type AcademyIconName } from '@/components/AcademyIcon';
import { Badge, Empty } from '@/components/ui';
import { financeAmount, financeTotals, sumFinanceAmounts, type Amounts, type FinanceData } from '@/lib/finance-workflows';
import { FinanceDialog } from './FinanceDialog';
import { FinanceShell } from './FinanceShell';
import './finance.css';
import { ReverseEntry } from './FinanceForms';
import type { Expense } from './Expenses';
import type { Donation } from './Donations';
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
  ['treasuries', 'الخزائن والعمليات', 'wallet'],
  ['revenue', 'الإيرادات', 'money'],
  ['expenses', 'المصروفات', 'plan'],
  ['rewards', 'المكافآت والسلف', 'users'],
  ['payroll', 'الرواتب', 'calendar'],
  ['reports', 'التقارير', 'report'],
  ['tools', 'أدوات المحاسب', 'settings'],
] as const;

const toolLinks = [
  ['transfers', 'تحويلات خزينة الأكاديمية', 'transfer'],
  ['expenses-legacy', 'المصروفات السابقة', 'history'],
  ['payroll-legacy', 'إعدادات الرواتب السابقة', 'calendar'],
] as const;

const headings: Record<string, [string, string]> = {
  overview: ['نظرة عامة', 'هذه أهم الأمور المالية التي تحتاج انتباهك اليوم.'],
  treasuries: ['الخزائن والعمليات', 'تابع رصيد كل خزينة وحركاتها بعملتها.'],
  revenue: ['الإيرادات', 'سجّل الإيرادات وتابع الدفعات والأرصدة المتاحة.'],
  expenses: ['المصروفات وسندات الصرف', 'تابع المصروف من الطلب والاعتماد حتى الصرف وإرفاق الفاتورة.'],
  payroll: ['الرواتب', 'أعدّ كشوف المراكز وتابع اعتمادها وسندات صرفها.'],
  rewards: ['المكافآت والسلف', 'تابع مكافآت الطلاب وسلف الموظفين.'],
  reports: ['التقارير المالية', 'اختر التقرير أو كشف الحساب الذي تحتاج إليه.'],
  transfers: ['تحويلات خزينة الأكاديمية', 'انقل مبلغًا بين صندوقين وتابع سجل التحويلات.'],
  'expenses-legacy': ['المصروفات السابقة', 'تابع المصروفات المسجلة قبل العمل بسندات الصرف.'],
  'payroll-legacy': ['إعدادات الرواتب السابقة', 'بنود الرواتب والاستيراد والتوقعات والكشوف السابقة.'],
  tools: ['أدوات المحاسب', 'دليل الحسابات والإقفال والقيود اليدوية.'],
};

export interface FinanceOperator {
  name: string;
  role: string;
  date: string;
  notifications: number;
  studentSearch: boolean;
  roleSwitcher?: ReactNode;
}

export function FinanceFrame({ tab, financeAccess, academyAccess, operator, action, children }: {
  tab: string; financeAccess: boolean; academyAccess: boolean; operator: FinanceOperator; action?: ReactNode; children: ReactNode;
}) {
  const [title, description] = headings[tab]!;
  const toolActive = tab === 'tools' || toolLinks.some(([key]) => key === tab);
  const navigationLink = ([key, label, icon]: readonly [string, string, AcademyIconName]) => (
    <Link key={key} href={href(key)} aria-current={tab === key ? 'page' : undefined} className="finance-sidebar-link">
      <AcademyIcon name={icon} size={18} />{label}
    </Link>
  );
  const navigation = (
    <nav aria-label="أقسام المالية">
      <p className="finance-nav-heading">الإدارة المالية</p>
      <div className="space-y-0.5">
        {links.filter(([key]) => financeAccess || key === tab || key === 'payroll').map(navigationLink)}
      </div>
      {financeAccess ? (
        <details open={toolActive} className="mt-3 border-t border-white/10 pt-2">
          <summary className="min-h-10 cursor-pointer px-3 py-2 text-xs font-bold text-white/80">التحويلات والإعدادات السابقة</summary>
          <div className="space-y-0.5">
            {toolLinks.filter(([key]) => key !== 'transfers' || academyAccess).map(navigationLink)}
          </div>
        </details>
      ) : null}
    </nav>
  );

  return (
    <FinanceShell {...operator} title={title} navigation={navigation}>
      <header className="finance-heading">
        <div>
          {tab === 'overview' ? <p className="font-bold !text-gold-700">{operator.date}</p> : null}
          <h1>{tab === 'overview' ? `مرحبًا، ${operator.name.split(/\s+/)[0]}` : title}</h1>
          <p>{description}</p>
        </div>
        {action}
      </header>
      <div className="space-y-6">{children}</div>
    </FinanceShell>
  );
}

const expenseScope = (data: FinanceData, centerId: string | null) => centerId === null
  ? data.academy : data.centers.find((c) => c.id === centerId);

export function OverviewActions({ register, expenses, canDonate, canPreparePayroll }: {
  register?: ReactNode; expenses: FinanceData | null; canDonate: boolean; canPreparePayroll: boolean;
}) {
  const canRequest = expenses?.academy?.can_create || expenses?.centers.some((c) => c.can_create);
  const launchers = [
    { show: canRequest, icon: 'plan', label: 'طلب مصروف', description: 'يرسل للموافقة قبل الصرف', url: href('expenses', '&action=request') },
    { show: canDonate, icon: 'award', label: 'تسجيل تبرع', description: 'نقدي أو عيني مع إيصال', url: href('revenue', '&action=donation#finance-donations-section') },
    { show: canPreparePayroll, icon: 'calendar', label: 'كشف الرواتب', description: 'إعداد كشف المركز', url: href('payroll') },
  ] satisfies { show: boolean | undefined; icon: AcademyIconName; label: string; description: string; url: string }[];
  const available = launchers.filter((item) => item.show);
  if (!register && !available.length) return null;

  return (
    <section className="finance-panel" aria-labelledby="finance-quick">
      <div className="finance-section-heading"><div><h2 id="finance-quick">ابدأ مهمة</h2><p>اختر ما تريد إنجازه في المالية.</p></div></div>
      <div className="finance-quick-grid">
        {register}
        {available.map((item) => (
          <Link key={item.url} href={item.url} className="finance-quick-item">
            <FinanceTile icon={item.icon} label={item.label} description={item.description} />
          </Link>
        ))}
      </div>
    </section>
  );
}

export function FinanceTile({ icon, label, description }: { icon: AcademyIconName; label: string; description: string }) {
  return (
    <>
      <span className="row-span-2 grid h-8 w-8 place-items-center rounded-md bg-gold-soft text-gold-700"><AcademyIcon name={icon} size={18} /></span>
      <strong className="text-sm leading-snug">{label}</strong>
      <small className="text-xs leading-snug text-ink-muted">{description}</small>
    </>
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
    { count: pending, label: 'بانتظار الموافقة', hint: 'سندات تحتاج المراجعة والاعتماد', url: href('expenses', '&status=pending'), icon: 'plan' },
    { count: approved, label: 'معتمد، بانتظار الصرف', hint: 'سندات جاهزة للصرف من الخزينة', url: href('expenses', '&status=approved'), icon: 'wallet' },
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
    { count: submitted, label: 'كشوف رواتب تنتظر اعتمادك', hint: 'راجِع كشوف المراكز واعتمدها', url: href('payroll', '&status=submitted'), icon: 'calendar' },
  ] satisfies { count: number; label: string; hint?: string; url: string; icon: AcademyIconName }[];

  const total = items.reduce((sum, item) => sum + item.count, 0);
  const unavailable = !expenses || !payroll || !legacyExpenses || !rewards;
  return (
    <section className="finance-panel" aria-labelledby="finance-queue">
      <div className="finance-section-heading items-center">
        <div><h2 id="finance-queue">يحتاج إلى إجراء</h2><p>المهام المالية المنتظرة حسب صلاحيتك.</p></div>
        {total ? <span className="grid h-7 min-w-7 place-items-center rounded-full bg-gold-soft px-1.5 text-xs font-bold text-gold-700">{total}</span> : null}
      </div>
      {unavailable ? <p className="mt-2 text-sm text-ink-muted">تعذّر تحميل بعض الأعمال المعلّقة. يمكنك فتح القسم للتحقق منها.</p> : null}
      {items.some(({ count }) => count > 0) ? (
        <ul className="mt-3 divide-y divide-line">
          {items.filter(({ count }) => count > 0).map(({ count, label, hint, url, icon }) => (
            <li key={url}>
              <Link href={url} className="flex min-h-12 items-center gap-3 rounded-lg p-2 text-sm font-bold text-navy hover:bg-paper">
                <span className="finance-treasury-icon"><AcademyIcon name={icon} size={18} /></span>
                <span className="flex-1 leading-snug"><strong className="block">{label}</strong>{hint ? <small className="block font-normal text-ink-muted">{hint}</small> : null}</span>
                <span className="rounded-md bg-paper px-2 text-sm text-navy">{count}</span>
                <AcademyIcon name="chevron" size={15} />
              </Link>
            </li>
          ))}
        </ul>
      ) : !unavailable ? <p className="mt-2 text-sm text-ink-muted">لا توجد أعمال تنتظر إجراءً منك.</p> : null}
    </section>
  );
}

export function OverviewFinancialCards({ academyBalances, revenue, expenses, donations }: {
  academyBalances?: TreasuryBalance[]; revenue: FinanceData | null; expenses: FinanceData | null; donations: Donation[] | null;
}) {
  const receipts = revenue?.receipts.filter((receipt) => receipt.method !== 'opening' && receipt.method !== 'transfer'
    && !revenue.receipt_reversal_metadata?.[receipt.id]?.reversal) ?? [];
  const cashDonations = donations?.filter((donation) => donation.kind === 'cash' && donation.amount !== null) ?? [];
  const paid = expenses?.vouchers.filter((voucher) => voucher.status === 'paid' || voucher.status === 'awaiting_invoice') ?? [];
  const pending = expenses?.vouchers.filter((voucher) => voucher.status === 'pending').length ?? 0;
  const approved = expenses?.vouchers.filter((voucher) => voucher.status === 'approved').length ?? 0;
  const recentRevenue = [
    ...receipts.map((receipt) => ({
      id: `receipt-${receipt.id}`,
      label: `سند إيراد رقم ${receipt.number}`,
      date: receipt.received_on,
      amount: `${financeAmount(receipt.amount)} ${receipt.currency}`,
    })),
    ...cashDonations.map((donation) => ({
      id: `donation-${donation.id}`,
      label: `تبرع نقدي رقم ${donation.receipt_no}`,
      date: donation.date,
      amount: `${financeAmount(String(donation.amount))} ${donation.currency}`,
    })),
  ];
  const recentExpenses = paid.flatMap((voucher) => {
    const date = voucher.paid_on ?? voucher.paid_at?.slice(0, 10);
    return date ? [{ id: voucher.id, label: voucher.title, date, amount: financeTotals(voucher.amounts) }] : [];
  });

  return (
    <section aria-label="ملخص الخزينة والإيرادات والمصروفات" className="grid gap-3.5 sm:auto-rows-fr sm:grid-cols-2 xl:grid-cols-3">
      {academyBalances ? (
        <FinanceOverviewCard title="الخزينة المركزية" icon="wallet" link={href('treasuries')}
          amounts={sumFinanceAmounts(academyBalances.map((account) => [account.currency, account.amount]))}>
          <p>أرصدة صناديق الأكاديمية بحسب العملة.</p>
          <details className="mt-2">
            <summary className="cursor-pointer font-bold text-navy">تفاصيل الصناديق</summary>
            <ul className="mt-2 space-y-1">
              {academyBalances.map((account) => <li key={account.id} className="flex flex-wrap justify-between gap-x-2">
                <span>{account.name}</span><bdi dir="ltr">{financeAmount(account.amount)} {account.currency}</bdi>
              </li>)}
            </ul>
          </details>
        </FinanceOverviewCard>
      ) : null}
      <FinanceOverviewCard title="الإيرادات" icon="money" link={href('revenue')}
        amounts={revenue && donations ? sumFinanceAmounts([
          ...receipts.map((receipt) => [receipt.currency, receipt.amount] as const),
          ...cashDonations.map((donation) => [donation.currency, donation.amount!] as const),
        ]) : null}>
        <p>{receipts.length} سند إيراد · {cashDonations.length} تبرع نقدي</p>
        {donations?.some((donation) => donation.kind === 'in_kind') ? <p>التبرعات العينية تُعرض في سجل التبرعات.</p> : null}
        <OverviewRecentTransactions title="آخر الإيرادات" transactions={recentRevenue} />
      </FinanceOverviewCard>
      <FinanceOverviewCard title="المصروفات" icon="plan" link={href('expenses')}
        amounts={expenses ? sumFinanceAmounts(paid.flatMap((voucher) => Object.entries(voucher.amounts))) : null}>
        <p>{paid.length} سند منفَّذ · {pending} بانتظار الموافقة · {approved} جاهز للصرف</p>
        <OverviewRecentTransactions title="آخر المصروفات المنفَّذة" transactions={recentExpenses} />
      </FinanceOverviewCard>
    </section>
  );
}

const OVERVIEW_RECENT_LIMIT = 5;

function OverviewRecentTransactions({ title, transactions }: {
  title: string;
  transactions: { id: string; label: string; date: string; amount: string }[];
}) {
  const recent = [...transactions].sort((a, b) => b.date.localeCompare(a.date)).slice(0, OVERVIEW_RECENT_LIMIT);

  return (
    <div className="mt-3 border-t border-line pt-2">
      <h3 className="font-extrabold text-navy">{title}</h3>
      {recent.length ? <ul className="mt-1 divide-y divide-line">
        {recent.map(({ id, label, date, amount }) => (
          <li key={id} className="flex flex-wrap items-baseline justify-between gap-x-2 gap-y-0.5 py-1.5">
            <span className="min-w-0 flex-1 break-words font-bold text-navy">{label}</span>
            <bdi dir="ltr" className="max-w-full break-words font-bold text-navy">{amount}</bdi>
            <time dateTime={date} dir="ltr" className="w-full text-right tabular-nums">{date}</time>
          </li>
        ))}
      </ul> : <p className="mt-1">لا توجد عمليات لعرضها.</p>}
    </div>
  );
}

function FinanceOverviewCard({ title, icon, link, amounts, children }: {
  title: string; icon: AcademyIconName; link: string; amounts: Amounts | null; children: ReactNode;
}) {
  return (
    <article className="finance-panel">
      <div className="mb-3 flex items-center gap-2">
        <span className="finance-treasury-icon"><AcademyIcon name={icon} size={18} /></span>
        <h2 className="flex-1 font-extrabold text-navy">{title}</h2>
        <Link href={link} aria-label={`عرض ${title}`} className="text-xs font-bold text-gold-700 hover:underline">عرض</Link>
      </div>
      {amounts === null ? <p className="text-sm text-ink-muted">تعذّر تحميل الإجمالي.</p> : (
        <ul className="mb-2 flex flex-wrap gap-2">
          {Object.entries(amounts).length ? Object.entries(amounts).map(([currency, amount]) => (
            <li key={currency} className="rounded-md bg-paper px-2 py-1 font-bold text-navy"><bdi dir="ltr">{amount} {currency}</bdi></li>
          )) : <li className="text-sm text-ink-muted">لا مبالغ مسجلة.</li>}
        </ul>
      )}
      {amounts !== null ? <div className="text-xs text-ink-muted">{children}</div> : null}
    </article>
  );
}

export function TreasuryCards({ balances, showAll }: { balances: TreasuryBalance[]; showAll: boolean }) {
  const visible = showAll ? balances : balances.slice(0, 3);
  return (
    <section aria-labelledby="finance-balances">
      <div className="finance-section-heading">
        <div><h2 id="finance-balances">أرصدة الخزائن</h2><p>الرصيد المتاح حاليًا، كل عملة معروضة بصورة مستقلة.</p></div>
        <Link href={showAll ? href('revenue', '#finance-available') : href('treasuries')} className="inline-flex min-h-9 items-center gap-1 text-sm font-bold text-gold-700 underline-offset-4 hover:underline">
          {showAll ? 'تفاصيل الأرصدة والدفعات' : 'عرض كل الخزائن'}<AcademyIcon name="chevron" size={16} />
        </Link>
      </div>
      {visible.length ? <ul className="finance-treasury-grid">
        {visible.map((account, i) => (
          <li key={account.id} className="finance-treasury-card" data-featured={i === 0}>
            <div className="mb-3.5 flex items-center justify-between gap-2">
              <span className="finance-treasury-icon"><AcademyIcon name="wallet" size={19} /></span>
              <Badge tone={account.canDisburse === false ? 'gold' : 'green'}>{account.canDisburse === false ? 'الصرف موقوف' : 'نشطة'}</Badge>
            </div>
            <h3 className="font-extrabold leading-snug text-navy">{account.name}</h3>
            <p className="mt-0.5 text-xs text-ink-muted">{account.center ?? 'خزينة الأكاديمية'}</p>
            <div className="my-3 flex flex-wrap items-baseline gap-2">
              <bdi className="break-all text-[25px] font-extrabold tabular-nums text-navy" dir="ltr">{financeAmount(account.amount)}</bdi>
              <bdi className="text-xs font-bold text-gold-700" dir="ltr">{account.currency}</bdi>
            </div>
            <div className="flex justify-end border-t border-line pt-2.5">
              <FinanceDialog title={account.name} trigger="التفاصيل" triggerLabel={`تفاصيل ${account.name} (${account.currency})`}
                triggerClass="min-h-9 text-xs font-bold text-navy hover:underline">
                <dl className="grid grid-cols-2 gap-4 rounded-lg bg-paper p-4 text-sm">
                  <div><dt className="font-bold">الجهة</dt><dd>{account.center ?? 'الأكاديمية'}</dd></div>
                  <div><dt className="font-bold">الرصيد</dt><dd><bdi dir="ltr">{financeAmount(account.amount)} {account.currency}</bdi></dd></div>
                </dl>
                <Link className="finance-primary" href={href('reports', `&account=${encodeURIComponent(account.id)}`)}>كشف الحساب</Link>
              </FinanceDialog>
            </div>
          </li>
        ))}
      </ul> : <Empty>لا توجد خزائن متاحة للعرض.</Empty>}
    </section>
  );
}

function EntryList({ entries, canReverse }: { entries: FinanceEntry[]; canReverse: boolean }) {
  return (
    <div className="-mx-4 overflow-x-auto rounded-b-[10px] sm:-mx-5">
      <table className="finance-row-table">
        <thead><tr>
          {['البيان', 'الحسابات', 'التاريخ', 'المبلغ', 'الحالة', 'التفاصيل'].map((title) => <th key={title} scope="col">{title}</th>)}
        </tr></thead>
        <tbody>{entries.map((entry) => (
          <tr key={entry.id}>
            <td className="min-w-40"><strong className="text-navy">{entry.description}</strong><small className="block text-xs text-ink-muted">قيد رقم {entry.number}</small></td>
            <td className="min-w-28">{entry.lines?.slice(0, 2).map((line) => line.account).join(' · ') || '—'}</td>
            <td className="whitespace-nowrap"><bdi dir="ltr">{entry.entry_date}</bdi></td>
            <td className="whitespace-nowrap font-bold text-navy"><bdi dir="ltr">{financeAmount(String(entry.amount))} {entry.currency}</bdi></td>
            <td>{entry.reversed ? <Badge tone="gray">أُلغيت</Badge> : entry.reverses_id ? <Badge tone="red">قيد عكسي</Badge> : <Badge tone="green">مسجلة</Badge>}</td>
            <td>
              <FinanceDialog title={`تفاصيل القيد رقم ${entry.number}`} trigger="عرض التفاصيل"
                triggerLabel={`عرض تفاصيل القيد رقم ${entry.number}`}
                triggerClass="min-h-10 whitespace-nowrap text-xs font-bold text-gold-700 hover:underline">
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
            </td>
          </tr>
        ))}</tbody>
      </table>
    </div>
  );
}

export function RecentEntries({ entries, canReverse, showAll }: { entries: FinanceEntry[]; canReverse: boolean; showAll: boolean }) {
  const visible = showAll ? entries : entries.slice(0, 5);
  return (
    <section id="finance-recent" className="finance-panel scroll-mt-24 !pb-0" aria-labelledby="finance-recent-title">
      <div className="finance-section-heading">
        <div><h2 id="finance-recent-title">{showAll ? 'سجل العمليات' : 'آخر العمليات'}</h2><p>أحدث الحركات المسجلة في الدفاتر.</p></div>
        {!showAll ? <Link href={href('treasuries', '#finance-recent')} className="inline-flex min-h-9 items-center gap-1 text-sm font-bold text-gold-700 hover:underline">
          عرض سجل العمليات<AcademyIcon name="chevron" size={16} />
        </Link> : null}
      </div>
      {visible.length ? <EntryList entries={visible} canReverse={canReverse} /> : <Empty>لا توجد عمليات للعرض.</Empty>}
    </section>
  );
}
