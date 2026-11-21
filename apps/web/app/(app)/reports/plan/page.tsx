// «متابعة الخطة» للمعلم (D144، spec/57): لكل طالب من طلاب حلقاته (التحفيظ) خطة الشهر بالصفحات والمنجز منها من الحفظ الجديد
// والنسبة. الخطة من ملف الطالب (خطة الشهر وشهرها)؛ ومن لا خطة له لهذا الشهر يظهر بلا نسبة.
import Link from 'next/link';
import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { formatQuarters } from '@/lib/quarters';
import { requireSession } from '@/lib/server/session';

interface Row {
  student_id: string;
  name: string;
  circle: string;
  circle_id: string;
  plan_quarters: number | null;
  plan_this_month: boolean;
  done_quarters: number;
}

const tone = (p: number) => (p >= 100 ? 'green' : p >= 60 ? 'gold' : 'red') as 'green' | 'gold' | 'red';

export default async function PlanTrackingPage({ searchParams }: { searchParams: Promise<{ m?: string }> }) {
  const { m } = await searchParams;
  const month = m && /^\d{4}-(0[1-9]|1[0-2])$/.test(m) ? `${m}-01` : null;
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('teacher_plan_progress', { p_month: month });
  if (error) throw new Error(error.message);
  const res = data as { month: string; students: Row[] };
  const label = new Date(`${res.month}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const rows = res.students;
  const withPlan = rows.filter((r) => r.plan_quarters && r.plan_this_month);
  const th = 'border border-navy bg-gold px-3 py-2 text-center text-sm font-extrabold text-navy';
  const td = 'border border-navy px-3 py-2 text-center text-sm text-navy';

  return (
    <>
      <PageHeader title="متابعة الخطة" subtitle={`خطة ${label} لكل طالب من طلابك، والمنجز منها من الحفظ الجديد`} />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm font-bold text-gold-700">
            الشهر :
            <input name="m" type="month" defaultValue={res.month.slice(0, 7)} className="ms-2 h-10 rounded-xl border border-line bg-white px-3 text-sm" />
          </label>
          <button type="submit" className="inline-flex h-10 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">
            عرض
          </button>
          <span className="ms-auto text-sm text-ink-muted">
            لهم خطة هذا الشهر: <b className="text-navy">{withPlan.length}</b> من {rows.length}
          </span>
        </form>
        {rows.length ? (
          <div className="overflow-x-auto">
            <table className="w-full min-w-[36rem] border-collapse">
              <thead>
                <tr>
                  <th className={th}>م</th>
                  <th className={th}>الطالب/ـة</th>
                  <th className={th}>الحلقة</th>
                  <th className={th}>خطة الشهر</th>
                  <th className={th}>المنجز</th>
                  <th className={th}>النسبة</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((r, i) => {
                  const plan = r.plan_this_month ? Number(r.plan_quarters ?? 0) : 0;
                  const p = plan > 0 ? Math.round((r.done_quarters / plan) * 100) : null;
                  return (
                    <tr key={r.student_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className={td}>{i + 1}</td>
                      <td className={`${td} text-right font-bold`}>
                        <Link href={`/students/${r.student_id}`} className="hover:underline">
                          {r.name}
                        </Link>
                      </td>
                      <td className={td}>{r.circle}</td>
                      <td className={td}>{plan > 0 ? formatQuarters(plan) : '—'}</td>
                      <td className={td}>{formatQuarters(r.done_quarters)}</td>
                      <td className={td}>{p === null ? <span className="text-ink-muted">بلا خطة</span> : <Badge tone={tone(p)}>{p}%</Badge>}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : (
          <Empty>لا طلاب تحفيظ في حلقاتك.</Empty>
        )}
        <p className="mt-3 text-xs text-ink-muted">تُضبط خطة الشهر من ملف الطالب ← «الخطة الشهرية».</p>
      </Card>
    </>
  );
}
