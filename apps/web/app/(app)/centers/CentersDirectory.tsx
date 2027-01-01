'use client';

// صفحة «المراكز» بتصميم المالك من فيجما (spec/139).
// المقاسات بعرض الحاوية لا الشاشة: الشريط الجانبي يأخذ من العرض.
import dynamic from 'next/dynamic';
import Link from 'next/link';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { KindTag } from '@/components/CircleKind';
import { Icon } from '@/components/icons';
import { Modal } from '@/components/Modal';
import { btnGold, Notice } from '@/components/ui';
import { attendancePct, CENTER_NEEDS, centersHref, countriesOf, coursesWord, filterCenters, hifzWord, matchesNeed, NO_CENTER_FILTERS, nothingRecorded, periodRange, sortCenters, STATUSES, statsMap, studentsWord, TYPES, type CenterFilters, type CenterRow, type CenterSort, type Period, type StatsMap } from '@/lib/centers-directory';
import { rpc } from '@/lib/client-api';
import { countryName } from '@/lib/countries';
import { formatQuarters } from '@/lib/quarters';

const CenterCreateForm = dynamic(() => import('./CenterCreateForm').then((m) => m.CenterCreateForm), { loading: () => <p role="status">جارٍ تحميل نموذج المركز…</p> });

const VIEW_KEY = 'centers-view';
const PATHS = {
  sort: 'm8 9 4-4 4 4m-8 6 4 4 4-4',
  down: 'm6 9 6 6 6-6',
  left: 'm14 6-6 6 6 6',
  table: 'M4 5h16v14H4zM4 10h16M4 14.5h16M10 10v9',
  cards: 'M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z',
  info: 'M12 11v5m0-8h.01M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0Z',
} as const;
function Glyph({ name, className = 'h-4 w-4' }: { name: keyof typeof PATHS; className?: string }) {
  return <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.65} strokeLinecap="round" strokeLinejoin="round" className={`shrink-0 ${className}`}><path d={PATHS[name]} /></svg>;
}

const btn = 'inline-flex min-h-11 items-center justify-center gap-1.5 rounded-lg px-3 text-sm font-bold';
const secondary = `${btn} border border-line bg-white text-navy hover:bg-navy-50`;
const goldText = `${btn} text-gold-700 hover:bg-gold-soft`;
const iconBtn = 'inline-grid h-11 w-9 shrink-0 place-items-center rounded-lg text-navy hover:bg-navy-100';
const WIDE = 'hidden [@container(min-width:1000px)]:table-cell';
const PERIODS: [Period, string][] = [['current', 'هذا الشهر'], ['previous', 'الشهر الماضي']];

const Unrecorded = () => <span className="text-sm text-ink-muted">لم يُرصد بعد</span>;

function Attendance({ pct }: { pct: number | null }) {
  if (pct === null) return <Unrecorded />;
  return (
    <div className="w-24 max-w-full">
      <bdi dir="ltr" className="text-sm font-extrabold tabular-nums text-navy">{pct}%</bdi>
      <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full bg-navy-100"><div className="h-full rounded-full bg-navy" style={{ width: `${pct}%` }} /></div>
    </div>
  );
}

function Program({ kind, groups, students }: { kind: 'hifz' | 'course'; groups: number; students: number }) {
  if (!groups) return <span className="text-sm text-ink-muted">{kind === 'hifz' ? 'لا حلقات' : 'لا دورات'}</span>;
  return (
    <div className="grid justify-items-start gap-0.5">
      <KindTag type={kind} label={kind === 'hifz' ? hifzWord(groups) : coursesWord(groups)} />
      <span className="ps-1 text-sm tabular-nums text-ink-muted">{studentsWord(students)}</span>
    </div>
  );
}

const Tags = ({ r }: { r: CenterRow }) => (
  <>
    {r.online ? <span className="rounded-md bg-navy-50 px-1.5 text-xs font-bold leading-5 text-navy">أونلاين</span> : null}
    {r.active ? null : <span className="rounded-md bg-bad-bg px-1.5 text-xs font-bold leading-5 text-bad-fg">موقوف</span>}
  </>
);

function Identity({ r }: { r: CenterRow }) {
  return (
    <div className="min-w-0">
      <Link href={`/centers/${r.id}`} prefetch={false} onClick={(e) => e.stopPropagation()} className="text-base font-extrabold leading-6 text-navy hover:underline">{r.name}</Link>
      <div className="flex flex-wrap items-center gap-x-1.5 text-sm leading-5 text-ink-muted"><span>{countryName(r.country)} · <bdi>{r.currency}</bdi></span><Tags r={r} /></div>
    </div>
  );
}

function Supervisor({ r }: { r: CenterRow }) {
  if (r.supervisor) return <span className="text-sm font-bold text-ink">{r.supervisor}</span>;
  return (
    <span className="flex flex-wrap items-center gap-x-2 text-sm font-bold">
      <span className="inline-flex items-center gap-1 text-warn-fg">{Icon.alert('h-4 w-4')}لم يُعيَّن</span>
      {r.canAssign ? <Link href={`/centers/${r.id}?tab=staff`} prefetch={false} onClick={(e) => e.stopPropagation()} className="inline-flex min-h-11 items-center whitespace-nowrap text-gold-700 underline decoration-gold underline-offset-4">تعيين مشرف</Link> : null}
    </span>
  );
}

export interface CentersDirectoryProps {
  rows: CenterRow[];
  /** الطلاب النشطون في كل المراكز */
  students: number;
  initial: CenterFilters;
  loaded: { period: Period; stats: StatsMap; failed?: boolean };
  today: string;
  canCreate: boolean;
}
type Overlay = { type: 'filters' } | { type: 'create' } | { type: 'details'; id: string };

export function CentersDirectory({ rows: all, students, initial, loaded, today, canCreate }: CentersDirectoryProps) {
  const [filters, setFilters] = useState(initial);
  const [sort, setSort] = useState<{ key: CenterSort; desc: boolean }>({ key: 'name', desc: false });
  const [view, setView] = useState<'table' | 'cards'>('table');
  const [overlay, setOverlay] = useState<Overlay | null>(null);
  const [fetched, setFetched] = useState<Partial<Record<Period, StatsMap>>>({});
  const [failed, setFailed] = useState<string | null>(loaded.failed ? 'حدّث الصفحة للمحاولة من جديد' : null);
  const [notice, setNotice] = useState('');

  // المرشحات في الرابط: الرجوع من صفحة المركز يعيد القائمة كما كانت
  const href = centersHref(filters);
  const lastHref = useRef(href);
  useEffect(() => {
    if (lastHref.current === href) return;
    lastHref.current = href;
    window.history.replaceState(null, '', href);
  }, [href]);
  useEffect(() => {
    try { if (localStorage.getItem(VIEW_KEY) === 'cards') setView('cards'); } catch { /* المتصفح يمنع التخزين */ }
  }, []);
  useEffect(() => {
    if (!notice) return;
    const t = setTimeout(() => setNotice(''), 3500);
    return () => clearTimeout(t);
  }, [notice]);

  const { period } = filters;
  const current = loaded.period === period ? loaded.stats : fetched[period];
  const stats = current ?? {};
  const loading = !current && !failed;

  async function pickPeriod(next: Period) {
    // تنبيه الحضور يخص الفترة السابقة
    setFilters((f) => ({ ...f, period: next, need: f.need === 'attendance' ? '' : f.need }));
    setFailed(null);
    if (next === loaded.period || fetched[next]) return;
    const range = periodRange(next, today);
    const res = await rpc<unknown>('center_overview', { p_from: range.from, p_to: range.to });
    if (res.ok) setFetched((f) => ({ ...f, [next]: statsMap(res.data) }));
    else setFailed(res.message);
  }
  function pickView(v: 'table' | 'cards') {
    setView(v);
    try { localStorage.setItem(VIEW_KEY, v); } catch { /* الاختيار لهذه الزيارة فقط */ }
  }

  const set = (patch: Partial<CenterFilters>) => setFilters((f) => ({ ...f, ...patch }));
  const clear = () => set(NO_CENTER_FILTERS);
  const rows = sortCenters(filterCenters(all, filters, stats), sort.key, sort.desc, stats);
  const active = all.filter((r) => r.active);
  const single = all.length <= 1;
  const showStats = loading || Object.keys(stats).length > 0;
  const early = !loading && nothingRecorded(all, stats);
  const needs = CENTER_NEEDS.map(([key, label]) => ({ key, label, count: key === 'attendance' && early ? 0 : all.filter((r) => matchesNeed(r, key, stats)).length })).filter((n) => n.count || filters.need === n.key);
  const countries = countriesOf(all);
  const monthLabel = new Date(`${periodRange(period, today).from}T00:00:00Z`).toLocaleDateString('ar-EG-u-nu-latn', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const labelIn = (options: readonly (readonly [string, string])[], v: string) => options.find(([k]) => k === v)?.[1];
  const chips = ([
    ['q', filters.q.trim()],
    ['country', filters.country && countryName(filters.country)],
    ['type', labelIn(TYPES, filters.type)],
    ['status', labelIn(STATUSES, filters.status)],
    ['need', labelIn(CENTER_NEEDS, filters.need)],
  ] as [keyof CenterFilters, string | undefined][]).filter(([, label]) => label);
  const target = overlay?.type === 'details' ? all.find((r) => r.id === overlay.id) : undefined;
  const sum = (k: 'hifz' | 'courses') => active.reduce((n, r) => n + r[k], 0);

  const dots = <span className="text-sm text-ink-muted">…</span>;
  const attendance = (r: CenterRow): ReactNode => (loading ? dots : stats[r.id] ? <Attendance pct={attendancePct(stats[r.id])} /> : <span className="text-ink-muted">—</span>);
  const pages = (r: CenterRow, k: 'new_quarters' | 'review_quarters'): ReactNode => {
    if (loading) return dots;
    const s = stats[r.id];
    return !s ? <span className="text-ink-muted">—</span> : s[k] > 0 ? <span className="text-sm font-bold text-navy">{formatQuarters(s[k])}</span> : <Unrecorded />;
  };

  const sortBtn = (key: CenterSort, label: string) => {
    const on = sort.key === key;
    return (
      <button type="button" title={`ترتيب حسب ${label}`} onClick={() => setSort({ key, desc: on ? !sort.desc : key !== 'name' })} className={`inline-flex min-h-11 items-center gap-0.5 whitespace-nowrap text-start font-extrabold hover:text-gold-700 ${on ? 'text-gold-700' : ''}`}>
        {label}<Glyph name={on ? 'down' : 'sort'} className={`h-3.5 w-3.5 ${on && !sort.desc ? 'rotate-180' : ''}`} />
      </button>
    );
  };
  const ariaSort = (...keys: CenterSort[]) => (keys.includes(sort.key) ? (sort.desc ? 'descending' : 'ascending') : 'none');
  const choices = (legend: string, key: 'country' | 'type' | 'status', options: readonly (readonly [string, string])[]) => (
    <fieldset>
      <legend className="mb-2 text-sm font-bold text-gold-700">{legend}</legend>
      <div className="flex flex-wrap gap-2">
        {[['', 'الكل'] as const, ...options].map(([v, label]) => <button key={v} type="button" aria-pressed={filters[key] === v} className={filters[key] === v ? `${btn} bg-navy text-white` : secondary} onClick={() => set({ [key]: v })}>{label}</button>)}
      </div>
    </fieldset>
  );
  const details = (r: CenterRow) => setOverlay({ type: 'details', id: r.id });
  const detailsBtn = (r: CenterRow) => <button type="button" title="أرقام المركز" aria-label={`أرقام ${r.name}`} className={iconBtn} onClick={(e) => { e.stopPropagation(); details(r); }}><Glyph name="info" className="h-[18px] w-[18px]" /></button>;
  const openLink = (r: CenterRow) => <Link href={`/centers/${r.id}`} prefetch={false} title="فتح المركز" aria-label={`فتح ${r.name}`} className={iconBtn} onClick={(e) => e.stopPropagation()}><Glyph name="left" /></Link>;

  return (
    <div className="[container-type:inline-size]">
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-[28px] font-extrabold leading-tight text-navy">مراكز الأكاديمية</h1>
          <p className="mt-1 text-sm text-ink-muted">
            {[`المراكز النشطة: ${active.length}`, `الطلاب النشطون: ${students}`, `حلقات التحفيظ: ${sum('hifz')}`, `الدورات القائمة: ${sum('courses')}`].join(' · ')}
          </p>
        </div>
        {canCreate ? <button type="button" className={btnGold} onClick={() => setOverlay({ type: 'create' })}>{Icon.plus('h-4 w-4')}إضافة مركز</button> : null}
      </div>

      {needs.length ? (
        <section aria-label="يحتاج إلى إجراء" className="mb-1 flex flex-wrap items-center gap-x-4 rounded-xl border-s-2 border-gold bg-gold-soft px-3 py-1">
          <h2 className="flex items-center gap-1.5 text-sm font-extrabold text-gold-700">{Icon.alert('h-4 w-4')}يحتاج إلى إجراء</h2>
          <div className="flex min-w-0 flex-wrap items-center gap-1">
            {needs.map((n) => {
              const on = filters.need === n.key;
              return (
                <button key={n.key} type="button" aria-pressed={on} onClick={() => set({ need: on ? '' : n.key })} className={`inline-flex min-h-11 items-center gap-1.5 rounded-lg px-2 text-sm font-bold ${on ? 'bg-navy text-white' : 'text-navy hover:bg-white/75'}`}>
                  {n.label}<bdi className={`rounded-md bg-white px-1.5 text-xs font-extrabold leading-5 ${on ? 'text-navy' : 'text-gold-700'}`}>{n.count}</bdi>
                </button>
              );
            })}
          </div>
        </section>
      ) : null}

      <section aria-label="البحث والتصفية" className="sticky top-16 z-20 grid gap-2 bg-paper pb-2 pt-3">
        <div className="flex min-w-0 flex-wrap items-center gap-2">
          {single ? null : (
            <>
              <label className="flex min-h-11 min-w-0 flex-[1_1_100%] items-center gap-2 rounded-lg border border-line bg-white px-3 text-ink-muted focus-within:ring-2 focus-within:ring-navy [@container(min-width:680px)]:flex-1">
                {Icon.search('h-[18px] w-[18px] shrink-0')}
                <input type="search" value={filters.q} onChange={(e) => set({ q: e.target.value })} aria-label="ابحث باسم المركز أو المشرف" placeholder="ابحث باسم المركز أو المشرف" className="min-h-10 min-w-0 flex-1 bg-transparent text-sm text-ink outline-none placeholder:text-ink-muted focus-visible:outline-none" />
              </label>
              <button type="button" className={`${secondary} shrink-0`} onClick={() => setOverlay({ type: 'filters' })}>{Icon.filter('h-4 w-4')}تصفية</button>
            </>
          )}
          <select aria-label="الفترة" value={period} onChange={(e) => void pickPeriod(e.target.value as Period)} className="min-h-11 rounded-lg border border-line bg-white px-3 text-sm font-bold text-navy">
            {PERIODS.map(([k, label]) => <option key={k} value={k}>{label}</option>)}
          </select>
          {single ? null : (
            <div role="group" aria-label="طريقة العرض" className="hidden gap-0.5 rounded-lg border border-line bg-white p-0.5 [@container(min-width:680px)]:flex">
              {([['table', 'جدول'], ['cards', 'بطاقات']] as const).map(([k, label]) => <button key={k} type="button" aria-pressed={view === k} onClick={() => pickView(k)} className={`inline-flex min-h-10 items-center gap-1.5 rounded-md px-2.5 text-sm font-bold ${view === k ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}><Glyph name={k} />{label}</button>)}
            </div>
          )}
        </div>
        <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-sm">
          <p aria-live="polite" className="font-bold tabular-nums text-ink-muted">عرض {rows.length} من {all.length}</p>
          <p className="inline-flex items-center gap-1.5 text-ink-muted">{Icon.today('h-4 w-4')}{monthLabel}</p>
        </div>
        {chips.length ? (
          <div className="flex flex-wrap items-center gap-1.5">
            {chips.map(([k, label]) => <button key={k} type="button" aria-label={`إزالة «${label}»`} onClick={() => set({ [k]: '' })} className="inline-flex min-h-9 max-w-full items-center gap-1.5 rounded-lg border border-navy-100 bg-navy-50 px-2.5 text-sm font-bold text-navy"><span className="truncate">{label}</span>{Icon.close('h-3.5 w-3.5 shrink-0')}</button>)}
            <button type="button" className={`${goldText} !min-h-9`} onClick={clear}>مسح الكل</button>
          </div>
        ) : null}
      </section>

      {failed ? <div className="mb-2"><Notice kind="error">تعذّر تحميل أرقام الفترة: {failed}</Notice></div> : null}
      {early ? (
        <p className="mb-2 flex flex-wrap items-center gap-x-2 rounded-lg border border-line bg-white px-3 text-sm text-ink-muted">
          <Glyph name="info" /><span className="py-3">لم يُرصد حضور في {monthLabel} بعد.</span>
          {period === 'current' ? <button type="button" className="min-h-11 font-bold text-gold-700 underline underline-offset-4" onClick={() => void pickPeriod('previous')}>عرض الشهر الماضي</button> : null}
        </p>
      ) : null}

      {!rows.length ? (
        <section className="grid justify-items-center gap-3 rounded-xl border border-line bg-white px-4 py-12 text-center">
          <span className="grid h-12 w-12 place-items-center rounded-xl bg-navy-50 text-navy">{all.length ? Icon.search('h-6 w-6') : Icon.structure('h-6 w-6')}</span>
          <h2 className="text-lg font-extrabold text-navy">{all.length ? 'لا توجد نتائج' : 'لا مراكز ظاهرة لك بعد'}</h2>
          {all.length ? <><p className="text-sm text-ink-muted">جرّب اسماً آخر أو امسح التصفية لعرض القائمة.</p><button type="button" className={secondary} onClick={clear}>مسح التصفية</button></> : null}
        </section>
      ) : (
        <>
          {view === 'table' ? (
            <div className="hidden overflow-hidden rounded-xl border border-line bg-white [@container(min-width:680px)]:block">
              <table className="w-full border-collapse text-sm">
                <thead className="border-b border-line bg-gold-soft text-navy">
                  <tr>
                    <th scope="col" aria-sort={ariaSort('name')} className="px-4 text-start">{sortBtn('name', 'المركز')}</th>
                    <th scope="col" className="px-2 text-start font-extrabold">المشرف</th>
                    <th scope="col" aria-sort={ariaSort('hifz', 'hifzStudents')} className="px-2 text-start"><div className="flex gap-x-1.5">{sortBtn('hifz', 'التحفيظ')}<span className="hidden [@container(min-width:1000px)]:inline">{sortBtn('hifzStudents', 'طلابه')}</span></div></th>
                    <th scope="col" aria-sort={ariaSort('courses', 'courseStudents')} className="px-2 text-start"><div className="flex gap-x-1.5">{sortBtn('courses', 'الدورات')}<span className="hidden [@container(min-width:1000px)]:inline">{sortBtn('courseStudents', 'طلابها')}</span></div></th>
                    <th scope="col" aria-sort={ariaSort('staff')} className={`${WIDE} px-2 text-start`}>{sortBtn('staff', 'الطاقم')}</th>
                    {showStats ? <th scope="col" aria-sort={ariaSort('attendance')} className="px-2 text-start">{sortBtn('attendance', 'الحضور')}</th> : null}
                    {showStats ? <th scope="col" aria-sort={ariaSort('memorized')} className={`${WIDE} px-2 text-start`}>{sortBtn('memorized', 'الحفظ الجديد')}</th> : null}
                    <th scope="col"><span className="sr-only">إجراءات</span></th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-line">
                  {rows.map((r, i) => (
                    <tr key={r.id} onClick={() => details(r)} className={`cursor-pointer hover:bg-gold-50 ${i % 2 ? 'bg-navy-50/70' : 'bg-white'}`}>
                      <td className={`px-4 py-1.5 ${r.active && !r.supervisor ? 'border-s-4 border-s-gold' : ''}`}><Identity r={r} /></td>
                      <td className="px-2"><Supervisor r={r} /></td>
                      <td className="px-2 py-1"><Program kind="hifz" groups={r.hifz} students={r.hifzStudents} /></td>
                      <td className="px-2 py-1"><Program kind="course" groups={r.courses} students={r.courseStudents} /></td>
                      <td className={`${WIDE} px-2 font-extrabold tabular-nums text-navy`}>{r.staff}</td>
                      {showStats ? <td className="px-2">{attendance(r)}</td> : null}
                      {showStats ? <td className={`${WIDE} px-2`}>{pages(r, 'new_quarters')}</td> : null}
                      <td className="pe-2"><div className="flex justify-end">{detailsBtn(r)}{openLink(r)}</div></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : null}

          <div className={`grid gap-3 [@container(min-width:680px)]:grid-cols-[repeat(auto-fill,minmax(310px,1fr))] ${view === 'table' ? '[@container(min-width:680px)]:hidden' : ''}`}>
            {rows.map((r) => (
              <article key={r.id} onClick={() => details(r)} className={`grid min-w-0 cursor-pointer content-start gap-2.5 rounded-2xl border bg-white p-3.5 hover:border-gold ${r.active && !r.supervisor ? 'border-gold-300' : 'border-line'}`}>
                <div className="flex items-start justify-between gap-2"><Identity r={r} /><div className="flex">{detailsBtn(r)}{openLink(r)}</div></div>
                <div className="flex min-h-8 items-center gap-1.5 text-ink-muted">{Icon.user('h-4 w-4 shrink-0')}<Supervisor r={r} /></div>
                <div className="grid grid-cols-2 gap-2 border-y border-line py-2.5">
                  <Program kind="hifz" groups={r.hifz} students={r.hifzStudents} />
                  <Program kind="course" groups={r.courses} students={r.courseStudents} />
                </div>
                <dl className="grid grid-cols-[1fr_auto] items-center gap-x-3 gap-y-2 text-sm">
                  {showStats ? <><dt className="font-bold text-gold-700">الحضور</dt><dd>{attendance(r)}</dd><dt className="font-bold text-gold-700">الحفظ الجديد</dt><dd>{pages(r, 'new_quarters')}</dd></> : null}
                  <dt className="font-bold text-gold-700">الطاقم</dt><dd className="font-extrabold tabular-nums text-navy">{r.staff}</dd>
                </dl>
              </article>
            ))}
          </div>
        </>
      )}

      {overlay?.type === 'filters' ? (
        <Modal title="تصفية المراكز" close={() => setOverlay(null)}>
          <div className="grid gap-5">
            {choices('الدولة', 'country', countries)}
            {choices('النوع', 'type', TYPES)}
            {choices('الحالة', 'status', STATUSES)}
            <div className="flex justify-between gap-2 border-t border-line pt-3">
              <button type="button" className={goldText} onClick={clear}>مسح الكل</button>
              <button type="button" className={`${btn} bg-navy text-white hover:bg-navy-900`} onClick={() => setOverlay(null)}>عرض النتائج ({rows.length})</button>
            </div>
          </div>
        </Modal>
      ) : null}

      {overlay?.type === 'create' && canCreate ? (
        <Modal side title="إضافة مركز" close={() => setOverlay(null)}>
          <CenterCreateForm onCancel={() => setOverlay(null)} onSaved={(name) => { setOverlay(null); clear(); setNotice(`أُضيف «${name}»`); }} />
        </Modal>
      ) : null}

      {target ? (
        <Modal key={target.id} side title="بطاقة المركز" close={() => setOverlay(null)}>
          <div className="grid gap-5">
            <div>
              <h3 className="text-xl font-extrabold leading-7 text-navy">{target.name}</h3>
              <p className="text-sm text-ink-muted">{countryName(target.country)} · <bdi>{target.currency}</bdi> · <bdi>{target.code}</bdi></p>
              <div className="mt-2 flex gap-1.5 text-xs font-bold">
                <span className="rounded-md bg-navy-50 px-2 py-0.5 text-navy">{target.online ? 'أونلاين' : 'حضوري'}</span>
                <span className={`rounded-md px-2 py-0.5 ${target.active ? 'bg-ok-bg text-ok-fg' : 'bg-bad-bg text-bad-fg'}`}>{target.active ? 'نشط' : 'موقوف'}</span>
              </div>
            </div>
            <div className="rounded-xl border border-line bg-paper p-3">
              <p className="text-sm font-bold text-gold-700">المشرف</p>
              <Supervisor r={target} />
              <p className="mt-2 text-sm font-bold text-gold-700">الطاقم : <span className="tabular-nums text-navy">{target.staff}</span></p>
            </div>
            <div className="grid grid-cols-2 gap-2">
              <section className="grid content-start gap-2 rounded-xl border border-line p-3"><h4 className="text-sm font-bold text-gold-700">التحفيظ</h4><Program kind="hifz" groups={target.hifz} students={target.hifzStudents} /></section>
              <section className="grid content-start gap-2 rounded-xl border border-line p-3"><h4 className="text-sm font-bold text-gold-700">الدورات القائمة</h4><Program kind="course" groups={target.courses} students={target.courseStudents} /></section>
            </div>
            {stats[target.id] || loading ? (
              <section>
                <h4 className="mb-1 font-extrabold text-navy">أرقام {monthLabel}</h4>
                <dl className="divide-y divide-line rounded-xl border border-line px-3 text-sm">
                  {([
                    ['الحضور', attendance(target)],
                    ['الحفظ الجديد', pages(target, 'new_quarters')],
                    ['المراجعة', pages(target, 'review_quarters')],
                    ['الاختبارات المعتمدة', stats[target.id]?.exams ?? dots],
                    ['الناجحون', stats[target.id] ? (stats[target.id]!.results ? `${stats[target.id]!.passed} من ${stats[target.id]!.results}` : '—') : dots],
                  ] as [string, ReactNode][]).map(([label, value]) => <div key={label} className="grid min-h-11 grid-cols-2 items-center gap-2 py-2"><dt className="font-bold text-gold-700">{label}</dt><dd className="font-bold tabular-nums text-navy">{value}</dd></div>)}
                </dl>
              </section>
            ) : null}
            <Link href={`/centers/${target.id}`} className={`${btn} border border-gold/40 bg-gold-gradient text-navy-900 shadow-sm`}>فتح صفحة المركز<Glyph name="left" /></Link>
          </div>
        </Modal>
      ) : null}

      {notice ? <div role="status" className="fixed bottom-4 end-4 z-50 rounded-xl bg-navy px-4 py-3 text-sm font-bold text-white shadow-lift">{notice}</div> : null}
    </div>
  );
}
