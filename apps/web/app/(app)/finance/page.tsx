import { PdfDownload } from '@/components/PdfDownload';
import { notFound } from 'next/navigation';
import { Badge, Empty } from '@/components/ui';
import { Kpi, Section, TabBar } from '@/components/PageKit';
import { cell, DataTable, field, ListHeader } from '@/components/ListKit';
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

/** المالية (إعادة هيكلة بطلب المالك، spec/32: أرصدة الخزائن أولاً، وما ينتظر، وتبويب لكل باب). 9-1: الخزائن والحسابات والقيود (spec/27). كل مجموع لعملته، ولا جمع بين عملات (D7) */
export default async function FinancePage({ searchParams }: { searchParams: Promise<{ tab?: string }> }) {
  const { tab: tabParam } = await searchParams;
  const { supabase, me } = await requireSession();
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
  const ex = (exp ?? { expenses: [], requests: [], can_decide: false, can_pay: false }) as { expenses: Expense[]; requests: OpenRequest[]; can_decide: boolean; can_pay: boolean };
  const { data: closed } = await supabase.rpc('list_closed_periods');
  const canReverse = can(me, 'finance.reverse');
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
  const pendingExp = ex.expenses.filter((x) => x.status === 'pending').length;
  const toPayExp = ex.expenses.filter((x) => x.status === 'approved').length;
  const pendingRew = ra.rewards.filter((x) => (x as { status: string }).status === 'proposed').length;
  const toPayRew = ra.rewards.filter((x) => (x as { status: string }).status === 'approved').length;

  // تبويبات بحسب عمل المحاسب: النظرة العامة، ثم كل باب من أبواب المال، ثم التقارير والأدوات
  const TABS = [
    ['overview', 'الخزائن والعمليات'],
    ['expenses', pendingExp + toPayExp ? `المصروفات (${pendingExp + toPayExp})` : 'المصروفات'],
    ...(treasuries.length ? [['donations', 'التبرعات']] : []),
    ['rewards', pendingRew + toPayRew ? `المكافآت والسلف (${pendingRew + toPayRew})` : 'المكافآت والسلف'],
    ...(payData && treasuries.length ? [['payroll', 'الرواتب']] : []),
    ['reports', 'التقارير'],
    ['tools', 'أدوات المحاسب'],
  ] as [string, string][];
  const tab = TABS.some(([k]) => k === tabParam) ? (tabParam as string) : 'overview';

  return (
    <div className="space-y-6">
      <ListHeader title="المالية" subtitle="الخزائن وما يُستلم ويُصرف؛ كل مجموع بعملته، والرصيد يُحسب تلقائياً من القيود" />

      {/* أرصدة الخزائن أولاً: أهم ما يراه المحاسب */}
      {treasuries.length ? (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {treasuries.map((a, i) => (
            <Kpi key={a.id} label={a.name} value={Number(a.balance).toLocaleString('en-US', { maximumFractionDigits: 3 })} unit={a.currency} hint={a.center ?? 'الخزينة المركزية'} icon="clipboard" accent={(['navy', 'gold', 'green', 'info'] as const)[i % 4]!} />
          ))}
        </div>
      ) : null}

      {pendingExp || pendingRew || toPayExp || toPayRew ? (
        <div className="flex flex-wrap gap-2 rounded-2xl border border-gold bg-gold-soft px-4 py-3 text-sm font-bold text-navy">
          {pendingExp ? <a href="/finance?tab=expenses" className="hover:underline">{pendingExp} مصروف بانتظار الموافقة</a> : null}
          {toPayExp ? <a href="/finance?tab=expenses" className="hover:underline">· {toPayExp} مصروف معتمد بانتظار الصرف</a> : null}
          {pendingRew ? <a href="/finance?tab=rewards" className="hover:underline">· {pendingRew} مكافأة مقترحة</a> : null}
          {toPayRew ? <a href="/finance?tab=rewards" className="hover:underline">· {toPayRew} مكافأة بانتظار الصرف</a> : null}
        </div>
      ) : null}

      <TabBar base="/finance" tabs={TABS} current={tab} label="أبواب المالية" />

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

      {tab === 'expenses' ? (
        <Section title="المصروفات" subtitle="طلب، ثم موافقة الإدارة، ثم صرف من خزينة بقيد تلقائي">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <Expenses expenses={ex.expenses} requests={ex.requests} accounts={accounts} centers={centers} canDecide={ex.can_decide} canPay={ex.can_pay} />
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
          {ra.can_pay && treasuries.length ? (
            <Section title="سلف الموظفين" subtitle="تُخصم أقساطها من الرواتب">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                <Advances data={ra} accounts={accounts} />
              </div>
            </Section>
          ) : null}
        </div>
      ) : null}

      {tab === 'payroll' && payData ? (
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
