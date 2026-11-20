import { PdfDownload } from '@/components/PdfDownload';
import { enforceCircleRoute } from '@/lib/server/circle-route';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ResultsImport, type ResultsImportJob } from '@/components/ResultsImport';
import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ApprovalPanel, AssessmentsEditor, BandsEditor, GradesGrid, ReopenButton, SubmitButton, type Evaluation } from './EvaluationForms';

interface Feedback { count: number; average: number | null; items: { rating: number; comment: string | null; student: string; at: string }[] | null }
interface Workflow { id: string; status: string; current_step: number; version: number; steps: { step_no: number; name: string }[]; my_mode: string | null; actions: { step_no: number; cycle: number; action: string; actor_name: string | null; actor_title: string | null; at: string }[]; cycle: number }

const STATUS: Record<string, { label: string; tone: 'gray' | 'gold' | 'green' }> = {
  open: { label: 'الرصد مفتوح', tone: 'gray' },
  in_review: { label: 'قيد الاعتماد', tone: 'gold' },
  approved: { label: 'معتمدة', tone: 'green' },
};

/** تقييم الدورة (4C، D90): المكوّنات والشرائح، وشبكة الرصد بالحساب من الخادم، والإرسال للاعتماد، والاعتماد عبر المحرك، ورأي الطلاب. */
export default async function CourseEvaluationPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data: course } = await supabase.from('courses').select('id').eq('circle_id', id).maybeSingle();
  if (!course) notFound();
  await enforceCircleRoute('course');
  const { data, error } = await supabase.rpc('get_course_evaluation', { p_course: course.id });
  if (error) {
    return (
      <>
        <PageHeader title="تقييم الدورة" />
        <Notice kind="error">لا تملك صلاحية الاطلاع على تقييم هذه الدورة.</Notice>
      </>
    );
  }
  const ev = data as Evaluation;
  const [{ data: wfData }, { data: fb }, { data: importJobs }] = await Promise.all([
    supabase.rpc('get_workflow', { p_entity_type: 'course_result', p_entity_id: course.id }),
    supabase.rpc('get_course_feedback', { p_course: course.id }),
    supabase.from('import_jobs').select('id, row_count, status, created_at').eq('target_id', course.id).order('created_at', { ascending: false }),
  ]);
  const wf = (wfData ?? null) as Workflow | null;
  const feedback = (fb ?? null) as Feedback | null;
  const st = STATUS[ev.course.results_status] ?? STATUS.open!;
  const totalWeight = ev.assessments.reduce((n, a) => n + Number(a.weight), 0);
  const curStep = wf?.status === 'in_progress' ? wf.steps.find((s) => s.step_no === wf.current_step) : undefined;
  const approvedBy = (wf?.actions ?? []).filter((a) => a.cycle === wf?.cycle && a.action === 'approve').map((a) => `${a.actor_title ?? ''} (${a.actor_name ?? ''})`).join(' ثم ');

  return (
    <>
      <PageHeader
        title={`تقييم الدورة: ${ev.course.title}`}
        subtitle={`درجة النجاح ${ev.course.pass_mark}`}
        actions={
          <span className="flex items-center gap-4">
            <Badge tone={st.tone}>{st.label}</Badge>
            <a href={`/courses/${id}/evaluation/excel`} className="text-sm font-bold text-gold-700 hover:underline">
              Excel
            </a>
            <Link href={`/course-results-print/${id}?auto=1`} target="_blank" className="text-sm font-bold text-gold-700 hover:underline">
              PDF
            </Link>
            <PdfDownload path={`/course-results-print/${id}`} className="text-sm font-bold text-navy hover:underline disabled:opacity-60" />
            <Link href={`/courses/${id}`} className="text-sm font-bold text-primary-container hover:underline">
              رجوع إلى الدورة
            </Link>
          </span>
        }
      />
      <div className="space-y-5">
        {ev.course.results_note ? <Notice kind="info"><b>ملاحظة المعتمِد:</b> {ev.course.results_note}</Notice> : null}
        {ev.course.results_status === 'approved' && approvedBy ? <Notice kind="success">معتمد من: {approvedBy}</Notice> : null}

        <Card title="مكوّنات التقييم" action={<Badge tone={totalWeight === 100 ? 'green' : 'gold'}>مجموع الأوزان {totalWeight}</Badge>}>
          <AssessmentsEditor courseId={ev.course.id} items={ev.assessments} editable={ev.can.manage} />
        </Card>

        <Card title="شرائح التقدير">
          <BandsEditor courseId={ev.course.id} bands={ev.course.grade_bands} editable={ev.can.manage} />
        </Card>

        <Card title="رصد الدرجات">
          {ev.assessments.length ? <GradesGrid ev={ev} /> : <p className="text-sm text-ink-muted">حدّد مكوّنات التقييم أولاً.</p>}
          {ev.can.grade ? (
            <div className="mt-4">
              <SubmitButton courseId={ev.course.id} ready={totalWeight === 100 && ev.students.length > 0 && ev.students.every((s) => s.final_score !== null)} />
            </div>
          ) : null}
        </Card>

        {ev.can.grade && ev.assessments.length ? (
          <Card title="استيراد الدرجات من Excel">
            <ResultsImport
              editable
              jobs={(importJobs ?? []) as ResultsImportJob[]}
              template={{
                kind: 'course_grades',
                targetId: ev.course.id,
                title: ev.course.title,
                columns: ev.assessments.map((a) => ({ key: a.id, label: a.title, max: Number(a.max_score) })),
                students: ev.students.map((s) => ({ id: s.id, name: s.name })),
              }}
            />
          </Card>
        ) : null}

        {wf && wf.status === 'in_progress' ? (
          <Card title={`الاعتماد: الخطوة ${wf.current_step} من ${wf.steps.length} (${curStep?.name ?? ''})`}>
            {wf.my_mode ? (
              <ApprovalPanel instance={wf.id} step={wf.current_step} version={wf.version} final={wf.current_step === wf.steps.length} hasPrev={wf.current_step > 1} />
            ) : (
              <p className="text-sm text-ink-muted">بانتظار اعتماد {curStep?.name}. لا يعتمد من رصد درجات الدورة.</p>
            )}
          </Card>
        ) : null}

        {ev.can.reopen ? (
          <Card title="إعادة فتح النتائج">
            <ReopenButton courseId={ev.course.id} />
          </Card>
        ) : null}

        {feedback ? (
          <Card title="رأي الطلاب في الدورة" action={<Badge tone="navy">{feedback.count ? `المتوسط ${feedback.average} من 5 · ${feedback.count} رأي` : 'لا آراء بعد'}</Badge>}>
            {feedback.items ? (
              feedback.items.length ? (
                <ul className="divide-y divide-line text-sm">
                  {feedback.items.map((f, i) => (
                    <li key={i} className="py-2">
                      <b className="text-navy">{'★'.repeat(f.rating)}</b> <span className="text-ink-muted">{f.student}</span>
                      {f.comment ? <p className="mt-1">{f.comment}</p> : null}
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="text-sm text-ink-muted">لا آراء بعد.</p>
              )
            ) : (
              <p className="text-sm text-ink-muted">يظهر للمعلم المتوسط والعدد فقط.</p>
            )}
          </Card>
        ) : null}

        {ev.reopen_log.length ? (
          <Card title="سجل إعادة الفتح">
            <ul className="space-y-1 text-sm">
              {ev.reopen_log.map((l, i) => (
                <li key={i}>
                  {new Date(l.at).toLocaleDateString('ar-EG')} · {l.actor}: {l.reason}
                </li>
              ))}
            </ul>
          </Card>
        ) : null}
      </div>
    </>
  );
}
