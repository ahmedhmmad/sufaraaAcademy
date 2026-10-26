import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty, Notice, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { DayAdmin } from './DayAdmin';
import { MarkAllPresent } from './MarkAllPresent';
import { StudentWork, type DayStudent } from './StudentWork';

interface CircleDay {
  circle: { id: string; name: string; type: string; center_id: string };
  date: string;
  scheduled: boolean;
  cancelled: boolean;
  closed: boolean;
  students: DayStudent[];
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export default async function CircleDayPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ date?: string }>;
}) {
  const { id } = await params;
  const { date } = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data, error } = await supabase.rpc('list_circle_day', { p_circle: id, p_work_date: date && DATE_RE.test(date) ? date : null });
  if (error) {
    if (error.message === 'forbidden' || error.message === 'not_found') notFound();
    throw new Error(error.message);
  }
  const day = data as CircleDay;
  const centerId = day.circle.center_id;
  const canPast = can(me, 'work.record_past_day', centerId);
  const canClose = can(me, 'work.close_day', centerId);
  const canConfirmJuz = true; // الفرض الفعلي في RPC: الزر يظهر للجميع ويرفض الخادم غير المخوَّل برسالة واضحة

  const { data: closures } = canClose
    ? await supabase.from('day_closures').select('id, circle_id, reason').eq('center_id', centerId).eq('work_date', day.date).is('reopened_at', null).throwOnError()
    : { data: [] as { id: string; circle_id: string | null; reason: string }[] };

  // التسجيل متاح: الحلقة منعقدة مجدولة في اليوم. (إقرار حضور المعلم وإغلاق اليوم يفرضهما الخادم برسالة واضحة)
  const open = day.scheduled && !day.cancelled;

  return (
    <>
      <PageHeader
        title={`أعمال الطلاب: ${day.circle.name}`}
        subtitle={`يوم ${day.date}`}
        actions={
          <Link href={`/circles/${id}`} className="text-sm text-navy underline-offset-2 hover:underline">
            صفحة الحلقة
          </Link>
        }
      />
      <div className="space-y-5">
        <div className="flex flex-wrap items-center gap-2">
          {day.scheduled ? <Badge tone="green">مجدولة اليوم</Badge> : <Badge tone="gray">غير مجدولة في هذا اليوم</Badge>}
          {day.cancelled ? <Badge tone="gold">لم تنعقد</Badge> : null}
          {day.closed ? <Badge tone="gold">اليوم مغلق إدارياً</Badge> : null}
          {canPast ? (
            <form method="get" className="ms-auto flex items-center gap-2">
              <label className="text-sm text-slate-600" htmlFor="day-date">
                اليوم
              </label>
              <input id="day-date" name="date" type="date" defaultValue={day.date} className="rounded-lg border border-slate-300 px-2 py-1 text-sm" />
              <button type="submit" className="rounded-lg border border-slate-300 px-3 py-1 text-sm hover:bg-slate-50">
                عرض
              </button>
            </form>
          ) : null}
        </div>

        {!open ? <Notice>لا تُسجَّل أعمال: {day.cancelled ? 'الحلقة لم تنعقد في هذا اليوم.' : 'اليوم ليس من أيام انعقاد الحلقة.'}</Notice> : null}
        {day.closed ? <Notice>اليوم أُغلق إدارياً: التسجيل والتعديل فيه للإدارة فقط.</Notice> : null}

        {open && day.students.some((s) => !s.attendance) ? (
          <MarkAllPresent circleId={id} date={day.date} studentIds={day.students.filter((s) => !s.attendance).map((s) => s.student_id)} />
        ) : null}

        {day.students.length ? (
          day.students.map((s) => <StudentWork key={s.student_id} circleId={id} date={day.date} student={s} canConfirmJuz={canConfirmJuz} disabled={!open} />)
        ) : (
          <Card>
            <Empty>لا طلاب مسجَّلون في الحلقة في هذا اليوم.</Empty>
          </Card>
        )}

        {canClose ? <DayAdmin centerId={centerId} circleId={id} date={day.date} closures={closures ?? []} /> : null}
      </div>
    </>
  );
}
