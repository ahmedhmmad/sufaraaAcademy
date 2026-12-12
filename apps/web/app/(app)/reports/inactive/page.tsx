import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader } from '@/components/ui';
import { TableExport } from '@/components/TableExport';
import { can } from '@/lib/me';
import { STATUS_LABEL, summarize, type InactiveResult } from '@/lib/reports/inactive-users';
import { slashDate } from '@/lib/reports/table-report';
import { UUID_RE } from '@/lib/uuid';
import { requireSession } from '@/lib/server/session';

const isDate = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s);
const day = (d: Date) => d.toISOString().slice(0, 10);
const field = 'h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';

/** من لم يستخدم الموقع (D267، spec/112): لكل مسمّى وظيفي من لم يدخل أو دخل ولم يعمل في الفترة. الصلاحية audit.read. */
export default async function InactiveUsersPage({ searchParams }: { searchParams: Promise<{ from?: string; to?: string; center?: string; role?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!can(me, 'audit.read')) notFound();
  const to = isDate(sp.to) ? (sp.to as string) : day(new Date());
  const from = isDate(sp.from) ? (sp.from as string) : day(new Date(new Date(`${to}T00:00:00Z`).getTime() - 29 * 86400000));
  const center = sp.center && UUID_RE.test(sp.center) ? sp.center : '';
  const role = sp.role ?? '';
  const [{ data, error }, { data: titles }, { data: centers }] = await Promise.all([
    supabase.rpc('inactive_users_report', { p_from: from, p_to: to, p_center: center || null, p_role: role || null }),
    supabase.from('role_titles').select('role,title'),
    supabase.from('centers').select('id,name').eq('active', true).order('name'),
  ]);
  const res = data as InactiveResult | null;
  const summary = res ? summarize(res) : [];

  return (
    <>
      <PageHeader title="من لم يستخدم الموقع" subtitle="الموظفون والمعلمون الذين لم يدخلوا أو لم ينفّذوا عملاً في الفترة، حسب المسمى الوظيفي" />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">من :</span>
            <input name="from" type="date" defaultValue={from} className={field} />
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">إلى :</span>
            <input name="to" type="date" defaultValue={to} className={field} />
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">المسمى :</span>
            <select name="role" defaultValue={role} className={field}>
              <option value="">كل المسميات</option>
              {(titles ?? []).map((t) => <option key={t.role} value={t.role}>{t.title}</option>)}
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">المركز :</span>
            <select name="center" defaultValue={center} className={field}>
              <option value="">كل المراكز</option>
              {(centers ?? []).map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">عرض</button>
          {res ? <div className="ms-auto"><TableExport report="inactive-users" params={{ from, to, center, role }} /></div> : null}
        </form>
        {error || !res ? (
          <Empty>تعذّر حساب التقرير: الفترة لا تتجاوز سنة.</Empty>
        ) : (
          <>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[32rem] border border-navy text-sm">
                <thead>
                  <tr className="bg-gold text-navy">
                    {['المسمى الوظيفي', 'عدد النشطين', 'لم يدخلوا', 'دخلوا ولم يعملوا'].map((h) => <th key={h} className="px-3 py-2 text-center font-bold first:text-start">{h}</th>)}
                  </tr>
                </thead>
                <tbody>
                  {summary.map((s, i) => (
                    <tr key={s.role} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className="px-3 py-2 font-bold text-navy">{s.title}</td>
                      <td className="px-3 py-2 text-center tabular-nums">{s.total}</td>
                      <td className="px-3 py-2 text-center font-bold tabular-nums text-bad-fg">{s.never}</td>
                      <td className="px-3 py-2 text-center font-bold tabular-nums text-warn-fg">{s.entered}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            {summary.length ? (
              summary.map((s) => (
                <div key={s.role} className="mt-5 overflow-x-auto">
                  <h3 className="mb-2 font-bold text-navy">{s.title} ({res.users.filter((u) => u.role === s.role).length} من {s.total})</h3>
                  <table className="w-full min-w-[40rem] border border-navy text-sm">
                    <thead>
                      <tr className="bg-gold text-navy">
                        {['الاسم', 'المراكز', 'الحالة', 'آخر دخول', 'آخر عملية'].map((h) => <th key={h} className="px-3 py-2 text-start font-bold">{h}</th>)}
                      </tr>
                    </thead>
                    <tbody>
                      {res.users.filter((u) => u.role === s.role).map((u, i) => (
                        <tr key={u.user_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                          <td className="px-3 py-2 font-bold text-navy">{u.name}</td>
                          <td className="px-3 py-2">{u.centers || '—'}</td>
                          <td className={`px-3 py-2 font-bold ${u.status === 'never' ? 'text-bad-fg' : 'text-warn-fg'}`}>{STATUS_LABEL[u.status]}</td>
                          <td className="px-3 py-2 tabular-nums">{slashDate(u.last_login)}</td>
                          <td className="px-3 py-2 tabular-nums">{slashDate(u.last_action)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ))
            ) : (
              <Empty>كل النشطين استخدموا الموقع في هذه الفترة.</Empty>
            )}
          </>
        )}
        <p className="mt-3 text-xs text-ink-muted">
          المستخدم من دخل أو نفّذ عملية (تسجيل أو تعديل) في الفترة؛ التصفح وحده لا يُسجَّل، فمن تصفّح بلا عملية يظهر «دخل ولم يعمل». سجل الدخول التفصيلي متوفر منذ 2026/11/28.
        </p>
      </Card>
    </>
  );
}
