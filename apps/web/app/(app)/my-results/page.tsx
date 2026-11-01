import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { FeedbackForm } from './FeedbackForm';

interface Result {
  course_id: string;
  course: string;
  student: string;
  final_score: number;
  grade: string;
  passed: boolean;
  approved_at: string;
  feedback_given: boolean;
  is_self: boolean;
}

/** نتائج الدورات المعتمدة للطالب وولي الأمر (BR-3.4)، ورأي الطالب في الدورة (مرة واحدة) */
export default async function MyResultsPage() {
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('my_course_results');
  if (error) throw new Error(error.message);
  const list = (data ?? []) as Result[];
  return (
    <>
      <PageHeader title="نتائج الدورات" subtitle="النتائج المعتمدة فقط" />
      {list.length ? (
        <div className="grid gap-4 md:grid-cols-2">
          {list.map((r) => (
            <Card key={`${r.course_id}-${r.student}`} title={r.course} action={<Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>}>
              <dl className="grid grid-cols-2 gap-2 text-sm">
                <dt className="text-gold-700">الطالب</dt>
                <dd className="font-bold text-navy">{r.student}</dd>
                <dt className="text-gold-700">المجموع</dt>
                <dd className="font-bold tabular-nums text-navy">{r.final_score} من 100</dd>
                <dt className="text-gold-700">التقدير</dt>
                <dd className="font-bold text-navy">{r.grade}</dd>
                <dt className="text-gold-700">تاريخ الاعتماد</dt>
                <dd className="tabular-nums">{new Date(r.approved_at).toLocaleDateString('ar-EG')}</dd>
              </dl>
              {r.is_self ? (
                <div className="mt-4 border-t border-line pt-3">
                  {r.feedback_given ? <p className="text-sm text-ink-muted">شكراً، أرسلت رأيك في هذه الدورة.</p> : <FeedbackForm courseId={r.course_id} />}
                </div>
              ) : null}
            </Card>
          ))}
        </div>
      ) : (
        <Empty>لا نتائج معتمدة بعد.</Empty>
      )}
    </>
  );
}
