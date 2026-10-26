import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty, Notice, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { AttendanceButton } from './AttendanceButton';

interface TeacherDay {
  date: string;
  attendance: { status: string; entered_at: string } | null;
  work_enabled: boolean;
  circles: { id: string; name: string; type: string; closed: boolean }[];
  cancelled_circles: { id: string; name: string; reason: string }[];
}

export default async function TodayPage() {
  const { supabase, me } = await requireSession();
  if (!me.memberships.some((m) => m.role === 'teacher')) notFound();
  const { data, error } = await supabase.rpc('list_teacher_day');
  if (error) {
    if (error.message === 'forbidden') notFound();
    throw new Error(error.message);
  }
  const day = data as TeacherDay;

  return (
    <>
      <PageHeader title="يومي" subtitle={`يوم العمل ${day.date}`} />
      <div className="space-y-5">
        <Card title="حضوري">
          {day.attendance ? (
            <p className="text-sm">
              <Badge tone="green">{day.attendance.status === 'excused' ? 'معذور (صحّحته الإدارة)' : 'سُجّل حضورك'}</Badge>{' '}
              <span className="text-slate-500" dir="ltr">
                {new Date(day.attendance.entered_at).toLocaleTimeString('ar-EG', { hour: '2-digit', minute: '2-digit' })}
              </span>
            </p>
          ) : day.circles.length ? (
            <div className="space-y-3">
              <p className="text-sm text-slate-600">لا تُفتح أعمال الطلاب قبل إقرارك بالحضور. يُسجَّل مرة واحدة في اليوم مهما تعددت حلقاتك.</p>
              <AttendanceButton />
            </div>
          ) : (
            <Notice>ليس لك حلقة منعقدة مجدولة اليوم، فلا يلزم تسجيل حضور.</Notice>
          )}
        </Card>

        <Card title="حلقاتي اليوم">
          {day.circles.length ? (
            <ul className="divide-y divide-slate-100">
              {day.circles.map((c) => (
                <li key={c.id} className="flex flex-wrap items-center justify-between gap-2 py-3">
                  <span>
                    {c.name} <Badge tone="gray">{c.type === 'hifz' ? 'تحفيظ' : 'دورة'}</Badge> {c.closed ? <Badge tone="gold">اليوم مغلق إدارياً</Badge> : null}
                  </span>
                  {day.work_enabled ? (
                    <Link href={`/circles/${c.id}/day`} className="rounded-lg bg-navy px-3 py-1.5 text-sm text-white hover:bg-navy-700">
                      تسجيل أعمال الطلاب
                    </Link>
                  ) : (
                    <span className="text-sm text-slate-400">سجّل حضورك أولاً</span>
                  )}
                </li>
              ))}
            </ul>
          ) : (
            <Empty>لا حلقات منعقدة لك اليوم.</Empty>
          )}
          {day.cancelled_circles.length ? (
            <div className="mt-4 space-y-1 text-sm text-slate-600">
              {day.cancelled_circles.map((c) => (
                <p key={c.id}>
                  <Badge tone="gray">لم تنعقد</Badge> {c.name}: {c.reason}. هذا لا يُعدّ غياباً منك.
                </p>
              ))}
            </div>
          ) : null}
        </Card>
      </div>
    </>
  );
}
