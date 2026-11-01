import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { FinanceSetup, JournalForm, ReverseEntry, type Account, type CenterOpt } from './FinanceForms';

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
  const canReverse = can(me, 'finance.reverse');
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');

  return (
    <>
      <PageHeader title="المالية" subtitle="الخزائن والحسابات والقيود. الرصيد محسوب من القيود، والقيد لا يُعدَّل ويُصحَّح بعكسه" />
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

        {canPost ? (
          <Card title="الإعداد">
            <FinanceSetup centers={centers} />
          </Card>
        ) : null}
        {canPost && accounts.length ? (
          <Card title="قيد جديد">
            <JournalForm accounts={accounts} />
          </Card>
        ) : null}

        <Card title="دليل الحسابات">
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
          ) : (
            <Empty>لا حسابات بعد.</Empty>
          )}
        </Card>

        {entries.length ? (
          <Card title="آخر القيود">
            <Table head={['الرقم', 'التاريخ', 'البيان', 'التفاصيل', 'المبلغ', 'بواسطة', '']}>
              {entries.map((e) => (
                <tr key={e.id}>
                  <td className={`${td} tabular-nums`}>{e.number}</td>
                  <td className={`${td} tabular-nums`}>{e.entry_date}</td>
                  <td className={td}>{e.description}</td>
                  <td className={`${td} text-xs`}>
                    {e.lines.map((l, i) => (
                      <div key={i}>{l.account}: {Number(l.debit) ? `مدين ${l.debit}` : `دائن ${l.credit}`}</div>
                    ))}
                  </td>
                  <td className={`${td} tabular-nums`} dir="ltr">{money(e.amount, e.currency)}</td>
                  <td className={td}>{e.posted_by ?? '—'}</td>
                  <td className={td}>{e.reversed ? 'معكوس' : e.reverses_id ? 'قيد عكسي' : canReverse ? <ReverseEntry id={e.id} /> : null}</td>
                </tr>
              ))}
            </Table>
          </Card>
        ) : null}
      </div>
    </>
  );
}
