'use client';

// عرض الدورات بتصميم المالك من فيجما (spec/136، D305): ثلاثة أشكال بزر تبديل، في قسم الدورات وصفحة المركز.
// المقاسات بعرض الحاوية لا الشاشة: الشريط الجانبي يأخذ من العرض.
import Link from 'next/link';
import { useEffect, useState, type CSSProperties, type ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { circleHref } from '@/lib/circle-href';
import type { CourseStage, CourseView } from '@/lib/course-states';
import { Badge } from '@/components/ui';
import { lacksTeacher } from '@/lib/vacant-circle';
import { courseRemaining, filterCourses, finishedFlags, graduatesWord, sortByEnd, sortCourses, ymd, type CourseRow } from '@/lib/courses-table';

const STATE_LABEL: Record<CourseView, string> = { running: 'الدورات القائمة', finished: 'الدورات المنتهية', stopped: 'الدورات الموقوفة' };
const EMPTY: Record<CourseView, string> = { running: 'لا دورات قائمة.', finished: 'لا دورات منتهية بعد.', stopped: 'لا دورات موقوفة.' };
const LAYOUTS = [
  ['ledger', 'السجلّ المنظّم', 'M4 5h16v14H4zM4 9h16M4 13h16m-10-4v10'],
  ['timeline', 'المسار الزمني', 'M5 3v18m4-15h10M9 12h7m-7 6h11M4 6h2m-2 6h2m-2 6h2'],
  ['cards', 'بطاقات الدورات', 'M4 4h7v7H4zm9 0h7v7h-7zm-9 9h7v7H4zm9 0h7v7h-7z'],
] as const;
type Layout = (typeof LAYOUTS)[number][0];
const LAYOUT_KEY = 'courses-layout';

const STAGE_TONE: Record<CourseStage | 'none', string> = {
  none: 'bg-bad-bg text-bad-fg',
  exam: 'bg-info-bg text-info-fg',
  approval: 'bg-gold-soft text-gold-700',
  certificates: 'bg-ok-bg text-ok-fg',
  no_graduates: 'bg-navy-50 text-navy',
};

const endLabel = (c: CourseRow) => (c.state === 'finished' ? 'تاريخ النهاية' : 'تاريخ النهاية المتوقع');

function DateValue({ value }: { value: string | null }) {
  return <bdi dir="ltr" className="inline-block whitespace-nowrap text-sm font-bold leading-6 tabular-nums text-navy">{ymd(value)}</bdi>;
}

function Identity({ c }: { c: CourseRow }) {
  const flags = c.state === 'finished' ? finishedFlags(c) : null;
  return (
    <div className="min-w-0">
      <Link href={circleHref({ id: c.circle_id, type: 'course' })} className="block py-1 text-base font-extrabold leading-snug text-navy decoration-gold underline-offset-4 hover:underline">{c.name}</Link>
      <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-ink-muted">
        {c.sub_code ? <bdi dir="ltr" className="rounded-md bg-navy-50 px-2 py-0.5 font-bold text-navy">{c.sub_code}</bdi> : null}
        {c.group_note ? <span>{c.group_note}</span> : null}
        {flags ? <span>{flags}</span> : null}
      </div>
    </div>
  );
}

function Teacher({ c }: { c: CourseRow }) {
  if (lacksTeacher({ active: c.state === 'running', students: c.enrolled, teacher: c.teacher })) return <Badge tone="gold">بلا معلم</Badge>;
  return <span className={c.teacher ? '' : 'text-ink-muted'}>{c.teacher ?? 'لم يُعيَّن'}</span>;
}

function Metadata({ c, center }: { c: CourseRow; center: ReactNode }) {
  return (
    <div className="flex flex-wrap gap-x-4 gap-y-1 text-sm text-ink-muted">
      {center ? <span className="inline-flex items-center gap-1.5">{Icon.pin('h-4 w-4 shrink-0')}{center}</span> : null}
      <span className="inline-flex items-center gap-1.5">{Icon.user('h-4 w-4 shrink-0')}<Teacher c={c} /></span>
    </div>
  );
}

function Dates({ c, track = false }: { c: CourseRow; track?: boolean }) {
  const fields: [string, string | null][] = [['تاريخ البداية', c.start_date], [endLabel(c), c.end_date], ...(c.state === 'finished' ? [['تاريخ الاختبار', c.exam_date] as [string, string | null]] : [])];
  return (
    <dl className={`grid gap-2 ${c.state === 'finished' ? 'grid-cols-3' : 'grid-cols-2'} ${track ? 'border-t border-gold pt-3' : ''}`}>
      {fields.map(([label, value]) => (
        <div key={label} className="min-w-0">
          <dt className="text-xs leading-5 text-ink-muted">{label}</dt>
          <dd><DateValue value={value} /></dd>
        </div>
      ))}
    </dl>
  );
}

function Enrollment({ c }: { c: CourseRow }) {
  return (
    <span className="whitespace-nowrap text-sm font-bold tabular-nums text-navy">
      {c.enrolled}
      {c.capacity ? <> <span className="font-medium text-ink-muted">من</span> {c.capacity}</> : null}
    </span>
  );
}

function Outcome({ c, label = true }: { c: CourseRow; label?: boolean }) {
  const finished = c.state === 'finished';
  return (
    <div className="min-w-0">
      {label ? <div className="mb-1 text-sm font-bold text-gold-700">{finished ? 'الخريجون' : 'ما بقي لإنهائها'}</div> : null}
      {finished ? (
        <span className="inline-flex items-center gap-2 whitespace-nowrap text-navy">
          <span className="text-gold-700">{Icon.star('h-5 w-5')}</span>
          <strong className={`${label ? 'text-4xl' : 'text-2xl'} font-extrabold leading-none tabular-nums`}>{c.graduates}</strong>
          <span className="text-sm font-bold">{graduatesWord(c.graduates)}</span>
        </span>
      ) : (
        <span className={`inline-flex max-w-full items-start gap-2 rounded-lg px-2.5 py-1.5 text-sm font-bold leading-5 ${STAGE_TONE[c.stage ?? 'none']}`}>
          <span aria-hidden="true" className="mt-[7px] h-1.5 w-1.5 shrink-0 rounded-full bg-current" />
          <span>{courseRemaining(c).replace(/\(.*\)/, (m) => m.replace(/ /g, '\u00a0'))}</span>
        </span>
      )}
    </div>
  );
}

function StudentsLine({ c }: { c: CourseRow }) {
  return c.state === 'finished' ? null : <div className="flex flex-wrap items-center gap-x-2 text-sm text-ink-muted"><span>الطلاب</span><Enrollment c={c} /></div>;
}

type RowsProps = { rows: CourseRow[]; view: CourseView; centerOf: (c: CourseRow) => ReactNode; withCenter: boolean };

function Ledger({ rows, view, centerOf, withCenter }: RowsProps) {
  const finished = view === 'finished';
  const cols = ['minmax(200px,1.65fr)', ...(withCenter ? ['minmax(95px,.7fr)'] : []), 'minmax(95px,.7fr)', 'minmax(90px,.65fr)', 'minmax(95px,.7fr)', finished ? 'minmax(90px,.65fr)' : 'minmax(64px,.48fr)', finished ? 'minmax(120px,.9fr)' : 'minmax(170px,1.26fr)'].join(' ');
  const heads = ['الدورة', ...(withCenter ? ['المركز'] : []), 'المدرب', 'تاريخ البداية', finished ? 'تاريخ النهاية' : 'النهاية المتوقعة', ...(finished ? ['تاريخ الاختبار', 'الخريجون'] : ['الطلاب', 'ما بقي لإنهائها'])];
  const grid = '[@container(min-width:940px)]:grid-cols-[var(--cols)] [@container(min-width:940px)]:gap-3 [@container(min-width:940px)]:px-5';
  const wide = 'hidden min-w-0 text-sm [@container(min-width:940px)]:block';
  return (
    <div role="table" aria-label={STATE_LABEL[view]} className="overflow-hidden rounded-xl border border-line bg-white" style={{ '--cols': cols } as CSSProperties}>
      <div role="row" className={`hidden border-b border-line bg-navy-50/60 py-3.5 text-sm font-bold text-navy [@container(min-width:940px)]:grid ${grid}`}>
        {heads.map((h, i) => <div role="columnheader" key={h} className={i === heads.length - 1 ? 'text-gold-700' : ''}>{h}</div>)}
      </div>
      {rows.map((c) => (
        <div role="row" key={c.circle_id} className={`grid grid-cols-1 items-center gap-y-3 border-b border-line px-4 py-4 last:border-0 [@container(min-width:940px)]:py-3.5 ${grid}`}>
          <div role="cell"><Identity c={c} /></div>
          {withCenter ? <div role="cell" className={`${wide} font-bold`}>{centerOf(c)}</div> : null}
          <div role="cell" className={wide}><Teacher c={c} /></div>
          <div role="cell" className={wide}><DateValue value={c.start_date} /></div>
          <div role="cell" className={wide}><DateValue value={c.end_date} /></div>
          <div role="cell" className={wide}>{finished ? <DateValue value={c.exam_date} /> : <Enrollment c={c} />}</div>
          <div role="cell" className={wide}><Outcome c={c} label={false} /></div>
          <div role="cell" className="grid gap-3 [@container(min-width:940px)]:hidden">
            <Metadata c={c} center={centerOf(c)} />
            <div className="rounded-lg bg-navy-50/60 p-2.5"><Dates c={c} /></div>
            <StudentsLine c={c} />
            <Outcome c={c} />
          </div>
        </div>
      ))}
    </div>
  );
}

function Timeline({ rows, view, centerOf }: RowsProps) {
  return (
    <ol className="ms-2 grid gap-4 border-s border-gold/60 ps-5 sm:ms-3 sm:ps-8">
      {sortByEnd(rows, view).map((c) => (
        <li key={c.circle_id} className="relative grid gap-4 rounded-xl border border-line bg-white p-4 [@container(min-width:860px)]:grid-cols-[1fr_1.12fr_.85fr] [@container(min-width:860px)]:items-center [@container(min-width:860px)]:gap-6 [@container(min-width:860px)]:p-5">
          <span aria-hidden="true" className="absolute -start-[26px] top-7 h-2.5 w-2.5 rounded-full bg-gold ring-4 ring-paper sm:-start-[38px]" />
          <div className="grid gap-2"><Identity c={c} /><Metadata c={c} center={centerOf(c)} /></div>
          <Dates c={c} track />
          <div className="grid gap-2 border-t border-line pt-3 [@container(min-width:860px)]:border-s [@container(min-width:860px)]:border-t-0 [@container(min-width:860px)]:ps-5 [@container(min-width:860px)]:pt-0">
            <StudentsLine c={c} />
            <Outcome c={c} />
          </div>
        </li>
      ))}
    </ol>
  );
}

function Cards({ rows, centerOf }: RowsProps) {
  return (
    <div className="grid gap-4 [@container(min-width:640px)]:grid-cols-2 [@container(min-width:960px)]:grid-cols-3">
      {rows.map((c) => (
        <article key={c.circle_id} className="flex min-w-0 flex-col overflow-hidden rounded-xl border border-line bg-white">
          <div className="flex flex-1 flex-col gap-3 p-4">
            <Identity c={c} />
            <Metadata c={c} center={centerOf(c)} />
            <div className="mt-auto border-t border-line pt-3"><Dates c={c} /></div>
          </div>
          <div className="grid gap-2 border-t border-line bg-navy-50/60 px-4 py-3">
            <Outcome c={c} />
            <StudentsLine c={c} />
          </div>
        </article>
      ))}
    </div>
  );
}

const VIEWS = { ledger: Ledger, timeline: Timeline, cards: Cards };

export interface CoursesViewProps {
  /** كل دورات النطاق بحالاتها */
  courses: CourseRow[];
  view: CourseView;
  hrefs: Record<CourseView, string>;
  /** المراكز لعمود المركز وتصفيته؛ بلا قيمة داخل صفحة المركز */
  centers?: { id: string; name: string }[];
  /** الشكل الأول قبل قراءة اختيار المستخدم المحفوظ */
  initialLayout?: Layout;
}

export function CoursesView({ courses, view, hrefs, centers, initialLayout = 'ledger' }: CoursesViewProps) {
  const [layout, setLayout] = useState<Layout>(initialLayout);
  const [center, setCenter] = useState('');
  const [q, setQ] = useState('');
  // اختيار الشكل يبقى في متصفح المستخدم؛ والتخزين قد يكون ممنوعاً في المتصفح
  useEffect(() => {
    try {
      const saved = LAYOUTS.find(([k]) => k === localStorage.getItem(LAYOUT_KEY));
      if (saved) setLayout(saved[0]);
    } catch { /* يبقى الافتراضي */ }
  }, []);
  const choose = (l: Layout) => {
    setLayout(l);
    try { localStorage.setItem(LAYOUT_KEY, l); } catch { /* الاختيار لهذه الزيارة فقط */ }
  };

  const names = new Map((centers ?? []).map((c) => [c.id, c.name]));
  const centerName = (id: string) => names.get(id) ?? '—';
  const centerOf = (c: CourseRow) => (!centers ? null : names.has(c.center_id) ? <Link href={`/centers/${c.center_id}`} className="hover:underline">{centerName(c.center_id)}</Link> : '—');
  const used = (centers ?? []).filter((c) => courses.some((x) => x.center_id === c.id));
  const scoped = filterCourses(courses, center, q, centerName);
  const rows = sortCourses(scoped.filter((c) => c.state === view), view, centerName);
  const states = (['running', 'finished', 'stopped'] as const).filter((v) => v !== 'stopped' || v === view || courses.some((c) => c.state === v));
  const View = VIEWS[layout];
  const field = 'h-11 rounded-lg border border-line bg-white text-sm text-ink focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20';

  return (
    <div className="space-y-4 [container-type:inline-size]">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <nav aria-label="حالة الدورات" className="flex w-full flex-wrap gap-1 rounded-xl border border-line bg-white p-1 sm:w-auto">
          {states.map((v) => (
            <Link key={v} href={hrefs[v]} scroll={false} aria-current={v === view ? 'page' : undefined} className={`flex min-h-11 flex-1 items-center justify-center gap-2 whitespace-nowrap rounded-lg border px-2 text-sm font-extrabold sm:px-4 ${v === view ? 'border-gold/50 bg-gold-soft text-navy' : 'border-transparent text-ink-muted hover:bg-navy-50'}`}>
              {STATE_LABEL[v]}
              <bdi className={`min-w-6 rounded-md px-1.5 text-center text-xs leading-6 tabular-nums ${v === view ? 'bg-navy text-white' : 'bg-navy-50 text-navy'}`}>{scoped.filter((c) => c.state === v).length}</bdi>
            </Link>
          ))}
        </nav>
        <div role="group" aria-label="شكل العرض" className="flex w-full gap-1 rounded-xl border border-line bg-white p-1 sm:w-auto">
          {LAYOUTS.map(([k, label, path]) => (
            <button key={k} type="button" aria-pressed={k === layout} onClick={() => choose(k)} className={`flex min-h-11 flex-1 items-center justify-center gap-1.5 rounded-lg px-2 text-xs font-bold sm:flex-none sm:whitespace-nowrap sm:px-3 sm:text-sm ${k === layout ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}>
              <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.65" strokeLinecap="round" strokeLinejoin="round" className="h-[17px] w-[17px] shrink-0"><path d={path} /></svg>
              {label}
            </button>
          ))}
        </div>
      </div>
      <div className="flex flex-wrap gap-2">
        <input type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث باسم الدورة أو المدرب" aria-label="ابحث باسم الدورة أو المدرب" className={`${field} min-w-0 flex-[1_1_14rem] px-3.5 placeholder:text-ink-muted`} />
        {used.length > 1 ? (
          <select value={center} onChange={(e) => setCenter(e.target.value)} aria-label="تصفية بالمركز" className={`${field} min-w-0 flex-[1_1_10rem] px-3 font-bold sm:max-w-64`}>
            <option value="">كل المراكز</option>
            {used.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        ) : null}
      </div>
      {rows.length ? <View rows={rows} view={view} centerOf={centerOf} withCenter={!!centers} /> : (
        <p className="rounded-xl border border-line bg-white p-8 text-center text-sm text-ink-muted">{courses.some((c) => c.state === view) ? 'لا دورات تطابق البحث والتصفية.' : EMPTY[view]}</p>
      )}
    </div>
  );
}
