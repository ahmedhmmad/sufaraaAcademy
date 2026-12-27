import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { can } from '@/lib/me';
import { cairoDay, longDay, PERIOD_AR, periodEnd, periodLabel, recentPeriods, SCOPE_AR, statusLabel, type PeriodType, type Scope } from '@/lib/reports/weekly-admin';
import { requireSession } from '@/lib/server/session';
import { NewReport } from './NewReport';

interface Row { id: string; period_type: PeriodType; scope: Scope; week_start: string; week_end: string; status: 'draft' | 'approved'; works: number; author: string | null; printed_at: string | null; printed_by: string | null; printed_stale: boolean; version: number; facts_at: string; edits: number; can_delete: boolean }

const TYPES = Object.keys(PERIOD_AR) as PeriodType[];
const chip = (on: boolean) => `rounded-full border px-3 py-1.5 text-xs font-bold ${on ? 'border-navy bg-navy text-white' : 'border-line bg-white text-navy hover:bg-navy-50'}`;

/** التقارير الإدارية (spec/127، spec/128): أسبوعي وشهري وسنوي، ولكل فترة ونطاق تقرير واحد. الصلاحية weekly_report.manage. */
export default async function AdminReportsPage({ searchParams }: { searchParams: Promise<{ type?: string; scope?: string }> }) {
  const [{ supabase, me }, sp] = await Promise.all([requireSession(), searchParams]);
  if (!can(me, 'weekly_report.manage')) notFound();
  const [{ data, error }, allowed] = await Promise.all([supabase.rpc('list_weekly_admin_reports'), supabase.rpc('my_weekly_report_scopes')]);
  if (error ?? allowed.error) throw new Error((error ?? allowed.error)!.message);
  // مدير القسم نطاقه قسمه وحده (spec/129)
  const scopes = allowed.data as Scope[];
  const rows = (data ?? []) as Row[];
  const type = TYPES.find((t) => t === sp.type);
  const scope = scopes.find((s) => s === sp.scope);
  const shown = rows.filter((r) => (!type || r.period_type === type) && (!scope || r.scope === scope));
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Cairo' }).format(new Date());
  const options = (t: PeriodType, n: number) => recentPeriods(t, today, n).map((start) => ({ start, label: periodLabel(t, start, periodEnd(t, start)) }));
  const href = (t?: string, s?: string) => {
    const q = new URLSearchParams({ ...(t ? { type: t } : {}), ...(s ? { scope: s } : {}) }).toString();
    return `/reports/weekly${q ? `?${q}` : ''}`;
  };
  return (
    <div className="space-y-6">
      <PageHeader title="التقارير الإدارية" subtitle="أعمال الإدارة في الأسبوع أو الشهر أو السنة، مع أرقام المراكز من الموقع" />
      <Card title="تقرير جديد">
        <NewReport periods={{ week: options('week', 12), month: options('month', 12), year: options('year', 3) }} existing={rows} scopes={scopes} />
      </Card>
      {rows.length ? (
        <div className="space-y-3">
          <nav aria-label="تصفية التقارير" className="flex flex-wrap gap-x-6 gap-y-2">
            <span className="flex flex-wrap gap-2">
              <Link href={href(undefined, scope)} className={chip(!type)}>كل الدوريات</Link>
              {TYPES.map((t) => <Link key={t} href={href(t, scope)} className={chip(type === t)}>{PERIOD_AR[t].adj.replace(/^ال/, '')}</Link>)}
            </span>
            {scopes.length > 1 ? <span className="flex flex-wrap gap-2">
              <Link href={href(type)} className={chip(!scope)}>كل النطاقات</Link>
              {scopes.map((s) => <Link key={s} href={href(type, s)} className={chip(scope === s)}>{SCOPE_AR[s]}</Link>)}
            </span> : null}
          </nav>
          {shown.length ? (
            <Table head={['الفترة', 'الدورية', 'النطاق', 'الأعمال', 'أنشأه', 'الحالة', '']}>
              {shown.map((r) => (
                <tr key={r.id}>
                  <td className={`${td} font-bold text-navy`}>{periodLabel(r.period_type, r.week_start, r.week_end)}</td>
                  <td className={td}>{PERIOD_AR[r.period_type].adj.replace(/^ال/, '')}</td>
                  <td className={td}>{SCOPE_AR[r.scope]}</td>
                  <td className={`${td} tabular-nums`}>{r.works}</td>
                  <td className={td}>{r.author ?? '—'}</td>
                  <td className={td}><Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{statusLabel(r)}</Badge>
                    {r.printed_at ? <span className="mt-1 block text-xs text-ink-muted">طبعه {r.printed_by ?? '—'} في {longDay(cairoDay(r.printed_at))}{r.printed_stale ? '، وعُدّل بعد الطباعة' : ''}</span> : null}</td>
                  <td className={td}><Link href={`/reports/weekly/${r.id}`} className="font-bold text-gold-700 hover:underline">فتح</Link></td>
                </tr>
              ))}
            </Table>
          ) : <Empty>لا تقارير بهذه التصفية.</Empty>}
        </div>
      ) : (
        <Empty>لا تقارير بعد. اختر الدورية والفترة والنطاق وأنشئ أول تقرير.</Empty>
      )}
    </div>
  );
}
