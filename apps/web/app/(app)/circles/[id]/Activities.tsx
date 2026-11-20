// تبويب «الأنشطة والفعاليات» في صفحة الحلقة (D141): قائمة فعالياتها بحالاتها، وإعداد فعالية جديدة لمن يحق له.
import Link from 'next/link';
import { Badge, Empty } from '@/components/ui';
import { Section } from '@/components/PageKit';
import { ACTIVITY_STATUS, slashDay, type ActivityListItem } from '@/lib/activities';
import { ActivityForm } from '../../activities/ActivityForm';

export function CircleActivities({ circleId, items, canPropose, today }: { circleId: string; items: ActivityListItem[]; canPropose: boolean; today: string }) {
  return (
    <Section title="الأنشطة والفعاليات" subtitle="يُعِدّها المعلم ويعتمدها مشرف المركز، وبعد تنفيذها يقرّ بها الاثنان فتظهر في تقرير الحلقة الشهري">
      {canPropose ? (
        <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
          <summary className="cursor-pointer font-bold text-navy">+ فعالية جديدة</summary>
          <div className="mt-4">
            <ActivityForm circleId={circleId} today={today} />
          </div>
        </details>
      ) : null}
      {items.length ? (
        <ul className="divide-y divide-line rounded-2xl border border-line bg-white shadow-card">
          {items.map((a) => (
            <li key={a.id} className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
              <div className="min-w-0">
                <Link href={`/activities/${a.id}`} className="font-bold text-navy hover:underline">
                  {a.title}
                </Link>
                <p className="text-sm text-ink-muted">
                  {a.kind_ar} · {slashDay(a.date)}
                  {a.honorees ? ` · ${a.honorees} مكرَّم` : ''}
                </p>
              </div>
              <Badge tone={ACTIVITY_STATUS[a.status]?.tone ?? 'gray'}>{ACTIVITY_STATUS[a.status]?.label ?? a.status}</Badge>
            </li>
          ))}
        </ul>
      ) : (
        <Empty>لا فعاليات لهذه الحلقة بعد.</Empty>
      )}
    </Section>
  );
}
