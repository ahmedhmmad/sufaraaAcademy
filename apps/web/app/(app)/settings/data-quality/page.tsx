// جودة البيانات ونقطة الانطلاق (D173، spec/71 م-3): قائمة إعداد للإدارة، وتقارير المسودات التي فيها أخطاء،
// وجاهزية الطلاب لنقطة الانطلاق، ولوحة تطبيقها. القراءة بـ settings.manage، والتطبيق للإدارة العامة وحدها (في القاعدة).
import Link from 'next/link';
import { Badge, Empty, Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { can } from '@/lib/me';
import { rowIssues } from '@/lib/reports/circle-export';
import { requireSession } from '@/lib/server/session';
import { RecomputePanel } from './RecomputePanel';

interface Named { id: string; name: string; center?: string; count?: number; total?: number }
interface Summary {
  period: string;
  circles_no_schedule: Named[];
  circles_no_teacher: Named[];
  teachers_no_phone: Named[];
  circles_missing_report: Named[];
  no_program_by_circle: Named[];
  duplicate_names: { center: string; name: string; count: number }[];
  completeness_by_circle: (Named & { complete: number; no_direction: number; no_position: number; percent: number })[];
  draft_reports: { id: string; circle: string; center: string; period: string; notes: { name: string; notes: string }[] }[];
}

function CircleList({ items, empty, href = true }: { items: Named[]; empty: string; href?: boolean }) {
  if (!items.length) return <Empty>{empty}</Empty>;
  return (
    <ul className="grid gap-1.5 text-sm md:grid-cols-2">
      {items.map((c) => (
        <li key={c.id} className="flex flex-wrap items-center gap-2">
          {href ? <Link href={`/circles/${c.id}`} className="font-bold text-navy hover:underline">{c.name}</Link> : <b className="text-navy">{c.name}</b>}
          {c.center ? <span className="text-ink-muted">{c.center}</span> : null}
          {c.count != null ? <Badge tone="amber">{c.total != null ? `${c.count} من ${c.total}` : c.count}</Badge> : null}
        </li>
      ))}
    </ul>
  );
}

export default async function DataQualityPage({ searchParams }: { searchParams: Promise<{ month?: string }> }) {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) {
    return (
      <div className="space-y-5">
        <ListHeader title="جودة البيانات" subtitle="للإدارة" />
        <Notice kind="error">هذه الصفحة للإدارة (صلاحية الإعدادات).</Notice>
      </div>
    );
  }
  const { month } = await searchParams;
  const period = /^\d{4}-\d{2}$/.test(month ?? '') ? `${month}-01` : null;
  const { data, error } = await supabase.rpc('data_quality_summary', { p_period: period });
  if (error) throw new Error(error.message);
  const d = data as Summary;
  const draftIssues = d.draft_reports
    .map((r) => ({ ...r, bad: r.notes.map((n) => ({ name: n.name, issues: rowIssues(n.notes) })).filter((n) => n.issues.length) }))
    .filter((r) => r.bad.length);
  const totals = d.completeness_by_circle.reduce((t, c) => ({ total: t.total + (c.total ?? 0), complete: t.complete + c.complete }), { total: 0, complete: 0 });
  const pct = totals.total ? Math.round((100 * totals.complete) / totals.total) : 100;
  const isTop = me.global_roles.some((r) => r === 'admin' || r === 'academy_director');

  return (
    <div className="space-y-6">
      <ListHeader title="جودة البيانات" subtitle="ما يحتاج إكمالاً أو تصحيحاً قبل الاعتماد على النظام وحده (يناير 2027)" />

      <Section title="اكتمال بيانات الحفظ" subtitle="الاتجاه مضبوط وآخر موضع معروف لكل طالب تحفيظ: منهما يُحسب إنجازه بالصفحات (D174)">
        <div className="space-y-4 rounded-2xl border border-line bg-white p-5 shadow-card">
          <p className="text-sm text-navy">
            الأكاديمية: <b>{pct}٪</b> ({totals.complete} من {totals.total} طالباً). ويُكمل المعلم طلابه من «ملف بيانات الطلاب» في صفحة الحلقة، أو من شاشة الطالب.
          </p>
          {d.completeness_by_circle.length ? (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="bg-gold text-navy">
                    <th className="px-3 py-2 text-start">الحلقة</th><th className="px-3 py-2 text-start">المركز</th>
                    <th className="px-3 py-2">الطلاب</th><th className="px-3 py-2">مكتملون</th><th className="px-3 py-2">بلا اتجاه</th><th className="px-3 py-2">بلا موضع</th><th className="px-3 py-2">الاكتمال</th>
                  </tr>
                </thead>
                <tbody>
                  {d.completeness_by_circle.map((c, i) => (
                    <tr key={c.id} className={i % 2 ? 'bg-navy-50' : ''}>
                      <td className="px-3 py-1.5"><Link href={`/circles/${c.id}?tab=students`} className="font-bold text-navy hover:underline">{c.name}</Link></td>
                      <td className="px-3 py-1.5 text-ink-muted">{c.center}</td>
                      <td className="px-3 py-1.5 text-center tabular-nums">{c.total}</td>
                      <td className="px-3 py-1.5 text-center tabular-nums">{c.complete}</td>
                      <td className="px-3 py-1.5 text-center tabular-nums">{c.no_direction}</td>
                      <td className="px-3 py-1.5 text-center tabular-nums">{c.no_position}</td>
                      <td className="px-3 py-1.5 text-center"><Badge tone={c.percent >= 100 ? 'green' : c.percent >= 50 ? 'amber' : 'red'}>{c.percent}٪</Badge></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Empty>لا حلقات تحفيظ قائمة.</Empty>}
          {isTop ? <RecomputePanel /> : null}
          <p className="text-xs text-ink-muted">ترقيم الصفحات والأجزاء وأرباع الأحزاب من AlQuran Cloud (مصحف المدينة، 604 صفحات).</p>
        </div>
      </Section>

      <Section title="تقارير مسودة فيها أخطاء" subtitle="لا تُعتمد حتى تُصحَّح أخطاء نطاق الحفظ في ملاحظاتها">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          {draftIssues.length ? (
            <ul className="space-y-3 text-sm">
              {draftIssues.map((r) => (
                <li key={r.id}>
                  <Link href={`/reports/monthly/${r.id}`} className="font-bold text-navy hover:underline">{r.circle}</Link>
                  <span className="ms-2 text-ink-muted">{r.center} · {r.period.slice(0, 7)}</span>
                  <Badge tone="red">{r.bad.length}</Badge>
                  <ul className="ms-5 mt-1 list-disc text-bad-fg">
                    {r.bad.slice(0, 5).map((b, i) => <li key={i}>{b.name}: {b.issues.join('، ')}</li>)}
                    {r.bad.length > 5 ? <li className="text-ink-muted">و{r.bad.length - 5} آخرون…</li> : null}
                  </ul>
                </li>
              ))}
            </ul>
          ) : (
            <Empty>لا أخطاء في التقارير المسودة.</Empty>
          )}
        </div>
      </Section>

      <Section title="قائمة الإعداد" subtitle={`حتى ${d.period.slice(0, 7)}`}>
        <div className="grid gap-4 lg:grid-cols-2">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <h3 className="mb-2 font-extrabold text-navy">حلقات بلا جدول ({d.circles_no_schedule.length})</h3>
            <CircleList items={d.circles_no_schedule} empty="كل الحلقات لها جدول." />
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <h3 className="mb-2 font-extrabold text-navy">حلقات بلا معلم ({d.circles_no_teacher.length})</h3>
            <CircleList items={d.circles_no_teacher} empty="كل الحلقات لها معلم." />
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <h3 className="mb-2 font-extrabold text-navy">حلقات بلا تقرير لهذا الشهر ({d.circles_missing_report.length})</h3>
            <CircleList items={d.circles_missing_report} empty="لكل حلقة تقرير." />
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <h3 className="mb-2 font-extrabold text-navy">تسجيلات بلا برنامج ({d.no_program_by_circle.reduce((n, c) => n + (c.count ?? 0), 0)})</h3>
            <CircleList items={d.no_program_by_circle} empty="لكل تسجيل برنامج." />
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <h3 className="mb-2 font-extrabold text-navy">معلمون بلا جوال ({d.teachers_no_phone.length})</h3>
            {d.teachers_no_phone.length ? (
              <ul className="grid gap-1 text-sm md:grid-cols-2">{d.teachers_no_phone.map((t) => <li key={t.id}><Link href={`/staff/${t.id}`} className="font-bold text-navy hover:underline">{t.name}</Link></li>)}</ul>
            ) : <Empty>لكل معلم جوال.</Empty>}
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <h3 className="mb-2 font-extrabold text-navy">أسماء طلاب مكررة في المركز ({d.duplicate_names.length})</h3>
            {d.duplicate_names.length ? (
              <ul className="space-y-1 text-sm">{d.duplicate_names.map((x, i) => <li key={i}><b className="text-navy">{x.name}</b> <span className="text-ink-muted">{x.center}</span> <Badge tone="amber">{x.count}</Badge></li>)}</ul>
            ) : <Empty>لا تكرار.</Empty>}
          </div>
        </div>
      </Section>
    </div>
  );
}
