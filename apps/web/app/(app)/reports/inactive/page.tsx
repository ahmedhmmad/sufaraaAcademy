import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader } from '@/components/ui';
import { TableExport } from '@/components/TableExport';
import { can } from '@/lib/me';
import { byCenter, matchesUsage, parseUsage, STATUS_LABEL, summarize, unifyPeople, USAGE_FILTERS, type InactiveResult } from '@/lib/reports/inactive-users';
import { rate, slashDate } from '@/lib/reports/table-report';
import { UUID_RE } from '@/lib/uuid';
import { requireSession } from '@/lib/server/session';

const isDate = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s);
const day = (d: Date) => d.toISOString().slice(0, 10);
const field = 'h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';
const TONE = { worked: 'text-ok-fg', entered: 'text-warn-fg', never: 'text-bad-fg' } as const;

/** استخدام الموقع (D267/D268، spec/112): كل الطاقم بالمسمّى الوظيفي، وحالة كل شخص في الفترة، وفلترة بالاستخدام. الصلاحية audit.read. */
export default async function InactiveUsersPage({ searchParams }: { searchParams: Promise<{ from?: string; to?: string; center?: string; role?: string; usage?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!can(me, 'audit.read')) notFound();
  const to = isDate(sp.to) ? (sp.to as string) : day(new Date());
  const from = isDate(sp.from) ? (sp.from as string) : day(new Date(new Date(`${to}T00:00:00Z`).getTime() - 29 * 86400000));
  const center = sp.center && UUID_RE.test(sp.center) ? sp.center : '';
  const role = sp.role ?? '';
  const usage = parseUsage(sp.usage);
  const [{ data, error }, { data: titles }, { data: centers }] = await Promise.all([
    supabase.rpc('inactive_users_report', { p_from: from, p_to: to, p_center: center || null, p_role: role || null }),
    supabase.from('role_titles').select('role,title'),
    supabase.from('centers').select('id,name').eq('active', true).order('name'),
  ]);
  const res = data ? unifyPeople(data as InactiveResult) : null;
  const summary = res ? summarize(res) : [];
  const sum = (k: 'total' | 'worked' | 'entered' | 'never') => summary.reduce((n, s) => n + s[k], 0);

  return (
    <>
      <PageHeader title="استخدام الموقع" subtitle="كل العاملين بالأكاديمية حسب المسمى الوظيفي، ومن استخدم الموقع ومن لم يستخدمه في الفترة" />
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
            <span className="mb-1 block font-bold text-gold-700">الاستخدام :</span>
            <select name="usage" defaultValue={usage} className={field}>
              {USAGE_FILTERS.map((f) => <option key={f.key} value={f.key}>{f.label}</option>)}
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">المسمى :</span>
            <select name="role" defaultValue={role} className={field}>
              <option value="">كل المسميات</option>
              {(titles ?? []).map((t) => <option key={t.role} value={t.role}>{t.title}</option>)}
              <option value="unassigned">بلا منصب</option>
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
          {res ? <div className="ms-auto"><TableExport report="inactive-users" params={{ from, to, center, role, usage }} /></div> : null}
        </form>
        {error || !res ? (
          <Empty>تعذّر حساب التقرير: الفترة لا تتجاوز سنة.</Empty>
        ) : (
          <>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[34rem] border border-navy text-sm">
                <thead>
                  <tr className="bg-gold text-navy">
                    {['المسمى الوظيفي', 'العدد', 'عملوا', 'دخلوا ولم يعملوا', 'لم يدخلوا', 'نسبة العمل'].map((h) => <th key={h} className="px-3 py-2 text-center font-bold first:text-start">{h}</th>)}
                  </tr>
                </thead>
                <tbody>
                  {summary.map((s, i) => (
                    <tr key={s.role} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className="px-3 py-2 font-bold text-navy">{s.title}</td>
                      <td className="px-3 py-2 text-center font-bold tabular-nums">{s.total}</td>
                      <td className="px-3 py-2 text-center tabular-nums text-ok-fg">{s.worked}</td>
                      <td className="px-3 py-2 text-center tabular-nums text-warn-fg">{s.entered}</td>
                      <td className="px-3 py-2 text-center tabular-nums text-bad-fg">{s.never}</td>
                      <td className="px-3 py-2 text-center tabular-nums">{rate(s.worked, s.total)}</td>
                    </tr>
                  ))}
                  <tr className="bg-navy text-white">
                    <td className="px-3 py-2 font-bold">المجموع</td>
                    <td className="px-3 py-2 text-center font-bold tabular-nums">{sum('total')}</td>
                    <td className="px-3 py-2 text-center tabular-nums">{sum('worked')}</td>
                    <td className="px-3 py-2 text-center tabular-nums">{sum('entered')}</td>
                    <td className="px-3 py-2 text-center tabular-nums">{sum('never')}</td>
                    <td className="px-3 py-2 text-center tabular-nums">{rate(sum('worked'), sum('total'))}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            {summary.map((s) => {
              const list = res.users.filter((u) => u.role === s.role && matchesUsage(u, usage)).sort(byCenter);
              if (!list.length) return null;
              return (
                <div key={s.role} className="mt-5 overflow-x-auto">
                  <h3 className="mb-2 font-bold text-navy">{s.title} ({list.length} من {s.total})</h3>
                  <table className="w-full min-w-[40rem] border border-navy text-sm">
                    <thead>
                      <tr className="bg-gold text-navy">
                        {['الاسم', 'المسمّيات', 'المراكز', 'الحالة', 'آخر دخول', 'آخر عملية'].map((h) => <th key={h} className="px-3 py-2 text-start font-bold">{h}</th>)}
                      </tr>
                    </thead>
                    <tbody>
                      {list.map((u, i) => (
                        <tr key={u.user_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                          <td className="px-3 py-2 font-bold text-navy">{u.name}{u.active ? '' : <span className="ms-1 text-xs font-normal text-ink-muted">(معطَّل)</span>}</td>
                          <td className="px-3 py-2">{u.titles ?? u.title}</td>
                          <td className="px-3 py-2">{u.centers || '—'}</td>
                          <td className={`px-3 py-2 font-bold ${TONE[u.status]}`}>{STATUS_LABEL[u.status]}</td>
                          <td className="px-3 py-2 tabular-nums">{slashDate(u.last_login)}</td>
                          <td className="px-3 py-2 tabular-nums">{slashDate(u.last_action)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              );
            })}
            {!res.users.some((u) => matchesUsage(u, usage)) ? <div className="mt-4"><Empty>لا أحد بهذه الحالة في الفترة.</Empty></div> : null}
          </>
        )}
        <p className="mt-3 text-xs text-ink-muted">
          «عمل»: نفّذ عملية (تسجيل أو تعديل) في الفترة؛ التصفح وحده لا يُسجَّل، فمن تصفّح بلا عملية يظهر «دخل ولم يعمل». العدد كما في صفحة الطاقم: صف لكل منصب ومركز، فمن يعمل في مركزين أو يشغل منصبين يظهر بعددها وحالة استخدامه واحدة. «آخر دخول» و«آخر عملية» قد يسبقان الفترة المختارة، فمن يظهر «لم يدخل في الفترة» ولو بتاريخ دخول قديم لم يدخل فيها. سجل الدخول التفصيلي منذ 2026/11/28.
        </p>
      </Card>
    </>
  );
}
