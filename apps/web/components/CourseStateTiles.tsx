import Link from 'next/link';
import { Icon } from '@/components/icons';
import { COURSE_VIEW_TITLE, type CourseView } from '@/lib/course-states';

/** عددا الدورات القائمة والمنتهية بارزين، وكل بطاقة تفتح قائمتها (spec/116) */
export function CourseStateTiles({ counts, hrefOf, current }: { counts: Record<CourseView, number>; hrefOf: (v: CourseView) => string; current?: CourseView }) {
  const tile = (v: 'running' | 'finished') => {
    const on = current === v;
    const run = v === 'running';
    return (
      <Link
        href={hrefOf(v)}
        aria-current={on ? 'page' : undefined}
        className={`flex items-center justify-between gap-3 rounded-2xl border-2 p-5 shadow-card transition hover:border-gold hover:shadow-hover ${run ? 'bg-navy-50' : 'bg-gold-soft'} ${on ? 'border-gold' : 'border-line'}`}
      >
        <span className="min-w-0">
          <span className="block text-base font-extrabold text-navy">{COURSE_VIEW_TITLE[v]}</span>
          <strong className="mt-1 block text-5xl font-extrabold leading-none tabular-nums text-navy">{counts[v]}</strong>
          <span className="mt-2 block text-xs font-bold text-gold-700">{on ? 'معروضة أدناه' : 'عرض القائمة'}</span>
        </span>
        <span className={`hidden h-14 w-14 shrink-0 items-center justify-center rounded-2xl sm:flex ${run ? 'bg-navy text-gold-300' : 'bg-gold-gradient text-navy'}`}>{Icon[run ? 'clipboard' : 'check']('h-7 w-7')}</span>
      </Link>
    );
  };
  return (
    <section aria-label="الدورات القائمة والمنتهية">
      <div className="grid grid-cols-2 gap-4">
        {tile('running')}
        {tile('finished')}
      </div>
      {counts.stopped ? (
        <Link href={hrefOf('stopped')} className="mt-2 inline-block text-xs font-bold text-ink-muted hover:underline">
          الموقوفة (خارج العددين): {counts.stopped}
        </Link>
      ) : null}
    </section>
  );
}

/** العددان نفساهما في بطاقة واحدة بحجم مؤشرات الرئيسية (رئيسية الإدارة) */
export function CourseStateCard({ counts, hrefOf }: { counts: Record<CourseView, number>; hrefOf: (v: CourseView) => string }) {
  const half = (v: 'running' | 'finished', label: string) => (
    <Link href={hrefOf(v)} aria-label={`${COURSE_VIEW_TITLE[v]}: ${counts[v]}`} className="min-w-0 flex-1 rounded-lg px-1.5 transition hover:bg-gold-soft">
      <strong className="block text-[1.65rem] font-extrabold leading-tight tabular-nums text-navy">{counts[v]}</strong>
      <small className="block text-[11px] font-bold text-gold-700">{label}</small>
    </Link>
  );
  return (
    <section aria-label="الدورات القائمة والمنتهية" className="col-span-2 flex items-center gap-3.5 rounded-2xl border border-line bg-white p-4 shadow-card transition hover:border-gold xl:col-span-1">
      <span className="flex h-[46px] w-[46px] shrink-0 items-center justify-center rounded-[13px] bg-navy-50 text-navy">{Icon.clipboard('h-5 w-5')}</span>
      <div className="min-w-0 flex-1">
        <span className="block px-1.5 text-[11px] text-ink-muted">الدورات</span>
        <div className="flex divide-x divide-x-reverse divide-line">
          {half('running', 'قائمة')}
          {half('finished', 'منتهية')}
        </div>
      </div>
    </section>
  );
}
