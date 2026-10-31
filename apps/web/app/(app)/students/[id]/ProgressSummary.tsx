import { Badge } from '@/components/ui';
import { formatQuarters } from '@/lib/quarters';

export interface ProgressData {
  progress: {
    start_juz: number;
    /** D78: اتجاه الحفظ */
    direction: 'asc' | 'desc';
    juz_completed_count: number;
    /** D78: الأجزاء الثلاثون كلها مؤكَّدة */
    completed_quran: boolean;
    total_new_quarters: number;
    total_review_quarters: number;
    current_juz: number;
    quarters_in_current_juz: number;
    juz_limit_quarters: number;
    juz_completion_pending: boolean;
    last_work_date: string | null;
  } | null;
  completions: { juz: number; at_total_quarters: number; carry_quarters: number; confirmed_at: string; inconsistent: boolean }[];
  last_7_days: { new_quarters: number; review_quarters: number };
  last_review_date: string | null;
  open_assignments: { id: string; work_date: string; quarters: number; note: string | null }[];
}

export interface AttendanceSummary {
  days: number;
  present: number;
  late: number;
  absent: number;
  excused: number;
}

/** ملخص التقدم التراكمي (للقراءة): كله مشتق من السجلات غير الملغاة في الخادم. */
export function ProgressSummary({ data, attendance }: { data: ProgressData; attendance?: AttendanceSummary | null }) {
  const p = data.progress;
  const att = attendance && attendance.present + attendance.late + attendance.absent + attendance.excused > 0 ? attendance : null;
  if (!p) return <p className="text-sm text-slate-500">لا أعمال مسجَّلة بعد.</p>;
  return (
    <div className="space-y-4 text-sm">
      {att ? (
        <p>
          <span className="text-slate-500">الحضور آخر {att.days} يوماً: </span>
          <Badge tone="green">حاضر {att.present}</Badge> <Badge tone="gold">متأخر {att.late}</Badge> <Badge tone="red">غائب {att.absent}</Badge>{' '}
          <Badge tone="gray">معذور {att.excused}</Badge>
        </p>
      ) : null}
      <dl className="grid grid-cols-2 gap-x-4 gap-y-2 sm:grid-cols-4">
        <div>
          <dt className="text-slate-500">الجزء الحالي</dt>
          <dd className="font-medium">
            {p.current_juz} {p.juz_completion_pending ? <Badge tone="gold">بلغ الحد</Badge> : null}
          </dd>
        </div>
        <div>
          <dt className="text-slate-500">في الجزء الحالي</dt>
          <dd className="font-medium">
            {formatQuarters(p.quarters_in_current_juz)} من {formatQuarters(p.juz_limit_quarters)}
          </dd>
        </div>
        <div>
          <dt className="text-slate-500">إجمالي الحفظ الجديد</dt>
          <dd className="font-medium">{formatQuarters(p.total_new_quarters)}</dd>
        </div>
        <div>
          <dt className="text-slate-500">إجمالي المراجعة</dt>
          <dd className="font-medium">{formatQuarters(p.total_review_quarters)}</dd>
        </div>
        <div>
          <dt className="text-slate-500">آخر 7 أيام: حفظ</dt>
          <dd className="font-medium">{formatQuarters(data.last_7_days.new_quarters)}</dd>
        </div>
        <div>
          <dt className="text-slate-500">آخر 7 أيام: مراجعة</dt>
          <dd className="font-medium">{formatQuarters(data.last_7_days.review_quarters)}</dd>
        </div>
        <div>
          <dt className="text-slate-500">آخر مراجعة</dt>
          <dd className="font-medium tabular-nums">{data.last_review_date ?? '—'}</dd>
        </div>
        <div>
          <dt className="text-slate-500">واجبات مفتوحة</dt>
          <dd className="font-medium">{data.open_assignments.length}</dd>
        </div>
      </dl>
      {data.completions.length ? (
        <div>
          <h3 className="mb-1 font-medium text-slate-700">الأجزاء المؤكَّد إتمامها</h3>
          <ul className="flex flex-wrap gap-2">
            {data.completions.map((c) => (
              <li key={c.juz}>
                <Badge tone={c.inconsistent ? 'red' : 'green'}>
                  جزء {c.juz}
                  {c.inconsistent ? ' (يحتاج مراجعة بعد تصحيح السجلات)' : ''}
                </Badge>
              </li>
            ))}
          </ul>
        </div>
      ) : null}
    </div>
  );
}
