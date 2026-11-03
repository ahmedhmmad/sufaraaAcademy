import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { Payroll, type PayrollData } from './Payroll';
import { Advances, Rewards, type RA } from './RewardsAdvances';
import { Donations, type Donation } from './Donations';
import { Expenses, type Expense, type OpenRequest } from './Expenses';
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

/** المالية 9-1: الخزائن والحسابات والقيود (spec/27). كل مجموع لعملته، ولا جمع بين عملات (D7) */
export default async function FinancePage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'finance.read')) notFound();
  const { data, error } = await supabase.rpc('finance_overview', { p_limit: 100 });
  if (error) throw new Error(error.message);
  const { accounts, entries, centers } = data as { accounts: Account[]; entries: Entry[]; centers: CenterOpt[] };
  const canPost = can(me, 'finance.post_entry');
  const { data: don } = await supabase.rpc('list_donations');
  const { data: raData } = await supabase.rpc('rewards_advances_data');
  const ra = raData as RA;
  const { data: studs } = await supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('status', 'active').limit(1000);
  const students = ((studs ?? []) as unknown as { id: string; profiles: { full_name: string } | null }[]).map((s) => ({ id: s.id, name: s.profiles?.full_name ?? '' })).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const { data: payData } = await supabase.rpc('payroll_data');
  const { data: exp } = await supabase.rpc('expenses_data');
  const ex = (exp ?? { expenses: [], requests: [], can_decide: false, can_pay: false }) as { expenses: Expense[]; requests: OpenRequest[]; can_decide: boolean; can_pay: boolean };
  const { data: closed } = await supabase.rpc('list_closed_periods');
  const canReverse = can(me, 'finance.reverse');
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');

  return (
    <>
      <PageHeader title="المالية" subtitle="سجّل ما تستلمه وما تصرفه، والرصيد يُحسب تلقائياً" />
      <div className="space-y-5">
        <Card title="الخزائن">
          {treasuries.length ? (
            <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
              {treasuries.map((a) => (
                <div key={a.id} className="rounded-2xl border border-line bg-white p-5 shadow-card">
                  <div className="text-sm font-bold text-ink-muted">{a.name}</div>
                  <div className="mt-1 text-2xl font-extrabold tabular-nums text-primary-container" dir="ltr">{money(a.balance, a.currency)}</div>
                </div>
              ))}
            </div>
          ) : (
            <Empty>لا خزائن بعد.</Empty>
          )}
        </Card>

        {canPost && !treasuries.length ? (
          <Card title="ابدأ من هنا">
            <p className="mb-3 text-sm text-ink-muted">اكتب رمز عملتك ثم اضغط «إعداد دليل العملة»، فتُنشأ الخزينة المركزية وبنود الوارد والصرف.</p>
            <FinanceSetup centers={centers} />
          </Card>
        ) : null}
        {canPost && treasuries.length ? (
          <Card title="تسجيل عملية">
            <SimpleMoney accounts={accounts} />
          </Card>
        ) : null}

        {treasuries.length ? (
          <Card title="التبرعات">
            <Donations donations={(don ?? []) as Donation[]} accounts={accounts} canRecord={can(me, 'donations.record')} />
          </Card>
        ) : null}

        <Card title="المصروفات">
          <Expenses expenses={ex.expenses} requests={ex.requests} accounts={accounts} centers={centers} canDecide={ex.can_decide} canPay={ex.can_pay} />
        </Card>

        <Card title="مكافآت الطلاب">
          <Rewards data={ra} accounts={accounts} students={students} />
        </Card>
        {ra.can_pay && treasuries.length ? (
          <Card title="سلف الموظفين">
            <Advances data={ra} accounts={accounts} />
          </Card>
        ) : null}

        {payData && treasuries.length ? (
          <Card title="الرواتب">
            <Payroll data={payData as PayrollData} accounts={accounts} />
          </Card>
        ) : null}

        <Card title="التقارير">
          <form action="/finance-print" target="_blank" className="flex flex-wrap items-end gap-3">
            <label className="text-sm font-bold text-navy">من <input type="date" name="from" className="ms-1 rounded-xl border border-line px-3 py-2" /></label>
            <label className="text-sm font-bold text-navy">إلى <input type="date" name="to" className="ms-1 rounded-xl border border-line px-3 py-2" /></label>
            <button type="submit" className="rounded-xl bg-primary-container px-4 py-2 text-sm font-bold text-white">عرض التقرير المالي</button>
            {/* 10-3 (D97): Excel للتقرير المالي والمتبرعين وكشف الحساب */}
            <button type="submit" name="kind" value="report" formAction="/finance-excel" formTarget="_self" className="rounded-xl border-[1.5px] border-navy px-4 py-2 text-sm font-bold text-navy">التقرير المالي Excel</button>
            <button type="submit" name="kind" value="donors" formAction="/finance-excel" formTarget="_self" className="rounded-xl border-[1.5px] border-navy px-4 py-2 text-sm font-bold text-navy">المتبرعون Excel</button>
          </form>
          <form action="/finance-excel" className="mt-3 flex flex-wrap items-end gap-3">
            <input type="hidden" name="kind" value="statement" />
            <label className="text-sm font-bold text-navy">
              كشف حساب{' '}
              <select name="account" required className="ms-1 rounded-xl border border-line px-3 py-2">
                {accounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name} ({a.currency})
                  </option>
                ))}
              </select>
            </label>
            <label className="text-sm font-bold text-navy">من <input type="date" name="from" className="ms-1 rounded-xl border border-line px-3 py-2" /></label>
            <label className="text-sm font-bold text-navy">إلى <input type="date" name="to" className="ms-1 rounded-xl border border-line px-3 py-2" /></label>
            <button type="submit" className="rounded-xl border-[1.5px] border-navy px-4 py-2 text-sm font-bold text-navy">كشف الحساب Excel</button>
          </form>
        </Card>

        {entries.length ? (
          <Card title="آخر العمليات">
            <Table head={['التاريخ', 'البيان', 'المبلغ', 'بواسطة', '']}>
              {entries.map((e) => (
                <tr key={e.id}>
                  <td className={`${td} tabular-nums`}>{e.entry_date}</td>
                  <td className={td}>{e.description}</td>
                  <td className={`${td} tabular-nums`} dir="ltr">{money(e.amount, e.currency)}</td>
                  <td className={td}>{e.posted_by ?? '—'}</td>
                  <td className={td}>{e.reversed ? 'أُلغيت' : e.reverses_id ? 'إلغاء' : canReverse ? <ReverseEntry id={e.id} /> : null}</td>
                </tr>
              ))}
            </Table>
          </Card>
        ) : null}

        <details className="rounded-2xl border border-line bg-white p-5">
          <summary className="cursor-pointer font-bold text-primary-container">أدوات المحاسب: الإعداد، والقيد اليدوي، ودليل الحسابات</summary>
          <div className="mt-4 space-y-5">
            {canPost ? <FinanceSetup centers={centers} /> : null}
            {can(me, 'finance.close_period') ? <PeriodClose closed={(closed ?? []) as { year: number; month: number }[]} /> : null}
            {canPost && accounts.length ? <JournalForm accounts={accounts} /> : null}
            {accounts.length ? (
              <Table head={['الرمز', 'الحساب', 'النوع', 'المركز', 'الرصيد']}>
                {accounts.map((a) => (
                  <tr key={a.id}>
                    <td className={`${td} text-xs`} dir="ltr">{a.code}</td>
                    <td className={`${td} font-bold`}>{a.name}</td>
                    <td className={td}>{TYPE_AR[a.type]}</td>
                    <td className={td}>{a.center ?? 'المركزية'}</td>
                    <td className={`${td} tabular-nums`} dir="ltr">{money(a.balance, a.currency)}</td>
                  </tr>
                ))}
              </Table>
            ) : null}
          </div>
        </details>
      </div>
    </>
  );
}
