// جودة البيانات ونقطة الانطلاق (D173، spec/71 م-3): قائمة إعداد للإدارة، وتقارير المسودات التي فيها أخطاء،
// وجاهزية الطلاب لنقطة الانطلاق، ولوحة تطبيقها. القراءة بـ settings.manage، والتطبيق للإدارة العامة وحدها (في القاعدة).
import Link from 'next/link';
import { Badge, Empty, Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { can } from '@/lib/me';
import { rowIssues } from '@/lib/reports/circle-export';
import { requireSession } from '@/lib/server/session';
import { BaselinePanel } from './BaselinePanel';

interface Named { id: string; name: string; center?: string; count?: number; total?: number }
interface Summary {
  period: string;
  circles_no_schedule: Named[];
  circles_no_teacher: Named[];
  teachers_no_phone: Named[];
  circles_missing_report: Named[];
  no_program_by_circle: Named[];
  duplicate_names: { center: string; name: string; count: number }[];
  no_position_by_circle: Named[];
  baselines: number;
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
  const noPosition = d.no_position_by_circle.reduce((n, c) => n + (c.count ?? 0), 0);
  const isTop = me.global_roles.some((r) => r === 'admin' || r === 'academy_director');

  return (
    <div className="space-y-6">
      <ListHeader title="جودة البيانات" subtitle="ما يحتاج إكمالاً أو تصحيحاً قبل الاعتماد على النظام وحده (يناير 2027)" />

      <Section title="نقطة الانطلاق" subtitle="تصير بيانات كل طالب (الاتجاه وجزء البداية وآخر موضع) أساساً يُحسب منه حفظه، ولا تُحسب الإجماليات المستوردة قبلها">
        <div className="space-y-4 rounded-2xl border border-line bg-white p-5 shadow-card">
          <p className="text-sm text-navy">
            طلاب تحفيظ بلا موضع معروف: <b>{noPosition}</b> {noPosition ? '— أكملهم من «ملف بيانات الطلاب» في صفحة كل حلقة قبل التطبيق.' : null}
            {d.baselines ? <span className="ms-2 text-ink-muted">(لـ{d.baselines} طالباً نقطة انطلاق مطبَّقة)</span> : null}
          </p>
          <CircleList items={d.no_position_by_circle} empty="كل الطلاب لهم موضع." />
          {isTop ? <BaselinePanel /> : <Notice kind="info">تطبيق نقطة الانطلاق لمدير النظام ومدير الأكاديمية.</Notice>}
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
