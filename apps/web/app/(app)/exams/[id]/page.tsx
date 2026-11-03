import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ResultsImport, type ResultsImportJob } from '@/components/ResultsImport';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { EXAM_KIND_AR, EXAM_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { CandidatesEditor } from './CandidatesEditor';
import { ExamActions } from './ExamActions';
import { RequestExamCertificates } from './RequestExamCertificates';
import { ScoringSheet, type SheetRow, type Snapshot } from './ScoringSheet';

interface Exam {
  id: string;
  title: string;
  kind: string;
  status: string;
  version: number;
  scheduled_at: string | null;
  examiner_id: string;
  approved_at: string | null;
  center_id: string;
  template_snapshot: Snapshot & { name: string; version: number };
}

const fmt = (iso: string | null) => (iso ? new Date(iso).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' }) : '—');

export default async function ExamPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data: exam } = await supabase.from('exams').select('*').eq('id', id).maybeSingle().throwOnError();
  if (!exam) notFound();
  const e = exam as unknown as Exam;
  const st = EXAM_STATUS[e.status]!;

  // الطاقم: ورقة الرصد. وإلا (طالب/ولي أمر): نتائجه المعتمدة فقط
  const { data: sheet, error: sheetError } = await supabase.rpc('get_exam_scoring_sheet', { p_exam: id });
  if (sheetError && sheetError.message !== 'not_found') throw new Error(sheetError.message);

  if (!sheet) {
    const { data: mine, error } = await supabase
      .from('exam_results')
      .select('total, grade, passed, students(profiles!students_profile_id_fkey(full_name))')
      .eq('exam_id', id);
    if (error) throw new Error(error.message);
    return (
      <>
        <PageHeader title={e.title} subtitle={`${EXAM_KIND_AR[e.kind] ?? e.kind} · ${fmt(e.scheduled_at)}`} actions={<Link href="/exams" className="text-sm text-navy hover:underline">كل الاختبارات</Link>} />
        <Card title="النتيجة">
          {mine?.length ? (
            <Table head={['الطالب', 'الدرجة', 'التقدير', 'النتيجة']}>
              {mine.map((r, i) => (
                <tr key={i}>
                  <td className={td}>{(r.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? '—'}</td>
                  <td className={`${td} tabular-nums`}>{r.total}</td>
                  <td className={td}>{r.grade}</td>
                  <td className={td}>
                    <Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>
                  </td>
                </tr>
              ))}
            </Table>
          ) : (
            <Empty>لا نتيجة معتمدة.</Empty>
          )}
        </Card>
      </>
    );
  }

  const rows = (sheet as { rows: SheetRow[] }).rows;
  const { data: log } = await supabase.from('exam_reopen_log').select('id, reason, at').eq('exam_id', id).order('at', { ascending: false });
  const crit = e.template_snapshot.criteria;
  let examiners: { id: string; name: string }[] = [];
  if (e.status === 'pending_approval' && can(me, 'exams.create', e.center_id)) {
    const { data: m } = await supabase.from('center_memberships').select('user_id, profiles(full_name)').eq('center_id', e.center_id).eq('active', true);
    examiners = (m ?? []).map((x) => ({ id: x.user_id, name: (x.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
  }
  let centerStudents: { id: string; name: string }[] = [];
  if (['draft', 'scheduled'].includes(e.status) && can(me, 'exams.create', e.center_id)) {
    const { data: st } = await supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('home_center_id', e.center_id).eq('status', 'active');
    centerStudents = (st ?? [])
      .map((s) => ({ id: s.id as string, name: (s.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }))
      .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  }
  const { data: importJobs } = await supabase.from('import_jobs').select('id, row_count, status, created_at').eq('target_id', id).order('created_at', { ascending: false });
  const passed = rows.filter((r) => r.result?.passed).map((r) => ({ id: r.student_id, name: r.name }));
  const canRequest = e.status === 'approved' && ['juz_test', 'khatm', 'course_final'].includes(e.kind) && can(me, 'certificates.request', e.center_id) && passed.length > 0;

  return (
    <>
      <PageHeader
        title={e.title}
        subtitle={`${EXAM_KIND_AR[e.kind] ?? e.kind} · القالب: ${e.template_snapshot.name} (الإصدار ${e.template_snapshot.version}) · ${fmt(e.scheduled_at)}`}
        actions={<Link href="/exams" className="text-sm text-navy hover:underline">كل الاختبارات</Link>}
      />
      <div className="space-y-5">
        <Card>
          <div className="flex flex-wrap items-center justify-between gap-3">
            <span className="text-sm">
              <Badge tone={st.tone}>{st.label}</Badge>{' '}
              <span className="text-slate-600">
                {crit.items.map((i) => `${i.label} (${i.weight})`).join('، ')} · النجاح من {crit.pass_mark}
              </span>
            </span>
            <ExamActions examId={e.id} status={e.status} version={e.version} scheduledAt={e.scheduled_at} examiners={examiners} examinerId={e.examiner_id} />
          </div>
          {log?.length ? (
            <ul className="mt-3 space-y-1 border-t border-slate-100 pt-3 text-sm text-slate-600">
              {log.map((l) => (
                <li key={l.id}>
                  <Badge tone="red">إعادة فتح</Badge> {fmt(l.at)}: {l.reason}
                </li>
              ))}
            </ul>
          ) : null}
        </Card>

        {canRequest ? (
          <Card title="شهادات الناجحين">
            <RequestExamCertificates examId={e.id} students={passed} />
          </Card>
        ) : null}

        {centerStudents.length ? (
          <Card title="المختبَرون">
            <CandidatesEditor key={e.version} examId={e.id} version={e.version} students={centerStudents} selected={rows.map((r) => r.student_id)} />
          </Card>
        ) : null}

        <Card title={`الرصد (${rows.length} مختبَر)`}>
          <ScoringSheet key={`${e.status}:${rows.map((r) => r.result?.version ?? 0).join('-')}`} examId={e.id} status={e.status} snapshot={e.template_snapshot} rows={rows} />
        </Card>

        <Card title="استيراد النتائج من Excel">
          <ResultsImport
            editable={e.status === 'scoring'}
            jobs={(importJobs ?? []) as ResultsImportJob[]}
            template={{
              kind: 'exam_results',
              targetId: e.id,
              title: e.title,
              columns: crit.items.map((i) => ({ key: i.key, label: i.label, max: i.max })),
              students: rows.map((r) => ({ id: r.student_id, name: r.name })),
            }}
          />
        </Card>
      </div>
    </>
  );
}
