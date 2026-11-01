import Link from 'next/link';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { EXAM_KIND_AR, EXAM_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { checkedAll } from '@/lib/server/query';
import { ExamCreateForm } from './ExamCreateForm';

interface ExamRow {
  id: string;
  title: string;
  kind: string;
  status: string;
  scheduled_at: string | null;
  circle_id: string | null;
  center_id: string;
}
interface ResultRow {
  exam_id: string;
  total: number;
  grade: string;
  passed: boolean;
  students: { profiles: { full_name: string } | null } | null;
}

const fmt = (iso: string | null) => (iso ? new Date(iso).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' }) : '—');

export default async function ExamsPage() {
  const { supabase, me } = await requireSession();
  const isStaff = me.global_roles.length > 0 || me.memberships.length > 0;
  const direct = can(me, 'exams.create');
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const canCreate = direct || isTeacher;

  const [{ data: exams }, { data: centers }, { data: circles }] = await checkedAll([
    supabase.from('exams').select('id, title, kind, status, scheduled_at, circle_id, center_id').order('created_at', { ascending: false }).limit(200),
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circles').select('id, name, type, center_id').eq('active', true).order('name'),
  ]);
  const rows = (exams ?? []) as ExamRow[];
  const centerName = new Map((centers ?? []).map((c) => [c.id, c.name]));
  const circleName = new Map((circles ?? []).map((c) => [c.id, c.name]));

  // طالب أو ولي أمر: نتائجهم المعتمدة فقط (RLS)
  let results: ResultRow[] = [];
  if (!isStaff) {
    const { data, error } = await supabase
      .from('exam_results')
      .select('exam_id, total, grade, passed, students(profiles!students_profile_id_fkey(full_name))')
      .order('created_at', { ascending: false });
    if (error) throw new Error(error.message);
    results = (data ?? []) as unknown as ResultRow[];
  }

  // خيارات نموذج الإنشاء (للمخوَّلين فقط)
  let templates: { id: string; name: string; kind: string; version: number }[] = [];
  let staff: { user_id: string; name: string; center_id: string }[] = [];
  let students: { id: string; name: string; center_id: string }[] = [];
  if (canCreate) {
    const [{ data: t }, { data: s }, { data: st }] = await checkedAll([
      supabase.from('evaluation_templates').select('id, name, kind, version').eq('active', true).order('name'),
      supabase.from('center_memberships').select('user_id, center_id, profiles(full_name)').eq('active', true).limit(1000),
      supabase.from('students').select('id, home_center_id, profiles!students_profile_id_fkey(full_name)').eq('status', 'active').order('created_at').limit(1000),
    ]);
    templates = (t ?? []) as typeof templates;
    staff = (s ?? []).map((m) => ({ user_id: m.user_id, center_id: m.center_id, name: (m.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
    students = (st ?? []).map((x) => ({ id: x.id, center_id: x.home_center_id, name: (x.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
  }

  // المعلم: حلقاته فقط، وهو المختبِر مبدئياً، ويعتمد المشرف الاختبار (D93)
  let formCircles = (circles ?? []) as { id: string; name: string; type: string; center_id: string }[];
  if (!direct && isTeacher) {
    const { data: mine } = await supabase.from('circle_teachers').select('circle_id').eq('user_id', me.profile.id).is('valid_to', null);
    const ids = new Set((mine ?? []).map((m) => m.circle_id));
    formCircles = formCircles.filter((c) => ids.has(c.id));
  }

  return (
    <>
      <PageHeader title="الاختبارات" subtitle={isStaff ? 'اختبارات مراكزك وحلقاتك. الحساب والاعتماد في الخادم' : 'نتائج اختباراتك المعتمدة'} />
      <div className="space-y-5">
        {canCreate ? (
          <ExamCreateForm
            templates={templates}
            circles={formCircles}
            teacherId={direct ? undefined : me.profile.id}
            centers={centers ?? []}
            staff={staff}
            students={students}
          />
        ) : null}

        {isStaff ? (
          <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
            {(
              [
                ['كل الاختبارات', rows.length, 'text-primary-container'],
                ['قيد الرصد', rows.filter((e) => e.status === 'scoring').length, 'text-warn-fg'],
                ['مرصودة بانتظار الاعتماد', rows.filter((e) => e.status === 'scored').length, 'text-info-fg'],
                ['معتمدة', rows.filter((e) => e.status === 'approved').length, 'text-ok-fg'],
              ] as const
            ).map(([label, n, cls]) => (
              <div key={label} className="rounded-2xl border border-line bg-white p-5 shadow-card">
                <div className="text-sm font-bold text-ink-muted">{label}</div>
                <div className={`mt-1 text-3xl font-extrabold tabular-nums ${cls}`}>{n}</div>
              </div>
            ))}
          </div>
        ) : null}

        {isStaff ? (
          <Card title="قائمة الاختبارات">
            {rows.length ? (
              <Table head={['الاختبار', 'النوع', 'الحلقة/المركز', 'الموعد', 'الحالة']}>
                {rows.map((e) => {
                  const st = EXAM_STATUS[e.status]!;
                  return (
                    <tr key={e.id}>
                      <td className={td}>
                        <Link href={`/exams/${e.id}`} className="font-medium text-navy underline-offset-2 hover:underline">
                          {e.title}
                        </Link>
                      </td>
                      <td className={td}>{EXAM_KIND_AR[e.kind] ?? e.kind}</td>
                      <td className={td}>{e.circle_id ? circleName.get(e.circle_id) ?? '—' : `كل المركز: ${centerName.get(e.center_id) ?? ''}`}</td>
                      <td className={`${td} tabular-nums`}>{fmt(e.scheduled_at)}</td>
                      <td className={td}>
                        <Badge tone={st.tone}>{st.label}</Badge>
                      </td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا اختبارات.</Empty>
            )}
          </Card>
        ) : (
          <Card title="النتائج المعتمدة">
            {results.length ? (
              <Table head={['الاختبار', 'الطالب', 'الدرجة', 'التقدير', 'النتيجة']}>
                {results.map((r, i) => {
                  const exam = rows.find((e) => e.id === r.exam_id);
                  return (
                    <tr key={`${r.exam_id}-${i}`}>
                      <td className={td}>{exam ? <Link href={`/exams/${exam.id}`} className="text-navy hover:underline">{exam.title}</Link> : '—'}</td>
                      <td className={td}>{r.students?.profiles?.full_name ?? '—'}</td>
                      <td className={`${td} tabular-nums`}>{r.total}</td>
                      <td className={td}>{r.grade}</td>
                      <td className={td}>
                        <Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>
                      </td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا نتائج معتمدة بعد.</Empty>
            )}
          </Card>
        )}
      </div>
    </>
  );
}
