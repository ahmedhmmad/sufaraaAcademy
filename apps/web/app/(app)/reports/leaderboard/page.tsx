import { Card, Empty, PageHeader } from '@/components/ui';
import { TableExport } from '@/components/TableExport';
import { can, centersWith } from '@/lib/me';
import { roleScope } from '@/lib/server/role-scope';
import { requireSession } from '@/lib/server/session';
import { CATEGORIES, topOf, type ProgramsOff } from '@/lib/leaderboard';
import { ProgramsForm } from './ProgramsForm';
import { WeightsForm } from './WeightsForm';

interface Row {
  student_id: string;
  name: string;
  center: string;
  program: string | null;
  new_pages: number;
  review_pages: number;
  reading_pages: number;
  tathbeet_pages: number;
  work_days: number;
  sessions: number;
  attendance_days: number;
  score: number;
}

const isDate = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s);
const num = (n: number) => String(Math.round(Number(n) * 100) / 100);

/** مقارنة: أعلى خمسة بلا البرامج المعطَّلة فيها (D185 (9)) */
function Top({ cat, rows, off }: { cat: (typeof CATEGORIES)[number]; rows: Row[]; off: ProgramsOff | undefined }) {
  const { title, unit } = cat;
  const value = (r: Row) => r[cat.key];
  const top = topOf(rows, cat.key, off);
  return (
    <Card title={title}>
      {top.length ? (
        <ol className="space-y-2 text-sm">
          {top.map((r, i) => (
            <li key={r.student_id} className="flex items-center justify-between gap-2">
              <span className="font-bold text-navy">{i + 1}. {r.name} <span className="text-xs font-normal text-ink-muted">{r.center}</span></span>
              <span className="tabular-nums text-gold-700">{num(value(r))} {unit}</span>
            </li>
          ))}
        </ol>
      ) : (
        <Empty>لا بيانات في هذه الفترة.</Empty>
      )}
    </Card>
  );
}

/** لوحة الأوائل (D104): الأكثر اجتهاداً (بأوزان تضعها الإدارة)، وتسميعاً، وحفظاً... مع فلاتر الفترة والمركز والبرنامج. */
export default async function LeaderboardPage({ searchParams }: { searchParams: Promise<{ from?: string; to?: string; center?: string; program?: string; circle?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  // برامج التحفيظ من القائمة (D128)
  const { data: progRows } = await supabase.from('hifz_programs').select('code, name').is('course_program_id', null).order('position');
  const programNames = new Map(((progRows ?? []) as { code: string; name: string }[]).map((p) => [p.code, p.name]));
  const program = sp.program && programNames.has(sp.program) ? sp.program : null;
  // D167: نطاق الدور النشط لمن جمع أدواراً (المعلم لحلقاته، والمشرف لمراكزه)
  const rs = await roleScope(supabase, me);
  let center = sp.center && /^[0-9a-f-]{36}$/i.test(sp.center) ? sp.center : null;
  let circleParam = sp.circle && /^[0-9a-f-]{36}$/i.test(sp.circle) ? sp.circle : null;
  if (rs?.circles) circleParam = rs.circles.find((c) => c.id === circleParam)?.id ?? rs.circles[0]?.id ?? null;
  if (rs?.centerIds) center = center && rs.centerIds.includes(center) ? center : rs.centerIds[0] ?? null;
  const [{ data, error }, { data: centers }] = await Promise.all([
    supabase.rpc('get_leaderboard', { p_from: isDate(sp.from) ? sp.from : null, p_to: isDate(sp.to) ? sp.to : null, p_center: center, p_program: program, p_circle: circleParam }),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
  ]);
  const res = (data ?? null) as { from: string; to: string; weights: Record<string, number>; rows: Row[]; circles: { id: string; name: string }[] | null; circle: string | null; programs_off?: ProgramsOff } | null;
  // D165: المعلم لوحته لحلقته (يختار من حلقاته)، والمشرف لمركزه، والإدارة للمراكز
  const circles = rs?.circles ?? res?.circles ?? null;
  // المشرف يختار من مراكزه فقط، والإدارة من كل المراكز
  const scope = centersWith(me, 'stats.read');
  const myCenters = (centers ?? []).filter((c) => (rs?.centerIds ? rs.centerIds.includes(c.id) : scope === 'all' || scope.includes(c.id)));
  const circle = rs?.circles ? circleParam : res?.circle ?? null;
  const rows = res?.rows ?? [];
  const sel = 'h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';
  return (
    <>
      <PageHeader title="لوحة الأوائل" subtitle={circles ? 'الأكثر اجتهاداً وتسميعاً وحفظاً في حلقتك خلال الفترة' : 'الأكثر اجتهاداً وتسميعاً وحفظاً في الفترة، ويمكن تصفيتها بالمركز والبرنامج'} />
      <Card>
        <form method="get" className="flex flex-wrap items-end gap-2">
          <label className="text-sm"><span className="mb-1 block font-bold text-gold-700">من :</span><input name="from" type="date" defaultValue={res?.from} className={sel} /></label>
          <label className="text-sm"><span className="mb-1 block font-bold text-gold-700">إلى :</span><input name="to" type="date" defaultValue={res?.to} className={sel} /></label>
          {circles ? (
            <label className="text-sm">
              <span className="mb-1 block font-bold text-gold-700">الحلقة :</span>
              <select name="circle" defaultValue={circle ?? ''} className={sel}>
                {circles.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </label>
          ) : (
            <label className="text-sm">
              <span className="mb-1 block font-bold text-gold-700">المركز :</span>
              <select name="center" defaultValue={center ?? ''} className={sel}>
                {rs?.centerIds ? null : <option value="">{myCenters.length > 1 ? 'كل المراكز' : 'مركزي'}</option>}
                {myCenters.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </label>
          )}
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">البرنامج :</span>
            <select name="program" defaultValue={program ?? ''} className={sel}>
              <option value="">كل البرامج</option>
              {[...programNames].map(([k, v]) => <option key={k} value={k}>{v}</option>)}
            </select>
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">عرض</button>
          {res ? <div className="ms-auto"><TableExport report="leaderboard" params={{ from: res.from, to: res.to, center, program, circle }} /></div> : null}
        </form>
      </Card>
      {error ? (
        <Empty>تعذّر حساب اللوحة: الفترة لا تتجاوز سنة.</Empty>
      ) : (
        <>
          <div className="mt-4 grid gap-4 md:grid-cols-3">
            {CATEGORIES.map((c) => <Top key={c.key} cat={c} rows={rows} off={res?.programs_off} />)}
          </div>
          <div className="mt-4">
            <Card title="الترتيب الكامل">
              {rows.length ? (
                <div className="overflow-x-auto">
                  <table className="w-full min-w-[44rem] border border-navy text-sm">
                    <thead>
                      <tr className="bg-gold text-navy">
                        {['#', 'الطالب', 'المركز', 'البرنامج', 'حفظ', 'مراجعة', 'قراءة', 'تثبيت', 'الحضور', 'النقاط'].map((h) => <th key={h} className="px-3 py-2 text-start font-bold">{h}</th>)}
                      </tr>
                    </thead>
                    <tbody>
                      {rows.map((r, i) => (
                        <tr key={r.student_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                          <td className="px-3 py-2 tabular-nums">{i + 1}</td>
                          <td className="px-3 py-2 font-bold text-navy">{r.name}</td>
                          <td className="px-3 py-2">{r.center}</td>
                          <td className="px-3 py-2">{r.program ? programNames.get(r.program) ?? r.program : '—'}</td>
                          <td className="px-3 py-2 tabular-nums">{num(r.new_pages)}</td>
                          <td className="px-3 py-2 tabular-nums">{num(r.review_pages)}</td>
                          <td className="px-3 py-2 tabular-nums">{num(r.reading_pages)}</td>
                          <td className="px-3 py-2 tabular-nums">{num(r.tathbeet_pages)}</td>
                          <td className="px-3 py-2 tabular-nums">{r.attendance_days}</td>
                          <td className="px-3 py-2 font-bold tabular-nums text-gold-700">{num(r.score)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : (
                <Empty>لا بيانات في هذه الفترة.</Empty>
              )}
            </Card>
          </div>
          {can(me, 'settings.manage') && res ? (
            <div className="mt-4">
              <Card title="معيار الاجتهاد: القيمة والوزن لكل بند">
                <p className="mb-3 text-sm text-ink-muted">نقاط الطالب = مجموع (ما أنجزه × وزن البند). الصفحات بكسورها، ويتغير الترتيب فور الحفظ. الأبواب الأخرى (الحفظ، التسميع...) ترتَّب بقيمها الخام.</p>
                <WeightsForm weights={res.weights} />
              </Card>
              <div className="mt-4">
                <Card title="البرامج المحتسبة في كل مقارنة">
                  <p className="mb-3 text-sm text-ink-muted">أزل العلامة ليخرج البرنامج من تلك المقارنة (مثل القراءة العربية من «الأكثر حفظاً»)، ويبقى في غيرها وفي الترتيب الكامل. يسري على الويب والتطبيق والتصدير.</p>
                  <ProgramsForm programs={[...programNames].map(([code, name]) => ({ code, name }))} initial={res.programs_off ?? {}} />
                </Card>
              </div>
            </div>
          ) : null}
        </>
      )}
    </>
  );
}
