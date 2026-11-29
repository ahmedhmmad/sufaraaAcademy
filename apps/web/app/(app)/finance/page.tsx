import { PdfDownload } from '@/components/PdfDownload';
import { notFound, redirect } from 'next/navigation';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { AcademyIcon, type AcademyIconName } from '@/components/AcademyIcon';
import { Icon } from '@/components/icons';
import { Empty, Notice, btnGhost } from '@/components/ui';
import { Section } from '@/components/PageKit';
import { cell, DataTable, field } from '@/components/ListKit';
import { can, centersWith, studentsView } from '@/lib/me';
import { getRoleTitles } from '@/lib/server/role-titles';
import { RoleSwitcher } from '@/components/RoleSwitcher';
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
import { FinanceDialog, FinanceLaunch } from './FinanceDialog';
import { FinanceFrame, FinanceTile, OverviewFinancialCards, OverviewActions, OverviewQueue, RecentEntries, TreasuryCards, type FinanceEntry, type FinanceOperator, type LegacyExpenses } from './FinancePresentation';

const TYPE_AR: Record<string, string> = { asset: 'أصول', liability: 'التزامات', income: 'إيرادات', expense: 'مصروفات', equity: 'حقوق' };
const PRIMARY_TABS = ['revenue', 'expenses', 'payroll'];
const FINANCE_TABS = ['overview', 'treasuries', 'transfers', 'expenses-legacy', 'rewards', 'payroll-legacy', 'reports', 'tools'];

export default async function FinancePage({ searchParams }: { searchParams: Promise<Record<string, string | undefined>> }) {
  const filters = await searchParams;
  const tabParam = filters.tab;
  const { supabase, me } = await requireSession();
  const financeAccess = can(me, 'finance.read');
  if (!financeAccess && !can(me, 'payroll.read')) notFound();
  if (tabParam === 'donations' && financeAccess) redirect(`/finance?tab=revenue${filters.action === 'record' ? '&action=donation' : ''}#finance-donations-section`);
  const canDonate = can(me, 'donations.record');
  const academyAccess = centersWith(me, 'finance.read') === 'all';
  const [roleTitles, notificationResult] = await Promise.all([getRoleTitles(supabase), supabase.rpc('unread_notification_count')]);
  const roles = me.available_roles.map((role) => ({ key: role, label: roleTitles[role] ?? role }));
  const operator: FinanceOperator = {
    name: me.profile.full_name,
    role: roles.find((role) => role.key === me.active_role)?.label ?? 'حساب الأكاديمية',
    date: new Intl.DateTimeFormat('ar-EG', { timeZone: 'Africa/Cairo', dateStyle: 'full' }).format(new Date()),
    notifications: typeof notificationResult.data === 'number' ? notificationResult.data : 0,
    studentSearch: studentsView(me) !== 'none',
    roleSwitcher: roles.length > 1 && me.active_role ? <RoleSwitcher options={roles} active={me.active_role} /> : undefined,
  };
  const tab = [...PRIMARY_TABS, ...FINANCE_TABS].find((key) => key === tabParam) ?? (financeAccess ? 'overview' : 'payroll');
  if (PRIMARY_TABS.includes(tab)) {
    const validDate = (value?: string) => value && /^\d{4}-\d{2}-\d{2}$/.test(value) &&
      Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value ? value : null;
    const [workflowResult, donationsResult, overviewResult] = await Promise.all([supabase.rpc('finance_workflows', {
      p_tab: filters.center === 'academy' && (tab === 'revenue' || tab === 'expenses') ? `academy-${tab}` : tab,
      p_center: filters.center && UUID_RE.test(filters.center) ? filters.center : null,
      p_from: validDate(filters.from), p_to: validDate(filters.to), p_currency: filters.currency || null, p_status: filters.status || null,
    }),
      tab === 'revenue' && financeAccess ? supabase.rpc('list_donations') : null,
      tab === 'revenue' && financeAccess && canDonate ? supabase.rpc('finance_overview', { p_limit: 1 }) : null,
    ]);
    if (workflowResult.error) throw new Error(workflowResult.error.message);
    const data = workflowResult.data as FinanceData;
    const donationAccounts = (overviewResult?.data as { accounts: Account[] } | null)?.accounts ?? [];
    const donations = (donationsResult?.data ?? []) as Donation[];
    const filter = <FinanceFilters key={JSON.stringify(filters)} tab={tab} data={data} values={filters} />;
    return (
      <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess} operator={operator}>
        {tab === 'revenue' ? <>
          {financeAccess ? <Link href="#finance-donations-section" className={btnGhost}>التبرعات</Link> : null}
          <RevenueWorkflows data={data} filter={filter} openRecord={filters.action === 'record'} />
          {financeAccess ? <div id="finance-donations-section" className="scroll-mt-24">
            <h2 className="mb-2 text-base font-extrabold text-navy">التبرعات ضمن الإيرادات</h2>
            {donationsResult?.error || overviewResult?.error ? <Notice kind="error">تعذّر تحميل بعض بيانات التبرعات.</Notice> : null}
            <Donations donations={donations} accounts={donationAccounts} canRecord={canDonate && !overviewResult?.error} openRecord={filters.action === 'donation'} />
          </div> : null}
        </> : null}
        {tab === 'expenses' ? <ExpenseWorkflows data={data} filter={filter} openRequest={filters.action === 'request'} /> : null}
        {tab === 'payroll' ? <CenterPayroll data={data} filter={filter} /> : null}
      </FinanceFrame>
    );
  }

  if (tab === 'transfers') {
    if (!academyAccess) notFound();
    const { data, error } = await supabase.rpc('finance_academy_transfer_data');
    if (error) throw new Error(error.message);
    return <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess} operator={operator}>
      <AcademyTransfers data={data as AcademyTransferData} openRecord={filters.action === 'record'} />
    </FinanceFrame>;
  }
  if (!financeAccess) notFound();

  const canPost = can(me, 'finance.post_entry');
  if (tab === 'overview' || tab === 'treasuries') {
    const [overview, revenueResult, expensesResult, payrollResult, legacyExpenses, rewards, donations] = await Promise.all([
      supabase.rpc('finance_overview', { p_limit: 100 }),
      supabase.rpc('finance_workflows', { p_tab: 'revenue' }),
      tab === 'overview' ? supabase.rpc('finance_workflows', { p_tab: 'expenses' }) : null,
      tab === 'overview' ? supabase.rpc('finance_workflows', { p_tab: 'payroll', p_status: 'submitted' }) : null,
      tab === 'overview' ? supabase.rpc('expenses_data') : null,
      tab === 'overview' ? supabase.rpc('rewards_advances_data') : null,
      tab === 'overview' ? supabase.rpc('list_donations') : null,
    ]);
    if (overview.error) throw new Error(overview.error.message);
    const { accounts, entries, centers } = overview.data as { accounts: Account[]; entries: FinanceEntry[]; centers: CenterOpt[] };
    const revenue = revenueResult.data as FinanceData | null;
    const expenses = (expensesResult?.data ?? null) as FinanceData | null;
    const payroll = (payrollResult?.data ?? null) as FinanceData | null;
    const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
    const academyBalances = revenue?.academy_cashboxes ?? [];
    const centerBalances = treasuries.filter((a) => a.center !== null).map((a) => ({
      id: a.id, name: a.name, center: a.center!, amount: String(a.balance), currency: a.currency, canDisburse: a.can_disburse,
    }));
    const activeCenters = centerBalances.filter((account) => account.canDisburse !== false);
    const canRecord = revenue?.academy?.can_record || revenue?.centers.some((c) => c.can_record);
    const canTransfer = academyAccess && !!revenue?.academy?.can_record && academyBalances.length > 1;
    const canDirect = canPost && treasuries.length > 0;
    const canRegister = canRecord || canTransfer || canDirect;
    const allTreasuries = tab === 'treasuries';

    const registerChoices = (
      <div className="grid gap-3 sm:grid-cols-3">
        {canRecord ? <Link href="/finance?tab=revenue&action=record" className="finance-quick-item">
          <FinanceTile icon="money" label="تسجيل إيراد" description="استلام مبلغ في الخزينة" />
        </Link> : null}
        {canDirect ? <Link href="/finance?tab=tools&action=direct" className="finance-quick-item">
          <FinanceTile icon="wallet" label="حركة دفترية مباشرة" description="استلام أو صرف أو نقل بالقيد" />
        </Link> : null}
        {canTransfer ? <Link href="/finance?tab=transfers&action=record" className="finance-quick-item">
          <FinanceTile icon="transfer" label="نقل بين صندوقين" description="تحويل داخل خزينة الأكاديمية" />
        </Link> : null}
      </div>
    );
    return (
      <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess} operator={operator}
        action={canRegister ? (
          <FinanceDialog title="تسجيل عملية" description="اختر نوع العملية التي تريد تسجيلها." triggerClass="finance-primary"
            trigger={<>{Icon.plus('h-4 w-4')}تسجيل عملية</>}>
            {registerChoices}
          </FinanceDialog>
        ) : null}>
        {revenueResult.error ? <Notice kind="error">تعذّر تحميل بيانات الإيرادات ورصيد خزينة الأكاديمية.</Notice> : null}
        {allTreasuries ? <TreasuryCards balances={[...academyBalances, ...centerBalances]} showAll /> : <>
          <OverviewFinancialCards academyBalances={revenue?.academy_cashboxes} revenue={revenue} expenses={expenses}
            donations={donations?.error ? null : (donations?.data ?? []) as Donation[]} />
          {activeCenters.length ? <TreasuryCards balances={activeCenters} showAll={false} /> : null}
        </>}
        {canPost && !treasuries.length ? <FinanceLaunch label="إعداد دليل العملة" icon="settings"><FinanceSetup centers={centers} /></FinanceLaunch> : null}
        {!allTreasuries ? <div className="finance-action-grid">
          <OverviewQueue expenses={expenses} payroll={payroll} legacyExpenses={(legacyExpenses?.data ?? null) as LegacyExpenses | null}
            rewards={(rewards?.data ?? null) as RA | null} />
          <OverviewActions expenses={expenses} canDonate={canDonate} canPreparePayroll={!!payroll?.centers.some((c) => c.can_prepare)}
            register={canRegister ? <FinanceDialog title="تسجيل عملية" description="اختر نوع العملية التي تريد تسجيلها."
              triggerClass="finance-quick-item text-start" trigger={<FinanceTile icon="transfer" label="تسجيل عملية" description="استلام أو صرف مباشر أو نقل" />}>
              {registerChoices}
            </FinanceDialog> : undefined} />
        </div> : null}
        <RecentEntries entries={entries} canReverse={can(me, 'finance.reverse')} showAll={allTreasuries} />
      </FinanceFrame>
    );
  }

  const { data, error } = await supabase.rpc('finance_overview', { p_limit: 1 });
  if (error) throw new Error(error.message);
  const { accounts, centers } = data as { accounts: Account[]; centers: CenterOpt[] };
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
  const [rewardsResult, studentsResult, payrollResult, expensesResult, closedResult] = await Promise.all([
    tab === 'rewards' ? supabase.rpc('rewards_advances_data') : null,
    tab === 'rewards' ? supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('status', 'active').limit(5000) : null,
    tab === 'payroll-legacy' ? supabase.rpc('payroll_data') : null,
    tab === 'expenses-legacy' ? supabase.rpc('expenses_data') : null,
    tab === 'tools' && can(me, 'finance.close_period') ? supabase.rpc('list_closed_periods') : null,
  ]);
  const tabError = [rewardsResult, studentsResult, payrollResult, expensesResult, closedResult].find((result) => result?.error)?.error;
  if (tabError) throw new Error(tabError.message);
  const ra = rewardsResult?.data as RA | undefined;
  const students = ((studentsResult?.data ?? []) as unknown as { id: string; profiles: { full_name: string } | null }[])
    .map((s) => ({ id: s.id, name: s.profiles?.full_name ?? '' })).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const ex = (expensesResult?.data ?? { expenses: [], can_decide: false, can_pay: false }) as LegacyExpenses;

  return (
    <FinanceFrame tab={tab} academyAccess={academyAccess} financeAccess={financeAccess} operator={operator}>
      {tab === 'expenses-legacy' ? (
        <Section title="المصروفات السابقة">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            {ex.expenses.length ? <Expenses expenses={ex.expenses} requests={[]} status={filters.status} accounts={accounts} centers={[]} canDecide={ex.can_decide} canPay={ex.can_pay} /> : <Empty>لا توجد مصروفات سابقة.</Empty>}
          </div>
        </Section>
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

      {tab === 'reports' ? <FinanceReports accounts={accounts} selectedAccount={filters.account} /> : null}

      {tab === 'tools' && canPost && treasuries.length ? (
        <FinanceLaunch label="تسجيل حركة دفترية مباشرة" icon="wallet" initiallyOpen={filters.action === 'direct'}
          description="للاستلام أو الصرف المباشر أو النقل بالقيد الدفتري. استخدم تبويبي الإيرادات والمصروفات لتسجيل السندات.">
          <SimpleMoney accounts={accounts} />
        </FinanceLaunch>
      ) : null}
      {tab === 'tools' ? (
        <div className="space-y-3">
          {canPost ? (
            <FinanceTool title="إعداد دليل عملة" icon="money" description="أضف عملة وخزينة للأكاديمية أو أحد المراكز.">
              <FinanceSetup centers={centers} />
            </FinanceTool>
          ) : null}
          {can(me, 'finance.close_period') ? (
            <FinanceTool title="إقفال الفترات" icon="lock" description="أقفل شهرًا ماليًا أو أعد فتحه.">
              <PeriodClose closed={(closedResult?.data ?? []) as { year: number; month: number }[]} />
            </FinanceTool>
          ) : null}
          {canPost && accounts.length ? (
            <FinanceTool title="قيد يدوي" icon="edit" description="أدخل قيدًا مدينًا ودائنًا في دفتر الحسابات.">
              <JournalForm accounts={accounts} />
            </FinanceTool>
          ) : null}
          <FinanceTool title="دليل الحسابات" icon="book" description="راجع الحسابات وأرصدتها.">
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
          </FinanceTool>
        </div>
      ) : null}
    </FinanceFrame>
  );
}

function FinanceReports({ accounts, selectedAccount }: { accounts: Account[]; selectedAccount?: string }) {
  return (
    <div className="grid items-start gap-3.5 sm:grid-cols-2 xl:grid-cols-3">
      <FinanceReportCard title="التقرير المالي" icon="report">
        <form action="/finance-print" target="_blank" className="space-y-4">
          <p className="text-sm text-ink-muted">الإيرادات والمصروفات لكل عملة خلال الفترة المختارة.</p>
          <ReportDates />
          <div className="flex flex-wrap gap-2">
            <button type="submit" className={btnGhost}>عرض PDF</button>
            <PdfDownload path="/finance-print" withForm label="تنزيل PDF" />
            <button type="submit" name="kind" value="report" formAction="/finance-excel" formTarget="_self" className={btnGhost}>تنزيل Excel</button>
          </div>
        </form>
      </FinanceReportCard>
      <FinanceReportCard title="قائمة المتبرعين" icon="users">
        <form action="/finance-excel" className="space-y-4">
          <input type="hidden" name="kind" value="donors" />
          <p className="text-sm text-ink-muted">بيانات المتبرعين خلال الفترة المختارة.</p>
          <ReportDates />
          <button className={btnGhost}>تنزيل Excel</button>
        </form>
      </FinanceReportCard>
      <FinanceReportCard title="كشف حساب أو خزينة" icon="wallet">
        <form action="/finance-excel" className="space-y-4">
          <input type="hidden" name="kind" value="statement" />
          <p className="text-sm text-ink-muted">الرصيد الافتتاحي والحركات والرصيد بعد كل حركة.</p>
          <label className="block text-sm font-bold text-gold-700">الحساب
            <select name="account" defaultValue={accounts.some((account) => account.id === selectedAccount) ? selectedAccount : ''} required className={`${field} block w-full`}>
              <option value="">اختر الحساب</option>
              {accounts.map((a) => <option key={a.id} value={a.id}>{a.name} ({a.currency})</option>)}
            </select>
          </label>
          <ReportDates />
          <button className={btnGhost}>تنزيل Excel</button>
        </form>
      </FinanceReportCard>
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


function FinanceReportCard({ title, icon, children }: { title: string; icon: AcademyIconName; children: ReactNode }) {
  return (
    <section className="finance-panel">
      <span className="finance-treasury-icon mb-3"><AcademyIcon name={icon} /></span>
      <h2 className="mb-1 text-base font-extrabold text-navy">{title}</h2>
      {children}
    </section>
  );
}

function FinanceTool({ title, icon, description, children }: { title: string; icon: AcademyIconName; description: string; children: ReactNode }) {
  return (
    <details className="finance-panel group !p-0">
      <summary className="flex cursor-pointer list-none items-center gap-3 px-4 py-3 [&::-webkit-details-marker]:hidden">
        <span className="finance-treasury-icon"><AcademyIcon name={icon} size={18} /></span>
        <span className="flex-1"><strong className="block text-navy">{title}</strong><small className="block text-xs text-ink-muted">{description}</small></span>
        <span className="text-gold-700 group-open:-rotate-90"><AcademyIcon name="chevron" size={16} /></span>
      </summary>
      <div className="space-y-3 border-t border-line p-4">{children}</div>
    </details>
  );
}
