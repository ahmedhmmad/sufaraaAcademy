import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/ui';
import { TableExport } from '@/components/TableExport';
import { formatQuarters } from '@/lib/quarters';
import { inScope, roleScope } from '@/lib/server/role-scope';
import { requireSession } from '@/lib/server/session';

interface Row {
  circle_id: string;
  circle: string;
  type: string;
  center_id: string;
  center: string;
  students: number;
  active_students: number;
  new_quarters: number;
  review_quarters: number;
  att_base: number;
  att_present: number;
  juz_completed: number;
  khatm_students: number;
}

const pct = (a: number, b: number) => (b > 0 ? `${Math.round((a / b) * 100)}%` : '—');
const isDate = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s);

const COLS = ['المسجَّلون', 'عملوا في الفترة', 'الحفظ', 'المراجعة', 'الحفظ لكل طالب', 'الحضور', 'أجزاء أُتمّت', 'الخاتمون'];

function Cells({ r }: { r: Omit<Row, 'circle_id' | 'circle' | 'type' | 'center_id' | 'center'> }) {
  return (
    <>
      <td className="px-3 py-2 tabular-nums">{r.students}</td>
      <td className="px-3 py-2 tabular-nums">{r.active_students}</td>
      <td className="px-3 py-2 tabular-nums">{formatQuarters(r.new_quarters)}</td>
      <td className="px-3 py-2 tabular-nums">{formatQuarters(r.review_quarters)}</td>
      <td className="px-3 py-2 tabular-nums">{r.students ? formatQuarters(r.new_quarters / r.students) : '—'}</td>
      <td className="px-3 py-2 tabular-nums">{pct(r.att_present, r.att_base)}</td>
      <td className="px-3 py-2 tabular-nums">{r.juz_completed}</td>
      <td className="px-3 py-2 tabular-nums">{r.khatm_students}</td>
    </>
  );
}

/** 10-2 (D97، 06 §2.7): مقاييس الفترة لكل حلقة ومركز، للمقارنة. النطاق من القاعدة (stats.read لكل مركز). */
export default async function MetricsPage({ searchParams }: { searchParams: Promise<{ from?: string; to?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const scope = await roleScope(supabase, me);
  const { data, error } = await supabase.rpc('stats_metrics', { p_from: isDate(sp.from) ? sp.from : null, p_to: isDate(sp.to) ? sp.to : null, p_center: null });
  const res = (data ?? null) as { from: string; to: string; circles: Row[] } | null;
  const rows = inScope(res?.circles ?? [], scope);
  const centers = new Map<string, Row[]>();
  for (const r of rows) centers.set(r.center, [...(centers.get(r.center) ?? []), r]);
  const total = (list: Row[]) => {
    const s = (k: keyof Row) => list.reduce((a, r) => a + (r[k] as number), 0);
    return { students: s('students'), active_students: s('active_students'), new_quarters: s('new_quarters'), review_quarters: s('review_quarters'), att_base: s('att_base'), att_present: s('att_present'), juz_completed: s('juz_completed'), khatm_students: s('khatm_students') };
  };

  return (
    <>
      <PageHeader title="مقاييس الحفظ والحضور" subtitle="الحفظ والمراجعة بالصفحات من المقدار المعتمد، والحضور دون المعذورين، ومقارنة الحلقات والمراكز للفترة" />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">من :</span>
            <input name="from" type="date" defaultValue={res?.from} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">إلى :</span>
            <input name="to" type="date" defaultValue={res?.to} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">
            عرض
          </button>
          {res ? <div className="ms-auto"><TableExport report="metrics" params={{ from: res.from, to: res.to }} /></div> : null}
        </form>
        {error ? (
          <Empty>تعذّر حساب المقاييس: الفترة لا تتجاوز سنة.</Empty>
        ) : rows.length ? (
          <div className="overflow-x-auto">
            <table className="w-full min-w-[56rem] border border-navy text-sm">
              <thead>
                <tr className="bg-gold text-navy">
                  {['الحلقة', ...COLS].map((h) => (
                    <th key={h} className="px-3 py-2 text-start font-bold">{h}</th>
                  ))}
                </tr>
              </thead>
              {[...centers.entries()].map(([center, list]) => (
                <tbody key={center}>
                  <tr className="bg-navy text-white">
                    <td colSpan={COLS.length + 1} className="px-3 py-2 font-bold">{center}</td>
                  </tr>
                  {list.map((r, i) => (
                    <tr key={r.circle_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className="px-3 py-2 font-bold text-navy">
                        {r.circle} <span className="text-xs font-normal text-ink-muted">{r.type === 'hifz' ? 'تحفيظ' : 'دورة'}</span>
                      </td>
                      <Cells r={r} />
                    </tr>
                  ))}
                  <tr className="border-t-2 border-navy font-bold text-navy">
                    <td className="px-3 py-2">مجموع المركز</td>
                    <Cells r={total(list)} />
                  </tr>
                </tbody>
              ))}
              {centers.size > 1 ? (
                <tfoot>
                  <tr className="bg-gold-soft font-extrabold text-navy">
                    <td className="px-3 py-2">مجموع الأكاديمية</td>
                    <Cells r={total(rows)} />
                  </tr>
                </tfoot>
              ) : null}
            </table>
          </div>
        ) : (
          <Empty>لا حلقات في نطاق صلاحيتك.</Empty>
        )}
        <p className="mt-3 text-xs text-ink-muted">الخاتمون: من أتمّ الأجزاء الثلاثين حتى نهاية الفترة. والأجزاء المتمّة: ما أُكّد إتمامه في الفترة.</p>
      </Card>
    </>
  );
}
