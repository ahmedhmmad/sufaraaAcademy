import { readdir } from 'node:fs/promises';
import { join } from 'node:path';
import Link from 'next/link';
import { MonthSelect } from '@/components/MonthSelect';
import { Fragment, type ReactNode } from 'react';
import { Badge, Empty } from '@/components/ui';
import { AutoSubmitForm } from '@/components/AutoSubmitForm';
import { KindTabs, pickKind } from '@/components/CircleKind';
import { cell, DataTable, field, ListHeader } from '@/components/ListKit';
import { Kpi } from '@/components/PageKit';
import { formatQuarters } from '@/lib/quarters';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { isUnsent, STATE_LABEL, type ReportStatus } from '@/lib/month-reports';
import { MonthlyBuild } from './MonthlyBuild';
import { UnsentReports } from './UnsentReports';

const exportChunkDir = 'static/chunks/app/(app)/reports/export';
async function exportScript() {
  if (process.env.NODE_ENV !== 'production') return null;
  const files = await readdir(join(process.cwd(), '.next', exportChunkDir)).catch(() => []);
  const entry = files.find(file => /^page-[a-f0-9]+\.js$/.test(file));
  return entry ? `/_next/${exportChunkDir}/${entry}` : null;
}

interface ReportRow {
  id: string;
  period: string;
  status: string;
  circle: string;
  circle_id: string;
  center: string;
  circle_type: string;
  students: number;
  submitted_at: string | null;
  returned: boolean;
}

function StateBadge({ r }: { r: ReportRow }) {
  const s = STATE_LABEL[r.status === 'approved' ? 'approved' : r.submitted_at ? 'submitted' : r.returned ? 'returned' : 'draft'];
  return <Badge tone={s.tone}>{s.label}</Badge>;
}

/**
 * التقارير الشهرية (إعادة هيكلة بطلب المالك، spec/32): مؤشرات الشهر (المعتمد، والمسودات، والحلقات بلا تقرير)،
 * وجدول بحفظ ومراجعة وقراءة وتثبيت كل حلقة مجمَّعاً بالمركز، وإعداد التقارير الناقصة.
 */
export default async function MonthlyReportsPage({ searchParams }: { searchParams: Promise<{ m?: string; status?: string; c?: string; t?: string }> }) {
  const [sp, script] = await Promise.all([searchParams, exportScript()]);
  const { supabase } = await requireSession();
  const month = sp.m && /^\d{4}-\d{2}$/.test(sp.m) ? `${sp.m}-01` : `${new Date().toISOString().slice(0, 7)}-01`;
  const [{ data: reports }, { data: statusRows }] = await checkedAll([
    supabase.rpc('list_monthly_reports', { p_center: null, p_period: month }),
    supabase.rpc('monthly_report_status', { p_period: month }),
  ]);
  const all = (reports ?? []) as ReportRow[];
  // spec/141: المتابعة على الحلقات لا على المسودات، فما لم يُعدّ تقريره يظهر أيضاً
  const states = (statusRows ?? []) as ReportStatus[];
  const ids = all.map((r) => r.id);
  const { data: rows } = ids.length ? await supabase.from('monthly_report_rows').select('report_id, new_quarters, review_quarters').in('report_id', ids).limit(20000) : { data: [] as { report_id: string; new_quarters: number; review_quarters: number }[] };
  const sums = new Map<string, { n: number; r: number }>();
  for (const x of rows ?? []) {
    const s = sums.get(x.report_id) ?? { n: 0, r: 0 };
    s.n += x.new_quarters;
    s.r += x.review_quarters;
    sums.set(x.report_id, s);
  }
  // القراءة والتثبيت (برامج الكتاب والتثبيت) لا تُحفظ في سطر التقرير: من أعمال الطلاب في الشهر نفسه، وإلا ظهرت حلقات القراءة «0»
  const circleIds = [...new Set(all.map((r) => r.circle_id))];
  const next = new Date(`${month}T00:00:00Z`);
  next.setUTCMonth(next.getUTCMonth() + 1);
  const { data: works } = circleIds.length
    ? await supabase.from('student_work').select('circle_id, kind, quarters').in('circle_id', circleIds).in('kind', ['reading', 'tathbeet'])
        .is('voided_at', null).gte('work_date', month).lt('work_date', next.toISOString().slice(0, 10)).limit(50000)
    : { data: [] as { circle_id: string; kind: string; quarters: number }[] };
  const other = new Map<string, { rd: number; tb: number }>();
  for (const w of works ?? []) {
    const o = other.get(w.circle_id) ?? { rd: 0, tb: 0 };
    if (w.kind === 'reading') o.rd += Number(w.quarters);
    else o.tb += Number(w.quarters);
    other.set(w.circle_id, o);
  }
  const centerNames = [...new Set([...all.map((r) => r.center), ...states.map((c) => c.center)].filter(Boolean))].sort();
  // حلقات التحفيظ والدورات لا تُخلط، والمؤشرات كلها تتبع المركز والنوع المختارين (تعديل D284)
  const type = pickKind(sp.t, [...all.map((r) => r.circle_type), ...states.map((c) => c.circle_type)]);
  const course = type === 'course';
  const keep = (center: string, kind: string) => (!sp.c || center === sp.c) && kind === type;
  const shown = all.filter((r) => keep(r.center, r.circle_type));
  const count = (kind: string) => all.filter((r) => (!sp.c || r.center === sp.c) && r.circle_type === kind).length;
  const mineStates = states.filter((r) => keep(r.center, r.circle_type));
  const missing = mineStates.filter((r) => !r.report_id);
  const unsent = mineStates.filter((r) => isUnsent(r.state));
  const noRecords = mineStates.filter((r) => r.state === 'no_records');
  const drafts = shown.filter((r) => r.status !== 'approved');
  const submitted = drafts.filter((r) => r.submitted_at);
  const approved = shown.filter((r) => r.status === 'approved');
  const list = sp.status === 'submitted' ? submitted : sp.status === 'unsent' ? drafts.filter((r) => !r.submitted_at) : sp.status === 'draft' ? drafts : sp.status === 'approved' ? approved : shown;
  const label = new Date(`${month}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const m = month.slice(0, 7);
  const byCenter = new Map<string, ReportRow[]>();
  for (const r of list) byCenter.set(r.center, [...(byCenter.get(r.center) ?? []), r]);

  const href = (status: string) => `/reports/monthly?${new URLSearchParams({ m, t: type, ...(sp.c ? { c: sp.c } : {}), ...(status ? { status } : {}) }).toString()}`;
  const pick = (status: string, kpi: ReactNode) => (
    <Link prefetch={false} href={href(status)} className={`block h-full rounded-2xl ${(sp.status ?? '') === status ? 'ring-2 ring-gold' : ''}`}>
      {kpi}
    </Link>
  );

  return (
    <div className="space-y-6">
      {script && <link rel="preload" as="script" href={script} />}
      <ListHeader title={`التقارير الشهرية · ${label}`} subtitle="تُبنى من أعمال الطلاب وحضورهم، ثم يراجعها المعلم ويرسلها، ويعتمدها مشرف المركز" />

      <KindTabs base="/reports/monthly" query={{ m, c: sp.c, status: sp.status }} current={type} counts={{ hifz: count('hifz'), course: count('course') }} />

      <AutoSubmitForm key={`${m}|${sp.c ?? ''}|${type}|${sp.status ?? ''}`} action="/reports/monthly" className="flex flex-wrap items-end gap-2 rounded-2xl border border-line bg-white p-3 shadow-card">
        <input type="hidden" name="t" value={type} />
        <label className="text-sm font-bold text-gold-700">
          الشهر :
          <MonthSelect name="m" defaultValue={m} className={`${field} ms-2`} />
        </label>
        <label className="text-sm font-bold text-gold-700">
          المركز :
          <select name="c" defaultValue={sp.c ?? ''} className={`${field} ms-2`}>
            <option value="">كل المراكز</option>
            {centerNames.map((n) => <option key={n} value={n}>{n}</option>)}
          </select>
        </label>
        {sp.status ? <input type="hidden" name="status" value={sp.status} /> : null}
      </AutoSubmitForm>

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {pick('', <Kpi label="تقارير الشهر" value={shown.length} unit={`من ${shown.length + missing.length} ${course ? 'دورة' : 'حلقة'}`} icon="clipboard" accent="navy" />)}
        {pick('unsent', <Kpi label="لم يُرسلها المعلم" value={unsent.length} hint={noRecords.length ? `وبلا تسجيلات: ${noRecords.length}` : unsent.length ? 'اضغط لعرضها والتذكير بها' : 'أُرسلت كلها'} icon="alert" accent="info" />)}
        {pick('submitted', <Kpi label="تنتظر الاعتماد" value={submitted.length} hint={submitted.length ? 'اضغط لعرضها' : 'لا شيء ينتظر'} icon="clipboard" accent="gold" />)}
        {pick('approved', <Kpi label="معتمدة" value={approved.length} icon="check" accent="green" />)}
      </div>

      {sp.status === 'unsent' && unsent.length + noRecords.length > 0 ? (
        <section id="unsent" className="space-y-3">
          <div className="border-b-2 border-gold/60 pb-2">
            <h2 className="text-lg font-extrabold text-navy">لم تصل للاعتماد</h2>
            <p className="text-sm text-ink-muted">حدّد من تريد تذكيره. وما لا تسجيلات له في الشهر لا يُعدّ له تقرير، ولا يمنع اكتمال المركز.</p>
          </div>
          <UnsentReports key={`${m}|${type}|${sp.c ?? ''}`} month={month} course={course} rows={[...unsent, ...noRecords]} />
        </section>
      ) : null}

      {sp.status === 'unsent' ? (unsent.length || noRecords.length ? null : <Empty>أُرسلت كل التقارير في هذا العرض.</Empty>) : list.length ? (
        <DataTable head={[course ? 'الدورة' : 'الحلقة', 'الطلاب', 'الحفظ', 'المراجعة', 'القراءة', 'التثبيت', 'الحالة', '']}>
          {[...byCenter.entries()].map(([center, rs]) => (
            <Fragment key={center}>
              <tr className="bg-navy text-white">
                <td colSpan={8} className="px-4 py-2 text-start text-sm font-extrabold">{center}</td>
              </tr>
              {rs.map((r) => {
                const s = sums.get(r.id);
                const o = other.get(r.circle_id);
                return (
                  <tr key={r.id} className="hover:bg-paper">
                    <td className={cell}>
                      <Link prefetch={false} href={`/reports/monthly/${r.id}`} className="font-bold text-navy hover:underline">{r.circle}</Link>
                    </td>
                    <td className={`${cell} tabular-nums`}>{r.students}</td>
                    <td className={`${cell} font-bold tabular-nums text-gold-700`}>{formatQuarters(s?.n ?? 0)}</td>
                    <td className={`${cell} font-bold tabular-nums text-ok-fg`}>{formatQuarters(s?.r ?? 0)}</td>
                    <td className={`${cell} font-bold tabular-nums text-navy`}>{formatQuarters(o?.rd ?? 0)}</td>
                    <td className={`${cell} font-bold tabular-nums text-navy`}>{formatQuarters(o?.tb ?? 0)}</td>
                    <td className={cell}><StateBadge r={r} /></td>
                    <td className={cell}>
                      <Link prefetch={false} href={`/reports/monthly/${r.id}`} className="text-xs font-bold text-gold-700 hover:underline">{r.status === 'approved' ? 'عرض' : 'مراجعة'}</Link>
                    </td>
                  </tr>
                );
              })}
            </Fragment>
          ))}
        </DataTable>
      ) : (
        <Empty>لا تقارير في هذا العرض.</Empty>
      )}

      <section id="missing" className="space-y-3">
        <div className="border-b-2 border-gold/60 pb-2">
          <h2 className="text-lg font-extrabold text-navy">{course ? 'إعداد تقرير لدورة' : 'إعداد تقرير لحلقة'}</h2>
          <p className="text-sm text-ink-muted">{missing.length ? `${course ? 'دورات' : 'حلقات'} بلا تقرير في ${label}: ${missing.length}` : course ? 'لكل الدورات تقارير هذا الشهر' : 'لكل الحلقات تقارير هذا الشهر'}</p>
        </div>
        {missing.length ? (
          <MonthlyBuild month={month} circles={missing.map((c) => ({ id: c.circle_id, name: `${c.circle} — ${c.center}` }))} />
        ) : null}
      </section>
    </div>
  );
}
