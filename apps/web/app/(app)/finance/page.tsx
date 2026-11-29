import { PdfDownload } from '@/components/PdfDownload';
import { notFound } from 'next/navigation';
import { Badge, Empty } from '@/components/ui';
import { Kpi, Section, TabBar } from '@/components/PageKit';
import { cell, DataTable, field, ListHeader } from '@/components/ListKit';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { Payroll, type PayrollData } from './Payroll';
import { Advances, Rewards, type RA } from './RewardsAdvances';
import { Donations, type Donation } from './Donations';
import { Expenses, type Expense } from './Expenses';
import { CenterPayroll } from './CenterPayroll';
import { AcademyTransfers, ExpenseWorkflows, FinanceFilters, RevenueWorkflows } from './Workflows';
import type { AcademyTransferData, FinanceData } from '@/lib/finance-workflows';
import { UUID_RE } from '@/lib/uuid';
import { FinanceSetup, JournalForm, PeriodClose, ReverseEntry, SimpleMoney, type Account, type CenterOpt } from './FinanceForms';

interface Entry {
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

const TYPE_AR: Record<string, string> = { asset: 'أصول', liability: 'التزامات', income: 'إيرادات', expense: 'مصروفات', equity: 'حقوق' };
const money = (n: number, c: string) => `${Number(n).toLocaleString('en-US', { maximumFractionDigits: 3 })} ${c}`;

const PRIMARY_TABS: [string, string][] = [
  ['revenue', 'الإيرادات'], ['expenses', 'المصروفات وسندات الصرف'], ['payroll', 'الرواتب'],
];
const TOOLS_TABS: [string, string][] = [
  ['overview', 'الخزائن والعمليات'], ['transfers', 'تحويلات الخزينة'], ['expenses-legacy', 'المصروفات السابقة'], ['donations', 'التبرعات'],
  ['rewards', 'المكافآت والسلف'], ['payroll-legacy', 'إعدادات الرواتب السابقة'], ['reports', 'التقارير'], ['tools', 'أدوات المحاسب'],
];

function FinanceNavigation({ tab, academyAccess }: { tab: string; academyAccess: boolean }) {
  return <>
    <TabBar base="/finance" tabs={PRIMARY_TABS} current={tab} label="أبواب المالية" />
    <details open={TOOLS_TABS.some(([key]) => key === tab)}>
      <summary className="cursor-pointer text-sm font-bold text-navy">الخزائن والتقارير والإعدادات</summary>
      <div className="mt-3"><TabBar base="/finance" tabs={TOOLS_TABS.filter(([key]) => key !== 'transfers' || academyAccess)} current={tab} label="أدوات المالية" /></div>
    </details>
  </>;
}
export default async function FinancePage({ searchParams }: { searchParams: Promise<Record<string, string | undefined>> }) {
  const filters = await searchParams;
  const tabParam = filters.tab;
  const { supabase, me } = await requireSession();
  if (!can(me, 'finance.read') && !can(me, 'payroll.read')) notFound();
  const academyAccess = centersWith(me, 'finance.read') === 'all';
  const tab = [...PRIMARY_TABS, ...TOOLS_TABS].find(([key]) => key === tabParam)?.[0] ?? 'revenue';
  if (PRIMARY_TABS.some(([key]) => key === tab)) {
    const validDate = (value?: string) => value && /^\d{4}-\d{2}-\d{2}$/.test(value) &&
      Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value ? value : null;
    const { data: workflowData, error: workflowError } = await supabase.rpc('finance_workflows', {
      p_tab: filters.center === 'academy' && (tab === 'revenue' || tab === 'expenses') ? `academy-${tab}` : tab,
      p_center: filters.center && UUID_RE.test(filters.center) ? filters.center : null,
      p_from: validDate(filters.from), p_to: validDate(filters.to), p_currency: filters.currency || null, p_status: filters.status || null,
    });
    if (workflowError) throw new Error(workflowError.message);
    const data = workflowData as FinanceData;
    return <div dir="rtl" className="space-y-6">
      <ListHeader title="المالية" />
      <FinanceNavigation tab={tab} academyAccess={academyAccess} />
      <FinanceFilters key={tab} tab={tab} data={data} values={filters} />
      {tab === 'revenue' ? <RevenueWorkflows data={data} /> : null}
      {tab === 'expenses' ? <ExpenseWorkflows data={data} /> : null}
      {tab === 'payroll' ? <CenterPayroll data={data} /> : null}
    </div>;
  }

  if (tab === 'transfers') {
    if (!academyAccess) notFound();
    const { data, error } = await supabase.rpc('finance_academy_transfer_data');
    if (error) throw new Error(error.message);
    return <div dir="rtl" className="space-y-6">
      <ListHeader title="المالية" />
      <FinanceNavigation tab={tab} academyAccess={academyAccess} />
      <AcademyTransfers data={data as AcademyTransferData} />
    </div>;
  }
  if (!can(me, 'finance.read')) notFound();
  const { data, error } = await supabase.rpc('finance_overview', { p_limit: 100 });
  if (error) throw new Error(error.message);
  const { accounts, entries, centers } = data as { accounts: Account[]; entries: Entry[]; centers: CenterOpt[] };
  const canPost = can(me, 'finance.post_entry');
  const { data: don } = await supabase.rpc('list_donations');
  const { data: raData } = await supabase.rpc('rewards_advances_data');
  const ra = raData as RA;
  const { data: studs } = await supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('status', 'active').limit(5000);
  const students = ((studs ?? []) as unknown as { id: string; profiles: { full_name: string } | null }[]).map((s) => ({ id: s.id, name: s.profiles?.full_name ?? '' })).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const { data: payData } = await supabase.rpc('payroll_data');
  const { data: exp } = await supabase.rpc('expenses_data');
  const ex = (exp ?? { expenses: [], requests: [], can_decide: false, can_pay: false }) as { expenses: Expense[]; can_decide: boolean; can_pay: boolean };
  const { data: closed } = await supabase.rpc('list_closed_periods');
  const canReverse = can(me, 'finance.reverse');
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
  const pendingExp = ex.expenses.filter((x) => x.status === 'pending').length;
  const toPayExp = ex.expenses.filter((x) => x.status === 'approved').length;
  const pendingRew = ra.rewards.filter((x) => (x as { status: string }).status === 'proposed').length;
  const toPayRew = ra.rewards.filter((x) => (x as { status: string }).status === 'approved').length;


  return (
    <div dir="rtl" className="space-y-6">
      <ListHeader title="المالية" />

      {/* أرصدة الخزائن أولاً: أهم ما يراه المحاسب */}
      {tab === 'overview' && treasuries.length ? (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {treasuries.map((a, i) => (
            <Kpi key={a.id} label={a.name} value={Number(a.balance).toLocaleString('en-US', { maximumFractionDigits: 3 })} unit={a.currency} hint={a.can_disburse ? a.center ?? 'خزينة الأكاديمية' : 'الصرف موقوف'} icon="clipboard" accent={(['navy', 'gold', 'green', 'info'] as const)[i % 4]!} />
          ))}
        </div>
      ) : null}

      {tab === 'overview' && (pendingExp || pendingRew || toPayExp || toPayRew) ? (
        <div className="flex flex-wrap gap-2 rounded-2xl border border-gold bg-gold-soft px-4 py-3 text-sm font-bold text-navy">
          {pendingExp ? <a href="/finance?tab=expenses-legacy" className="hover:underline">{pendingExp} مصروف بانتظار الموافقة</a> : null}
          {toPayExp ? <a href="/finance?tab=expenses-legacy" className="hover:underline">· {toPayExp} مصروف معتمد بانتظار الصرف</a> : null}
          {pendingRew ? <a href="/finance?tab=rewards" className="hover:underline">· {pendingRew} مكافأة مقترحة</a> : null}
          {toPayRew ? <a href="/finance?tab=rewards" className="hover:underline">· {toPayRew} مكافأة بانتظار الصرف</a> : null}
        </div>
      ) : null}

      <FinanceNavigation tab={tab} academyAccess={academyAccess} />

      {tab === 'overview' ? (
        <div className="space-y-6">
          {canPost && !treasuries.length ? (
            <Section title="ابدأ من هنا" subtitle="اكتب رمز عملتك ثم اضغط «إعداد دليل العملة»، فتُنشأ الخزينة المركزية وبنود الوارد والصرف">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                <FinanceSetup centers={centers} />
              </div>
            </Section>
          ) : null}
          {canPost && treasuries.length ? (
            <Section title="تسجيل عملية" subtitle="وارد أو منصرف من خزينة">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                <SimpleMoney accounts={accounts} />
              </div>
            </Section>
          ) : null}
          <Section title="آخر العمليات">
            {entries.length ? (
              <DataTable head={['التاريخ', 'البيان', 'المبلغ', 'بواسطة', '']}>
                {entries.map((e) => (
                  <tr key={e.id} className="hover:bg-paper">
                    <td className={`${cell} tabular-nums`}>{e.entry_date}</td>
                    <td className={cell}>{e.description}</td>
                    <td className={`${cell} font-bold tabular-nums text-navy`}><span dir="ltr">{money(e.amount, e.currency)}</span></td>
                    <td className={cell}>{e.posted_by ?? '—'}</td>
                    <td className={cell}>{e.reversed ? <Badge tone="gray">أُلغيت</Badge> : e.reverses_id ? <Badge tone="red">قيد إلغاء</Badge> : canReverse ? <ReverseEntry id={e.id} /> : null}</td>
                  </tr>
                ))}
              </DataTable>
            ) : (
              <Empty>لا عمليات بعد.</Empty>
            )}
          </Section>
        </div>
      ) : null}

      {tab === 'expenses-legacy' ? (
        <Section title="المصروفات السابقة">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            {ex.expenses.length ? <Expenses expenses={ex.expenses} requests={[]} accounts={accounts} centers={[]} canDecide={ex.can_decide} canPay={ex.can_pay} /> : <Empty>لا توجد مصروفات سابقة.</Empty>}
          </div>
        </Section>
      ) : null}

      {tab === 'donations' ? (
        <Section title="التبرعات" subtitle="النقدي بقيد تلقائي وإيصال مرقّم، والعيني بقيمة تقديرية">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <Donations donations={(don ?? []) as Donation[]} accounts={accounts} canRecord={can(me, 'donations.record')} />
          </div>
        </Section>
      ) : null}

      {tab === 'rewards' ? (
        <div className="space-y-6">
          <Section title="مكافآت الطلاب" subtitle="اقتراح، ثم موافقة، ثم صرف">
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              <Rewards data={ra} accounts={accounts} students={students} />
            </div>
          </Section>
          {ra.can_pay && treasuries.some((a) => a.can_disburse) ? (
            <Section title="سلف الموظفين" subtitle="تُخصم أقساطها من الرواتب">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                <Advances data={ra} accounts={accounts} />
              </div>
            </Section>
          ) : null}
        </div>
      ) : null}

      {tab === 'payroll-legacy' && payData ? (
        <Section title="الرواتب" subtitle="إعداد الكشف، ثم اعتماده، ثم الصرف">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <Payroll data={payData as PayrollData} accounts={accounts} />
          </div>
        </Section>
      ) : null}

      {tab === 'reports' ? (
        <div className="grid gap-6 lg:grid-cols-2">
          <Section title="التقرير المالي والمتبرعون" subtitle="لفترة تختارها؛ كل عملة في صفحة أو ورقة">
            <form action="/finance-print" target="_blank" className="space-y-3 rounded-2xl border border-line bg-white p-5 shadow-card">
              <div className="flex flex-wrap gap-3">
                <label className="text-sm font-bold text-gold-700">من : <input type="date" name="from" className={`${field} ms-1`} /></label>
                <label className="text-sm font-bold text-gold-700">إلى : <input type="date" name="to" className={`${field} ms-1`} /></label>
              </div>
              <div className="flex flex-wrap gap-2">
                <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">التقرير المالي PDF</button>
                <PdfDownload path="/finance-print" withForm label="تنزيل التقرير المالي PDF" />
                <button type="submit" name="kind" value="report" formAction="/finance-excel" formTarget="_self" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">التقرير المالي Excel</button>
                <button type="submit" name="kind" value="donors" formAction="/finance-excel" formTarget="_self" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">المتبرعون Excel</button>
              </div>
            </form>
          </Section>
          <Section title="كشف حساب أو خزينة" subtitle="الرصيد الافتتاحي ثم كل قيد بالرصيد بعده">
            <form action="/finance-excel" className="space-y-3 rounded-2xl border border-line bg-white p-5 shadow-card">
              <input type="hidden" name="kind" value="statement" />
              <label className="block text-sm font-bold text-gold-700">
                الحساب :
                <select name="account" required className={`${field} ms-1 min-w-56`}>
                  {accounts.map((a) => <option key={a.id} value={a.id}>{a.name} ({a.currency})</option>)}
                </select>
              </label>
              <div className="flex flex-wrap gap-3">
                <label className="text-sm font-bold text-gold-700">من : <input type="date" name="from" className={`${field} ms-1`} /></label>
                <label className="text-sm font-bold text-gold-700">إلى : <input type="date" name="to" className={`${field} ms-1`} /></label>
              </div>
              <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">كشف الحساب Excel</button>
            </form>
          </Section>
        </div>
      ) : null}

      {tab === 'tools' ? (
        <div className="space-y-6">
          {canPost ? (
            <Section title="إعداد دليل عملة">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card"><FinanceSetup centers={centers} /></div>
            </Section>
          ) : null}
          {can(me, 'finance.close_period') ? (
            <Section title="إقفال الفترات">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card"><PeriodClose closed={(closed ?? []) as { year: number; month: number }[]} /></div>
            </Section>
          ) : null}
          {canPost && accounts.length ? (
            <Section title="قيد يدوي">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card"><JournalForm accounts={accounts} /></div>
            </Section>
          ) : null}
          <Section title="دليل الحسابات">
            {accounts.length ? (
              <DataTable head={['الرمز', 'الحساب', 'النوع', 'المركز', 'الرصيد']}>
                {accounts.map((a) => (
                  <tr key={a.id} className="hover:bg-paper">
                    <td className={`${cell} text-xs`}><span dir="ltr">{a.code}</span></td>
                    <td className={`${cell} font-bold`}>{a.name}</td>
                    <td className={cell}>{TYPE_AR[a.type]}</td>
                    <td className={cell}>{a.center ?? 'المركزية'}</td>
                    <td className={`${cell} tabular-nums`}><span dir="ltr">{money(a.balance, a.currency)}</span></td>
                  </tr>
                ))}
              </DataTable>
            ) : (
              <Empty>لا حسابات بعد.</Empty>
            )}
          </Section>
        </div>
      ) : null}
    </div>
  );
}
