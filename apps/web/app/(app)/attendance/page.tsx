import { notFound } from 'next/navigation';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { CorrectAttendance } from './CorrectAttendance';

interface DayRow {
  date: string;
  due: boolean;
  status: 'present' | 'absent' | 'excused' | 'not_due' | 'pending' | 'unrecorded';
  source: string | null;
  derived_absence: boolean;
}

const STATUS_AR: Record<DayRow['status'], { label: string; tone: 'green' | 'red' | 'gold' | 'gray' | 'navy' }> = {
  present: { label: 'حاضر', tone: 'green' },
  absent: { label: 'غائب', tone: 'red' },
  excused: { label: 'معذور (تصحيح إداري)', tone: 'gold' },
  not_due: { label: 'ليس يوم عمل', tone: 'gray' },
  pending: { label: 'لم يُسجَّل بعد', tone: 'navy' },
  unrecorded: { label: 'بلا تسجيل (لم يُحسم)', tone: 'gold' },
};

const iso = (d: Date) => d.toISOString().slice(0, 10);

export default async function AttendancePage({ searchParams }: { searchParams: Promise<{ center?: string; teacher?: string; days?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const readable = centersWith(me, 'teacher_attendance.read');
  if (readable !== 'all' && !readable.length) notFound();

  const { data: centers } = await supabase.from('centers').select('id, name').order('name').throwOnError();
  const visible = (centers ?? []).filter((c) => readable === 'all' || readable.includes(c.id));
  const centerId = sp.center && UUID_RE.test(sp.center) && visible.some((c) => c.id === sp.center) ? sp.center : visible[0]?.id;

  const { data: teachers } = centerId
    ? await supabase
        .from('center_memberships')
        .select('user_id, profiles(full_name)')
        .eq('center_id', centerId)
        .eq('role', 'teacher')
        .eq('active', true)
        .throwOnError()
    : { data: [] };
  const teacherId = sp.teacher && UUID_RE.test(sp.teacher) && (teachers ?? []).some((t) => t.user_id === sp.teacher) ? sp.teacher : undefined;
  const span = Math.min(Math.max(Number(sp.days) || 14, 1), 60);

  let rows: DayRow[] = [];
  if (teacherId) {
    const to = new Date();
    const from = new Date(Date.now() - (span - 1) * 86_400_000);
    const { data, error } = await supabase.rpc('list_teacher_attendance', { p_user: teacherId, p_from: iso(from), p_to: iso(to) });
    if (error) throw new Error(error.message);
    rows = (data as DayRow[]).slice().reverse();
  }
  const canCorrect = centerId ? can(me, 'teacher_attendance.correct', centerId) : false;

  return (
    <>
      <PageHeader title="حضور المعلمين" subtitle="إقرار المعلم هو السجل الرسمي. الغياب يُشتق من يوم مجدول بلا إقرار يعقبه إقرار في يوم لاحق" />
      <div className="space-y-5">
        <Card>
          <form method="get" className="flex flex-wrap items-end gap-2">
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">المركز</span>
              <select name="center" defaultValue={centerId} className={`${inputCls} min-w-44`}>
                {visible.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">المعلم</span>
              <select name="teacher" defaultValue={teacherId ?? ''} className={`${inputCls} min-w-44`}>
                <option value="">اختر معلماً</option>
                {(teachers ?? []).map((t) => (
                  <option key={t.user_id} value={t.user_id}>
                    {(t.profiles as unknown as { full_name: string } | null)?.full_name}
                  </option>
                ))}
              </select>
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">آخر (يوماً)</span>
              <input name="days" type="number" min={1} max={60} defaultValue={span} className={`${inputCls} w-24`} />
            </label>
            <button type="submit" className={btnGhost}>
              عرض
            </button>
          </form>
        </Card>

        {teacherId ? (
          <Card title="الأيام">
            {rows.length ? (
              <Table head={['التاريخ', 'الحالة', canCorrect ? 'تصحيح إداري' : '']}>
                {rows.map((r) => {
                  const st = STATUS_AR[r.status];
                  return (
                    <tr key={r.date}>
                      <td className={`${td} tabular-nums`}>{r.date}</td>
                      <td className={td}>
                        <Badge tone={st.tone}>{st.label}</Badge>
                        {r.derived_absence ? <span className="ms-2 text-xs text-slate-500">مشتق: يوم مجدول بلا إقرار</span> : null}
                      </td>
                      <td className={td}>{canCorrect && centerId && r.status !== 'not_due' ? <CorrectAttendance teacherId={teacherId} centerId={centerId} date={r.date} /> : null}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا أيام في الفترة.</Empty>
            )}
          </Card>
        ) : (
          <Empty>اختر معلماً لعرض أيامه.</Empty>
        )}
      </div>
    </>
  );
}
