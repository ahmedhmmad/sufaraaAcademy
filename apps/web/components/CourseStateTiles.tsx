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
