// برامج الطالب (spec/46، D128): البرنامج = النوع والبرنامج الفرعي («تحفيظ - قراءة عربية»، «دورة - C04 …»)،
// وتقدّم كل برنامج (الكتاب وصفحاته، أو صفحات التثبيت)، وسجل تغيير البرنامج.
import { Badge, Meter } from '@/components/ui';
import { CancelScheduledProgram } from './StudentForms';

export interface ProgramsHistory {
  enrollments: {
    id: string; circle: string; type: 'hifz' | 'course'; status: string; start_date: string; end_date: string | null;
    program: string | null; program_name: string | null; course_code: string | null; course_name: string | null; today: string;
  }[];
  /** فترات البرنامج بتواريخها (spec/98)؛ المجدولة لم يحلّ تاريخها */
  periods: {
    enrollment_id: string; circle: string; type: 'hifz' | 'course'; program_name: string | null; course_code: string | null; course_name: string | null;
    from: string; to: string | null; scheduled: boolean; by: string | null;
  }[];
  changes: { circle: string; from: string | null; to: string | null; source: 'manual' | 'curriculum'; at: string; by: string | null }[];
  progress: { program: string; name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; pages_done: number; total_pages: number; percent: number; last_page: number | null; sessions: number; completed_at: string | null }[];
}

/** «تحفيظ - قراءة عربية» أو «دورة - C04 التلاوة والتجويد التأسيسية» */
export function programLabel(e: Pick<ProgramsHistory['enrollments'][number], 'type' | 'program_name' | 'course_code' | 'course_name'>): string {
  if (e.type === 'course') return `دورة - ${[e.course_code, e.course_name].filter(Boolean).join(' ') || 'دورة الحلقة'}`;
  return `تحفيظ - ${e.program_name ?? 'تحفيظ'}`;
}

export function StudentPrograms({ h, canCancel = false }: { h: ProgramsHistory; canCancel?: boolean }) {
  const current = h.enrollments.filter((e) => e.status === 'active');
  const scheduled = h.periods.filter((p) => p.scheduled);
  return (
    <div className="space-y-4">
      {current.length ? (
        <ul className="flex flex-wrap gap-2">
          {current.map((e) => (
            <li key={e.id} className="rounded-xl border border-gold/40 bg-gold-soft px-3 py-2 text-sm">
              <b className="text-navy">{programLabel(e)}</b> <span className="text-ink-muted">· {e.circle}</span>
            </li>
          ))}
        </ul>
      ) : null}

      {h.progress.length ? (
        <div className="grid gap-3 md:grid-cols-2">
          {h.progress.map((p) => (
            <div key={p.program} className={`rounded-xl border p-3 ${p.completed_at ? 'border-gold/50 bg-gold-50' : 'border-line bg-white'}`}>
              <div className="mb-1.5 flex flex-wrap items-center justify-between gap-2 text-sm">
                <b className="text-navy">تحفيظ - {p.name}{p.measure === 'book' && p.book_title ? ` · كتاب «${p.book_title}»` : ''}</b>
                {p.completed_at ? <Badge tone="gold">أتمّ {p.completed_at}</Badge> : null}
              </div>
              <Meter value={Number(p.percent)} max={100} label={`تقدّم ${p.name}`} />
              <p className="mt-1 text-xs text-ink-muted tabular-nums">
                {Math.round(Number(p.pages_done) * 100) / 100} من {Number(p.total_pages)} صفحة ({Number(p.percent)}%)
                {p.measure === 'book' && p.last_page ? ` · آخر صفحة ${p.last_page}` : ''} · {p.sessions} جلسة
              </p>
            </div>
          ))}
        </div>
      ) : null}

      {scheduled.length ? (
        <ul className="space-y-1 text-sm">
          {scheduled.map((p) => (
            <li key={`${p.enrollment_id}${p.from}`} className="rounded-xl border border-gold/40 bg-gold-soft px-3 py-2">
              <b className="text-navy">تغيير مجدول</b> · {p.circle}: يصبح «{programLabel(p)}» من <span className="tabular-nums">{p.from}</span>
              {canCancel ? <> · <CancelScheduledProgram enrollmentId={p.enrollment_id} from={p.from} /></> : null}
            </li>
          ))}
        </ul>
      ) : null}

      {h.periods.length ? (
        <details className="rounded-xl border border-line bg-white p-3 text-sm">
          <summary className="cursor-pointer font-bold text-navy">سجل البرامج ({h.periods.length})</summary>
          <ul className="mt-2 space-y-1">
            {h.periods.map((p) => (
              <li key={`${p.enrollment_id}${p.from}`} className="text-ink">
                <span className="tabular-nums text-ink-muted">من {p.from} إلى {p.to ?? 'الآن'}</span> · {p.circle}: {programLabel(p)}
                {p.scheduled ? <span className="text-gold-700"> (مجدول)</span> : null}
                {p.by ? <span className="text-ink-muted"> · {p.by}</span> : null}
              </li>
            ))}
          </ul>
        </details>
      ) : null}
    </div>
  );
}
