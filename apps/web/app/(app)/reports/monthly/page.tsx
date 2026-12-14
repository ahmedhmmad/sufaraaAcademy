import { readdir } from 'node:fs/promises';
import { join } from 'node:path';
import Link from 'next/link';
import { MonthSelect } from '@/components/MonthSelect';
import { Fragment, type ReactNode } from 'react';
import { Badge, Empty } from '@/components/ui';
import { cell, DataTable, field, FilterBar, ListHeader } from '@/components/ListKit';
import { Kpi } from '@/components/PageKit';
import { formatQuarters } from '@/lib/quarters';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { MonthlyBuild } from './MonthlyBuild';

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
}

/**
 * التقارير الشهرية (إعادة هيكلة بطلب المالك، spec/32): مؤشرات الشهر (المعتمد، والمسودات، والحلقات بلا تقرير)،
 * وجدول بحفظ ومراجعة وقراءة وتثبيت كل حلقة مجمَّعاً بالمركز، وإعداد التقارير الناقصة.
 */
export default async function MonthlyReportsPage({ searchParams }: { searchParams: Promise<{ m?: string; status?: string; c?: string; t?: string }> }) {
  const [sp, script] = await Promise.all([searchParams, exportScript()]);
  const { supabase } = await requireSession();
  const month = sp.m && /^\d{4}-\d{2}$/.test(sp.m) ? `${sp.m}-01` : `${new Date().toISOString().slice(0, 7)}-01`;
  const [{ data: reports }, { data: circles }] = await checkedAll([
    supabase.rpc('list_monthly_reports', { p_center: null, p_period: month }),
    supabase.from('circles').select('id, name, type, centers(name)').eq('active', true).order('name'),
  ]);
  const all = (reports ?? []) as ReportRow[];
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
  const centerNames = [...new Set([...all.map((r) => r.center), ...(circles ?? []).map((c) => (c.centers as unknown as { name: string } | null)?.name ?? '')].filter(Boolean))].sort();
  const fType = sp.t === 'hifz' || sp.t === 'course' ? sp.t : null;
  const keep = (center: string, type: string) => (!sp.c || center === sp.c) && (!fType || type === fType);
  const haveIds = new Set(all.map((r) => r.circle_id));
  const missing = (circles ?? []).filter((c) => !haveIds.has(c.id) && keep((c.centers as unknown as { name: string } | null)?.name ?? '', c.type));
  const drafts = all.filter((r) => r.status !== 'approved');
  const approved = all.filter((r) => r.status === 'approved');
  const base = sp.status === 'draft' ? drafts : sp.status === 'approved' ? approved : all;
  const list = base.filter((r) => keep(r.center, r.circle_type));
  const label = new Date(`${month}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const m = month.slice(0, 7);
  const byCenter = new Map<string, ReportRow[]>();
  for (const r of list) byCenter.set(r.center, [...(byCenter.get(r.center) ?? []), r]);

  const pick = (status: string, kpi: ReactNode) => (
    <Link prefetch={false} href={`/reports/monthly?m=${m}${status ? `&status=${status}` : ''}`} className={`block h-full rounded-2xl ${(sp.status ?? '') === status ? 'ring-2 ring-gold' : ''}`}>
      {kpi}
    </Link>
  );

  return (
    <div className="space-y-6">
      {script && <link rel="preload" as="script" href={script} />}
      <ListHeader title={`التقارير الشهرية · ${label}`} subtitle="تُبنى من أعمال الطلاب وحضورهم، ثم يضيف المعلم ملاحظاته وتعتمدها الإدارة" />

      <FilterBar action="/reports/monthly" clearHref="/reports/monthly">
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
        <label className="text-sm font-bold text-gold-700">
          النوع :
          <select name="t" defaultValue={fType ?? ''} className={`${field} ms-2`}>
            <option value="">حلقات ودورات</option>
            <option value="hifz">حلقات تحفيظ</option>
            <option value="course">دورات</option>
          </select>
        </label>
        {sp.status ? <input type="hidden" name="status" value={sp.status} /> : null}
      </FilterBar>

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {pick('', <Kpi label="تقارير الشهر" value={all.length} unit={`من ${(circles ?? []).length} حلقة`} icon="clipboard" accent="navy" />)}
        {pick('draft', <Kpi label="مسودات بانتظار الاعتماد" value={drafts.length} hint={drafts.length ? 'اضغط لعرضها' : 'لا مسودات'} icon="alert" accent="gold" />)}
        {pick('approved', <Kpi label="معتمدة" value={approved.length} icon="check" accent="green" />)}
        <a href="#missing" className="block h-full">
          <Kpi label="حلقات بلا تقرير" value={missing.length} hint={missing.length ? 'أعدّ تقاريرها من الأسفل' : 'لكل حلقة تقرير'} icon="book" accent="info" />
        </a>
      </div>

      {list.length ? (
        <DataTable head={['الحلقة', 'الطلاب', 'الحفظ', 'المراجعة', 'القراءة', 'التثبيت', 'الحالة', '']}>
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
                      <div className="text-xs text-ink-muted">{r.circle_type === 'hifz' ? 'حلقة تحفيظ' : 'دورة'}</div>
                    </td>
                    <td className={`${cell} tabular-nums`}>{r.students}</td>
                    <td className={`${cell} font-bold tabular-nums text-gold-700`}>{formatQuarters(s?.n ?? 0)}</td>
                    <td className={`${cell} font-bold tabular-nums text-ok-fg`}>{formatQuarters(s?.r ?? 0)}</td>
                    <td className={`${cell} font-bold tabular-nums text-navy`}>{formatQuarters(o?.rd ?? 0)}</td>
                    <td className={`${cell} font-bold tabular-nums text-navy`}>{formatQuarters(o?.tb ?? 0)}</td>
                    <td className={cell}><Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{r.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge></td>
                    <td className={cell}>
                      <Link prefetch={false} href={`/reports/monthly/${r.id}`} className="text-xs font-bold text-gold-700 hover:underline">{r.status === 'approved' ? 'عرض' : 'مراجعة واعتماد'}</Link>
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
          <h2 className="text-lg font-extrabold text-navy">إعداد تقرير لحلقة</h2>
          <p className="text-sm text-ink-muted">{missing.length ? `${missing.length} حلقة بلا تقرير في ${label}` : 'لكل الحلقات تقارير هذا الشهر'}</p>
        </div>
        {missing.length ? (
          <MonthlyBuild month={month} circles={missing.map((c) => ({ id: c.id, name: `${c.name} — ${(c.centers as unknown as { name: string } | null)?.name ?? ''}` }))} />
        ) : null}
      </section>
    </div>
  );
}
