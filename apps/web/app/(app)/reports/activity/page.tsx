import Link from 'next/link';
import { KindTag } from '@/components/CircleKind';
import { Card, Empty, PageHeader } from '@/components/ui';
import { buildGrid, periodFor, rangeFor, rankTeachers, toneFor, type Cell, type CircleRow, type GridMode, type TeacherRef, type Tone } from '@/lib/reports/recording-grid';
import { inScope, roleScope } from '@/lib/server/role-scope';
import { requireSession } from '@/lib/server/session';

const isDate = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s);
const MODES: { key: GridMode; label: string }[] = [
  { key: 'day', label: 'يومي' },
  { key: 'week', label: 'أسبوعي' },
  { key: 'month', label: 'شهري' },
];
const VIEWS = [
  { key: 'circles', label: 'حسب الحلقة' },
  { key: 'teachers', label: 'ترتيب المعلمين' },
] as const;
// ألوان الحالات لمعنى الحالة فقط: مسجَّل كله، وبعضه، ولا أحد
const TONE: Record<Tone, string> = {
  ok: 'bg-ok-bg text-ok-fg',
  warn: 'bg-warn-bg text-warn-fg',
  bad: 'bg-bad-bg text-bad-fg',
  none: 'text-ink-muted',
};

const dayFmt = new Intl.DateTimeFormat('ar-u-nu-latn', { weekday: 'short', day: 'numeric', month: 'numeric', timeZone: 'UTC' });
const monthFmt = new Intl.DateTimeFormat('ar-u-nu-latn', { month: 'long', year: 'numeric', timeZone: 'UTC' });
const at = (s: string) => new Date(`${s}T00:00:00Z`);

function label(mode: GridMode, b: { label: string; from: string; to: string }) {
  if (mode === 'day') return dayFmt.format(at(b.from));
  if (mode === 'week') return `من ${b.from.slice(5).replace('-', '/')} إلى ${b.to.slice(5).replace('-', '/')}`;
  return monthFmt.format(at(b.from));
}

function CellView({ mode, c }: { mode: GridMode; c: Cell }) {
  if (c.sessions === 0) return <td className="px-3 py-2 text-center text-xs text-ink-muted">لا حصة</td>;
  if (c.enrolled === 0) return <td className="px-3 py-2 text-center text-ink-muted">—</td>;
  const pct = `${Math.round((c.recorded / c.enrolled) * 100)}%`;
  return (
    <td className={`px-3 py-2 text-center tabular-nums ${TONE[c.tone]}`}>
      {mode === 'day' ? (
        <span className="font-bold">{c.recorded}/{c.enrolled}</span>
      ) : (
        <>
          <span className="font-bold">{pct}</span>
          <span className="ms-1 text-xs">({c.recorded}/{c.enrolled})</span>
        </>
      )}
    </td>
  );
}

/** متابعة التسجيل (spec/103): لكل حلقة ودورة كم طالباً سُجِّل له في كل يوم أو أسبوع أو شهر. النطاق من القاعدة (stats.read). */
export default async function ActivityPage({
  searchParams,
}: {
  searchParams: Promise<{ view?: string; mode?: string; from?: string; to?: string; center?: string; kind?: string }>;
}) {
  const sp = await searchParams;
  const mode: GridMode = sp.mode === 'week' || sp.mode === 'month' ? sp.mode : 'day';
  const view = sp.view === 'teachers' ? 'teachers' : 'circles';
  const kind = sp.kind === 'hifz' || sp.kind === 'course' ? sp.kind : null;
  const end = isDate(sp.to) ? (sp.to as string) : new Date().toISOString().slice(0, 10);
  const today = new Date().toISOString().slice(0, 10);
  const range = view === 'teachers' ? rangeFor(sp.from, sp.to, today) : null;
  const { from, to } = range ?? periodFor(mode, end);
  const { supabase, me } = await requireSession();
  const scope = await roleScope(supabase, me);
  const { data, error } = await supabase.rpc('circle_recording_report', { p_from: from, p_to: to, p_center: null, p_kind: kind });
  const all = inScope(((data as { circles?: CircleRow[] } | null)?.circles ?? []), scope);
  const centers = [...new Map(all.map((r) => [r.center_id, r.center])).entries()];
  const rows = sp.center ? all.filter((r) => r.center_id === sp.center) : all;
  const grid = buildGrid(rows, mode, end);
  const teachersByCircle: Record<string, TeacherRef[]> = {};
  if (view === 'teachers' && rows.length) {
    const { data: ct } = await supabase
      .from('circle_teachers')
      .select('circle_id, user_id, profiles(full_name)')
      .in('circle_id', rows.map((r) => r.circle_id))
      .eq('kind', 'main')
      .is('valid_to', null);
    for (const t of (ct ?? []) as unknown as { circle_id: string; user_id: string; profiles: { full_name: string } | { full_name: string }[] | null }[]) {
      const p = Array.isArray(t.profiles) ? t.profiles[0] : t.profiles;
      (teachersByCircle[t.circle_id] ??= []).push({ id: t.user_id, name: p?.full_name ?? '—' });
    }
  }
  const ranking = view === 'teachers' ? rankTeachers(rows, teachersByCircle, from, to) : [];
  const byCenter = new Map<string, typeof grid.rows>();
  for (const r of grid.rows) byCenter.set(r.circle.center, [...(byCenter.get(r.circle.center) ?? []), r]);
  const qs = (over: Record<string, string | undefined>) => {
    const p = new URLSearchParams();
    const cur: Record<string, string | undefined> = { view: view === 'teachers' ? view : undefined, mode, from: sp.from, to: sp.to, center: sp.center, kind: kind ?? undefined, ...over };
    for (const [k, v] of Object.entries(cur)) if (v) p.set(k, v);
    return `?${p.toString()}`;
  };

  return (
    <>
      <PageHeader title="متابعة التسجيل" subtitle="كم طالباً سجّل المعلم لهم في كل حلقة ودورة، ومقارنة الأيام والأسابيع والأشهر، وترتيب المعلمين بالتزامهم" />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <div className="flex overflow-hidden rounded-xl border-[1.5px] border-navy text-sm font-bold">
            {VIEWS.map((v) => (
              <Link key={v.key} href={qs({ view: v.key === 'teachers' ? 'teachers' : undefined })} className={`px-4 py-2.5 ${view === v.key ? 'bg-navy text-white' : 'text-navy'}`}>
                {v.label}
              </Link>
            ))}
          </div>
          {view === 'circles' ? <div className="flex overflow-hidden rounded-xl border-[1.5px] border-navy text-sm font-bold">
            {MODES.map((m) => (
              <Link key={m.key} href={qs({ mode: m.key })} className={`px-4 py-2.5 ${mode === m.key ? 'bg-navy text-white' : 'text-navy'}`}>
                {m.label}
              </Link>
            ))}
          </div> : null}
          <input type="hidden" name="mode" value={mode} />
          {view === 'teachers' ? <input type="hidden" name="view" value="teachers" /> : null}
          {view === 'teachers' ? (
            <label className="text-sm">
              <span className="mb-1 block font-bold text-gold-700">من :</span>
              <input name="from" type="date" defaultValue={from} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
            </label>
          ) : null}
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">{view === 'teachers' ? 'إلى :' : 'حتى :'}</span>
            <input name="to" type="date" defaultValue={view === 'teachers' ? to : end} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">المركز :</span>
            <select name="center" defaultValue={sp.center ?? ''} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm">
              <option value="">كل المراكز</option>
              {centers.map(([id, name]) => <option key={id} value={id}>{name}</option>)}
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">النوع :</span>
            <select name="kind" defaultValue={kind ?? ''} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm">
              <option value="">تحفيظ ودورات</option>
              <option value="hifz">تحفيظ</option>
              <option value="course">دورات</option>
            </select>
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy px-4 text-sm font-bold text-navy">عرض</button>
        </form>
        {error ? (
          <Empty>تعذّر حساب التقرير.</Empty>
        ) : view === 'teachers' && range?.error ? (
          <Empty>{range.error === 'order' ? 'تاريخ البداية بعد تاريخ النهاية.' : 'الفترة أطول من 125 يوماً؛ اختر فترة أقصر.'}</Empty>
        ) : view === 'teachers' ? (
          ranking.length ? (
            <div className="overflow-x-auto">
              <table className="w-full min-w-[40rem] border border-navy text-sm">
                <thead>
                  <tr className="bg-gold text-navy">
                    <th className="px-3 py-2 text-center font-bold">الترتيب</th>
                    <th className="px-3 py-2 text-start font-bold">المعلم</th>
                    <th className="px-3 py-2 text-center font-bold">الحلقات</th>
                    <th className="px-3 py-2 text-center font-bold">نسبة التسجيل</th>
                    <th className="px-3 py-2 text-center font-bold">أيام الحصص</th>
                    <th className="px-3 py-2 text-center font-bold">أيام بلا تسجيل</th>
                  </tr>
                </thead>
                <tbody>
                  {ranking.map((t, i) => (
                    <tr key={t.id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className="px-3 py-2 text-center font-bold tabular-nums text-navy">{t.rank}</td>
                      <td className="px-3 py-2 font-bold text-navy">{t.name}</td>
                      <td className="px-3 py-2 text-center tabular-nums">{t.circles}</td>
                      <td className={`px-3 py-2 text-center tabular-nums ${TONE[toneFor(t.recorded, t.enrolled, t.sessions)]}`}>
                        <span className="font-bold">{Math.round((t.recorded / t.enrolled) * 100)}%</span>
                        <span className="ms-1 text-xs">({t.recorded}/{t.enrolled})</span>
                      </td>
                      <td className="px-3 py-2 text-center tabular-nums">{t.sessions}</td>
                      <td className="px-3 py-2 text-center tabular-nums">{t.missedDays || '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : (
            <Empty>لا حصص مسجَّلة لمعلمين في هذه الفترة.</Empty>
          )
        ) : rows.length ? (
          <div className="overflow-x-auto">
            <table className="w-full min-w-[40rem] border border-navy text-sm">
              <thead>
                <tr className="bg-gold text-navy">
                  <th className="px-3 py-2 text-start font-bold">الحلقة</th>
                  {grid.buckets.map((b) => <th key={b.from} className="px-3 py-2 text-center font-bold">{label(mode, b)}</th>)}
                </tr>
              </thead>
              {[...byCenter.entries()].map(([center, list]) => (
                <tbody key={center}>
                  <tr className="bg-navy text-white">
                    <td colSpan={grid.buckets.length + 1} className="px-3 py-2 font-bold">{center}</td>
                  </tr>
                  {list.map(({ circle, cells }, i) => (
                    <tr key={circle.circle_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className="px-3 py-2">
                        <Link href={`/circles/${circle.circle_id}/day?date=${to}`} className="font-bold text-navy hover:underline">{circle.circle}</Link>
                        <span className="ms-2 inline-flex flex-wrap items-center gap-1 align-middle">
                          <KindTag type={circle.kind} short />
                          {circle.weekly ? <span className="rounded-full border border-line px-2 py-0.5 text-xs font-bold text-ink-muted">أسبوعي</span> : null}
                          {circle.weekly_overdue_days ? (
                            <span className="rounded-full border border-bad-bd bg-bad-bg px-2 py-0.5 text-xs font-bold text-bad-fg">
                              متأخرة عن الرصد منذ {circle.weekly_overdue_days} يوماً
                            </span>
                          ) : null}
                        </span>
                      </td>
                      {cells.map((c, j) => <CellView key={grid.buckets[j]?.from} mode={mode} c={c} />)}
                    </tr>
                  ))}
                </tbody>
              ))}
            </table>
          </div>
        ) : (
          <Empty>لا حلقات في نطاق صلاحيتك.</Empty>
        )}
        <p className="mt-3 text-xs text-ink-muted">
          المسجَّل: من له حضور (حاضر أو غائب أو معذور) أو عمل في ذلك اليوم. وتُحسب أيام الحصص فقط. الحلقة الأسبوعية تُحسب في يوم رصدها.
          {view === 'teachers' ? ' ترتيب المعلمين: مجموع المسجَّلين ÷ مجموع المنضمّين في أيام الحصص من تاريخ البداية إلى تاريخ النهاية (حتى 125 يوماً)، والمعلم الأساسي للحلقة هو المحتسَب.' : ''}
        </p>
      </Card>
    </>
  );
}
