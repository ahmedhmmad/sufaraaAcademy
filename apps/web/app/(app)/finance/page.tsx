import { PdfDownload } from '@/components/PdfDownload';
import { notFound } from 'next/navigation';
import Link from 'next/link';
import { Card, Empty, Notice, btnGhost, btnGold } from '@/components/ui';
import { Section } from '@/components/PageKit';
import { cell, DataTable, field } from '@/components/ListKit';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { Payroll, type PayrollData } from './Payroll';
import { Advances, Rewards, type RA } from './RewardsAdvances';
import { Donations, type Donation } from './Donations';
import { Expenses } from './Expenses';
import { CenterPayroll } from './CenterPayroll';
import { AcademyTransfers, ExpenseWorkflows, FinanceFilters, RevenueWorkflows } from './Workflows';
import { financeAmount, type AcademyTransferData, type FinanceData } from '@/lib/finance-workflows';
import { UUID_RE } from '@/lib/uuid';
import { FinanceSetup, JournalForm, PeriodClose, SimpleMoney, type Account, type CenterOpt } from './FinanceForms';
import { FinanceLaunch } from './FinanceDialog';
import { FinanceFrame, OverviewActions, OverviewQueue, RecentEntries, TreasuryCards, type FinanceEntry, type LegacyExpenses } from './FinancePresentation';

const TYPE_AR: Record<string, string> = { asset: 'أصول', liability: 'التزامات', income: 'إيرادات', expense: 'مصروفات', equity: 'حقوق' };
const PRIMARY_TABS = ['revenue', 'expenses', 'payroll'];
const FINANCE_TABS = ['overview', 'transfers', 'expenses-legacy', 'donations', 'rewards', 'payroll-legacy', 'reports', 'tools'];

export default async function FinancePage({ searchParams }: { searchParams: Promise<Record<string, string | undefined>> }) {
  const filters = await searchParams;
  const tabParam = filters.tab;
  const { supabase, me } = await requireSession();
  const financeAccess = can(me, 'finance.read');
  if (!financeAccess && !can(me, 'payroll.read')) notFound();
  const academyAccess = centersWith(me, 'finance.read') === 'all';
  const tab = [...PRIMARY_TABS, ...FINANCE_TABS].find((key) => key === tabParam) ?? (financeAccess ? 'overview' : 'payroll');
  if (PRIMARY_TABS.includes(tab)) {
    const validDate = (value?: string) => value && /^\d{4}-\d{2}-\d{2}$/.test(value) &&
      Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value ? value : null;
    const { data: workflowData, error: workflowError } = await supabase.rpc('finance_workflows', {
      p_tab: filters.center === 'academy' && (tab === 'revenue' || tab === 'expenses') ? `academy-${tab}` : tab,
      p_center: filters.center && UUID_RE.test(filters.center) ? filters.center : null,
      p_from: validDate(filters.from), p_to: validDate(filters.to), p_currency: filters.currency || null, p_status: filters.status || null,
    });
    if (workflowError) throw new Error(workflowError.message);
    const data = workflowData as FinanceData;
    const filter = <FinanceFilters key={JSON.stringify(filters)} tab={tab} data={data} values={filters} />;
    return (
      <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess}>
        {tab === 'revenue' ? <RevenueWorkflows data={data} filter={filter} openRecord={filters.action === 'record'} /> : null}
        {tab === 'expenses' ? <ExpenseWorkflows data={data} filter={filter} openRequest={filters.action === 'request'} /> : null}
        {tab === 'payroll' ? <CenterPayroll data={data} filter={filter} /> : null}
      </FinanceFrame>
    );
  }

  if (tab === 'transfers') {
    if (!academyAccess) notFound();
    const { data, error } = await supabase.rpc('finance_academy_transfer_data');
    if (error) throw new Error(error.message);
    return <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess}>
      <AcademyTransfers data={data as AcademyTransferData} openRecord={filters.action === 'record'} />
    </FinanceFrame>;
  }
  if (!financeAccess) notFound();

  const canDonate = can(me, 'donations.record');
  const canPost = can(me, 'finance.post_entry');
  if (tab === 'overview') {
    const [overview, revenueResult, expensesResult, payrollResult, legacyExpenses, rewards] = await Promise.all([
      supabase.rpc('finance_overview', { p_limit: 100 }),
      supabase.rpc('finance_workflows', { p_tab: 'revenue' }),
      supabase.rpc('finance_workflows', { p_tab: 'expenses' }),
      supabase.rpc('finance_workflows', { p_tab: 'payroll', p_status: 'submitted' }),
      supabase.rpc('expenses_data'),
      supabase.rpc('rewards_advances_data'),
    ]);
    if (overview.error) throw new Error(overview.error.message);
    const { accounts, entries, centers } = overview.data as { accounts: Account[]; entries: FinanceEntry[]; centers: CenterOpt[] };
    const revenue = revenueResult.data as FinanceData | null;
    const expenses = expensesResult.data as FinanceData | null;
    const payroll = payrollResult.data as FinanceData | null;
    const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
    const academyBalances = revenue?.academy_cashboxes ?? [];
    const balances = [
      ...academyBalances,
      ...treasuries.filter((a) => a.center !== null).map((a) => ({
        id: a.id, name: a.name, center: a.center!, amount: String(a.balance), currency: a.currency, canDisburse: a.can_disburse,
      })),
    ];
    const canRecord = revenue?.academy?.can_record || revenue?.centers.some((c) => c.can_record);
    return (
      <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess}
        action={canRecord ? <Link href="/finance?tab=revenue&action=record" className={btnGold}>تسجيل إيراد</Link> : null}>
        {revenueResult.error ? <Notice kind="error">تعذّر تحميل بيانات الإيرادات ورصيد خزينة الأكاديمية.</Notice> : null}
        <TreasuryCards balances={balances} />
        {canPost && !treasuries.length ? <FinanceLaunch label="إعداد دليل العملة" icon="settings"><FinanceSetup centers={centers} /></FinanceLaunch> : null}
        <div className="grid items-start gap-4 lg:grid-cols-2">
          <OverviewQueue expenses={expenses} payroll={payroll} legacyExpenses={legacyExpenses.data as LegacyExpenses | null}
            rewards={rewards.data as RA | null} />
          <OverviewActions revenue={revenue} expenses={expenses} canDonate={canDonate}
            canTransfer={academyAccess && !!revenue?.academy?.can_record && academyBalances.length > 1} />
        </div>
        <RecentEntries entries={entries} canReverse={can(me, 'finance.reverse')} />
      </FinanceFrame>
    );
  }

  const { data, error } = await supabase.rpc('finance_overview', { p_limit: 1 });
  if (error) throw new Error(error.message);
  const { accounts, centers } = data as { accounts: Account[]; centers: CenterOpt[] };
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
  const [donationsResult, rewardsResult, studentsResult, payrollResult, expensesResult, closedResult] = await Promise.all([
    tab === 'donations' ? supabase.rpc('list_donations') : null,
    tab === 'rewards' ? supabase.rpc('rewards_advances_data') : null,
    tab === 'rewards' ? supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('status', 'active').limit(5000) : null,
    tab === 'payroll-legacy' ? supabase.rpc('payroll_data') : null,
    tab === 'expenses-legacy' ? supabase.rpc('expenses_data') : null,
    tab === 'tools' && can(me, 'finance.close_period') ? supabase.rpc('list_closed_periods') : null,
  ]);
  const tabError = [donationsResult, rewardsResult, studentsResult, payrollResult, expensesResult, closedResult].find((result) => result?.error)?.error;
  if (tabError) throw new Error(tabError.message);
  const ra = rewardsResult?.data as RA | undefined;
  const students = ((studentsResult?.data ?? []) as unknown as { id: string; profiles: { full_name: string } | null }[])
    .map((s) => ({ id: s.id, name: s.profiles?.full_name ?? '' })).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const ex = (expensesResult?.data ?? { expenses: [], can_decide: false, can_pay: false }) as LegacyExpenses;

  return (
    <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess}>
      {tab === 'expenses-legacy' ? (
        <Section title="المصروفات السابقة">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            {ex.expenses.length ? <Expenses expenses={ex.expenses} requests={[]} status={filters.status} accounts={accounts} centers={[]} canDecide={ex.can_decide} canPay={ex.can_pay} /> : <Empty>لا توجد مصروفات سابقة.</Empty>}
          </div>
        </Section>
      ) : null}

      {tab === 'donations' ? (
        <Donations donations={(donationsResult?.data ?? []) as Donation[]} accounts={accounts} canRecord={canDonate} openRecord={filters.action === 'record'} />
      ) : null}

      {tab === 'rewards' && ra ? (
        <div className="space-y-6">
          <Section title="مكافآت الطلاب" subtitle="اقتراح، ثم موافقة، ثم صرف">
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              <Rewards data={ra} accounts={accounts} students={students}
                canPropose={can(me, 'rewards.propose') || me.available_roles.includes('teacher')} status={filters.status} />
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

      {tab === 'payroll-legacy' && payrollResult?.data ? (
        <Section title="الرواتب" subtitle="إعداد الكشف، ثم اعتماده، ثم الصرف">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <Payroll data={payrollResult.data as PayrollData} accounts={accounts} />
          </div>
        </Section>
      ) : null}

      {tab === 'reports' ? <FinanceReports accounts={accounts} /> : null}

      {tab === 'tools' && canPost && treasuries.length ? (
        <FinanceLaunch label="تسجيل حركة دفترية مباشرة" icon="wallet"
          description="للاستلام أو الصرف المباشر أو النقل بالقيد الدفتري. استخدم تبويبي الإيرادات والمصروفات لتسجيل السندات.">
          <SimpleMoney accounts={accounts} />
        </FinanceLaunch>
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
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card"><PeriodClose closed={(closedResult?.data ?? []) as { year: number; month: number }[]} /></div>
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
                    <td className={`${cell} tabular-nums`}><span dir="ltr">{financeAmount(String(a.balance))} {a.currency}</span></td>
                  </tr>
                ))}
              </DataTable>
            ) : (
              <Empty>لا حسابات بعد.</Empty>
            )}
          </Section>
        </div>
      ) : null}
    </FinanceFrame>
  );
}

function FinanceReports({ accounts }: { accounts: Account[] }) {
  return (
    <div className="grid items-start gap-4 lg:grid-cols-2 xl:grid-cols-3">
      <Card title="التقرير المالي">
        <form action="/finance-print" target="_blank" className="space-y-4">
          <p className="text-sm text-ink-muted">الإيرادات والمصروفات لكل عملة خلال الفترة المختارة.</p>
          <ReportDates />
          <div className="flex flex-wrap gap-2">
            <button type="submit" className={btnGhost}>عرض PDF</button>
            <PdfDownload path="/finance-print" withForm label="تنزيل PDF" />
            <button type="submit" name="kind" value="report" formAction="/finance-excel" formTarget="_self" className={btnGhost}>تنزيل Excel</button>
          </div>
        </form>
      </Card>
      <Card title="قائمة المتبرعين">
        <form action="/finance-excel" className="space-y-4">
          <input type="hidden" name="kind" value="donors" />
          <p className="text-sm text-ink-muted">بيانات المتبرعين خلال الفترة المختارة.</p>
          <ReportDates />
          <button className={btnGhost}>تنزيل Excel</button>
        </form>
      </Card>
      <Card title="كشف حساب أو خزينة">
        <form action="/finance-excel" className="space-y-4">
          <input type="hidden" name="kind" value="statement" />
          <p className="text-sm text-ink-muted">الرصيد الافتتاحي والحركات والرصيد بعد كل حركة.</p>
          <label className="block text-sm font-bold text-gold-700">الحساب
            <select name="account" required className={`${field} block w-full`}>
              <option value="">اختر الحساب</option>
              {accounts.map((a) => <option key={a.id} value={a.id}>{a.name} ({a.currency})</option>)}
            </select>
          </label>
          <ReportDates />
          <button className={btnGhost}>تنزيل Excel</button>
        </form>
      </Card>
    </div>
  );
}

function ReportDates() {
  return (
    <div className="grid gap-3 sm:grid-cols-2">
      <label className="text-sm font-bold text-gold-700">من تاريخ <input type="date" name="from" className={`${field} block w-full min-w-0`} /></label>
      <label className="text-sm font-bold text-gold-700">إلى تاريخ <input type="date" name="to" className={`${field} block w-full min-w-0`} /></label>
    </div>
  );
}
