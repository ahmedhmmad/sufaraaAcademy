import Link from 'next/link';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { EXAM_KIND_AR, EXAM_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { checkedAll } from '@/lib/server/query';
import { ExamCreateForm } from './ExamCreateForm';
import { ProgramExamForm } from './ProgramExamForm';
import { Kpi, TabBar } from '@/components/PageKit';
import { cell, DataTable, ListHeader } from '@/components/ListKit';

interface ExamRow {
  id: string;
  title: string;
  kind: string;
  status: string;
  scheduled_at: string | null;
  exam_date: string | null;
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

export default async function ExamsPage({ searchParams }: { searchParams: Promise<{ view?: string }> }) {
  const { view: view0 } = await searchParams;
  const { supabase, me } = await requireSession();
  const isStaff = me.global_roles.length > 0 || me.memberships.length > 0;
  const direct = can(me, 'exams.create');
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const canCreate = direct || isTeacher;

  const [{ data: exams }, { data: centers }, { data: circles }] = await checkedAll([
    supabase.from('exams').select('id, title, kind, status, scheduled_at, exam_date, circle_id, center_id').order('created_at', { ascending: false }).limit(200),
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circles').select('id, name, type, center_id, programs, default_program').eq('active', true).order('name'),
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
  let staff: { user_id: string; name: string; center_id: string; role: string }[] = [];
  let students: { id: string; name: string; center_id: string }[] = [];
  if (canCreate) {
    const [{ data: t }, { data: s }, { data: st }] = await checkedAll([
      supabase.from('evaluation_templates').select('id, name, kind, version').eq('active', true).neq('kind', 'program_final').order('name'),
      supabase.from('center_memberships').select('user_id, center_id, role, profiles(full_name)').eq('active', true).limit(1000),
      supabase.from('students').select('id, home_center_id, profiles!students_profile_id_fkey(full_name)').eq('status', 'active').order('created_at').limit(5000),
    ]);
    templates = (t ?? []) as typeof templates;
    staff = (s ?? []).map((m) => ({ user_id: m.user_id, center_id: m.center_id, role: m.role as string, name: (m.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
    students = (st ?? []).map((x) => ({ id: x.id, center_id: x.home_center_id, name: (x.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
  }

  // المعلم: حلقاته فقط، وهو المختبِر مبدئياً، ويعتمد المشرف الاختبار (D93)
  let formCircles = (circles ?? []) as { id: string; name: string; type: string; center_id: string; programs: string[]; default_program: string | null }[];
  if (!direct && isTeacher) {
    const { data: mine } = await supabase.from('circle_teachers').select('circle_id').eq('user_id', me.profile.id).is('valid_to', null);
    const ids = new Set((mine ?? []).map((m) => m.circle_id));
    formCircles = formCircles.filter((c) => ids.has(c.id));
  }

  const hifzCircles = formCircles.filter((c) => c.type === 'hifz');

  if (!isStaff) {
    return (
      <>
        <PageHeader title="الاختبارات" subtitle="نتائج اختباراتك المعتمدة" />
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
      </>
    );
  }

  // الطاقم (إعادة هيكلة بطلب المالك، spec/32): مؤشرات تصفّي القائمة، وجدول بالخطوة التالية لكل اختبار
  const ids = rows.map((e) => e.id);
  // بلا قائمة معرّفات في الرابط (قد تبلغ 200 اختبار)؛ RLS تحصر النطاق
  const { data: res } = ids.length ? await supabase.from('exam_results').select('exam_id, passed').limit(20000) : { data: [] as { exam_id: string; passed: boolean }[] };
  const { data: cand } = ids.length ? await supabase.from('exam_candidates').select('exam_id').limit(20000) : { data: [] as { exam_id: string }[] };
  const scoredOf = new Map<string, { n: number; p: number }>();
  for (const r of res ?? []) {
    const x = scoredOf.get(r.exam_id) ?? { n: 0, p: 0 };
    x.n += 1;
    if (r.passed) x.p += 1;
    scoredOf.set(r.exam_id, x);
  }
  const candOf = new Map<string, number>();
  for (const c of cand ?? []) candOf.set(c.exam_id, (candOf.get(c.exam_id) ?? 0) + 1);

  const NEXT: Record<string, string> = {
    pending_approval: 'اعتماد إنشائه من المشرف',
    draft: 'تحديد المختبَرين والموعد',
    scheduled: 'بدء الرصد في موعده',
    scoring: 'إكمال رصد الدرجات',
    reopened: 'إكمال الرصد بعد إعادة الفتح',
    scored: 'اعتماد النتائج',
    approved: 'متابعة شهادات الناجحين إن وُجدت',
    cancelled: '—',
  };
  const by = (s: string[]) => rows.filter((e) => s.includes(e.status));
  const VIEWS: Record<string, string[]> = {
    active: ['pending_approval', 'draft', 'scheduled', 'scoring', 'reopened', 'scored', 'pending_department'],
    pending_approval: ['pending_approval'],
    scoring: ['scoring', 'reopened'],
    scored: ['scored', 'pending_department'],
    approved: ['approved'],
    all: Object.keys(EXAM_STATUS),
  };
  const view = view0 && VIEWS[view0] ? view0 : 'active';
  const list = by(VIEWS[view]!);
  const card = (v: string, label: string, hint: string, icon: 'alert' | 'exams' | 'check' | 'star', accent: 'gold' | 'navy' | 'green' | 'info') => (
    <Link href={`/exams?view=${v}`} className={`block h-full rounded-2xl ${view === v ? 'ring-2 ring-gold' : ''}`}>
      <Kpi label={label} value={by(VIEWS[v]!).length} hint={hint} icon={icon} accent={accent} />
    </Link>
  );

  return (
    <div className="space-y-6">
      <ListHeader title="الاختبارات" subtitle="اختبارات مراكزك وحلقاتك: أين وصل كل اختبار، وما خطوته التالية" />

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {card('pending_approval', 'بانتظار اعتماد الإنشاء', 'أنشأها معلمون وتنتظر المشرف', 'alert', 'gold')}
        {card('scoring', 'قيد الرصد', 'تُرصد درجاتها الآن', 'exams', 'navy')}
        {card('scored', 'بانتظار اعتماد النتائج', 'رُصدت وتنتظر الاعتماد', 'check', 'info')}
        {card('approved', 'معتمدة', 'نتائجها ظاهرة للطلاب وأوليائهم', 'star', 'green')}
      </div>

      {canCreate ? (
        <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
          <summary className="cursor-pointer text-sm font-bold text-navy">اختبار جديد</summary>
          <div className="mt-3">
            <ExamCreateForm templates={templates} circles={formCircles} teacherId={direct ? undefined : me.profile.id} centers={centers ?? []} staff={staff} students={students} />
          </div>
        </details>
      ) : null}

      {canCreate && hifzCircles.length ? (
        <ProgramExamForm
          circles={hifzCircles}
          teachers={staff.filter((s) => s.role === 'teacher')}
          myId={me.profile.id}
          today={new Date().toISOString().slice(0, 10)}
        />
      ) : null}

      <TabBar
        base="/exams"
        param="view"
        label="عرض الاختبارات"
        current={['active', 'approved', 'all'].includes(view) ? view : ''}
        tabs={[
          ['active', `الجارية (${by(VIEWS.active!).length})`],
          ['approved', `المعتمدة (${by(VIEWS.approved!).length})`],
          ['all', `الكل (${rows.length})`],
        ]}
      />

      {list.length ? (
        <DataTable head={['الاختبار', 'النوع', 'الحلقة أو المركز', 'الموعد', 'المرصودون', 'الحالة', 'الخطوة التالية']} minWidth="60rem">
          {list.map((e) => {
            const st = EXAM_STATUS[e.status]!;
            const s = scoredOf.get(e.id);
            const c = candOf.get(e.id) ?? 0;
            return (
              <tr key={e.id} className="hover:bg-paper">
                <td className={cell}>
                  <Link href={`/exams/${e.id}`} className="font-bold text-navy hover:underline">{e.title}</Link>
                </td>
                <td className={cell}>{EXAM_KIND_AR[e.kind] ?? e.kind}</td>
                <td className={cell}>{e.circle_id ? circleName.get(e.circle_id) ?? '—' : `كل المركز: ${centerName.get(e.center_id) ?? ''}`}</td>
                <td className={`${cell} tabular-nums`}>{e.kind === 'program_final' ? (e.exam_date ? new Date(e.exam_date).toLocaleDateString('ar-EG', { dateStyle: 'medium' }) : '—') : fmt(e.scheduled_at)}</td>
                <td className={`${cell} tabular-nums`}>
                  {s ? `${s.n} من ${c}` : c ? `0 من ${c}` : '—'}
                  {s && e.status === 'approved' ? <span className="ms-1 text-xs text-ok-fg">(ناجح {s.p})</span> : null}
                </td>
                <td className={cell}><Badge tone={st.tone}>{st.label}</Badge></td>
                <td className={`${cell} text-xs font-bold text-gold-700`}>{NEXT[e.status] ?? '—'}</td>
              </tr>
            );
          })}
        </DataTable>
      ) : (
        <Empty>لا اختبارات في هذا العرض.</Empty>
      )}
    </div>
  );
}
