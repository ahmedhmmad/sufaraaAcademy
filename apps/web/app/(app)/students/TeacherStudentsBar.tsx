// «طلابي» للمعلم (D147، spec/60): مبدّل حلقاته، وشارة تنبيه الخطة في صف الطالب.
import Link from 'next/link';

export type PlanAlert = 'increase' | 'decrease';

export function PlanAlertBadge({ alert }: { alert: PlanAlert }) {
  return alert === 'increase' ? (
    <span className="ms-2 inline-flex items-center rounded-full border border-gold/40 bg-gold-soft px-2 py-0.5 text-[11px] font-bold text-gold-700">زيادة الخطة</span>
  ) : (
    <span className="ms-2 inline-flex items-center rounded-full border border-navy/15 bg-navy-50 px-2 py-0.5 text-[11px] font-bold text-navy">تخفيف الخطة</span>
  );
}

export function TeacherCircleBar({ circles, current, keep }: { circles: { id: string; name: string }[]; current: string | null; keep: Record<string, string> }) {
  const href = (circle: string | null) => `/students?${new URLSearchParams({ ...(circle ? { circle } : {}), ...keep }).toString()}`;
  const chip = (on: boolean) =>
    `inline-flex h-10 items-center rounded-xl border px-4 text-sm font-bold transition ${on ? 'border-navy bg-navy text-white' : 'border-line bg-white text-navy hover:border-gold/60'}`;
  return (
    <nav aria-label="حلقاتي" className="flex flex-wrap gap-2">
      <Link href={href(null)} aria-current={current ? undefined : 'page'} className={chip(!current)}>
        كل حلقاتي
      </Link>
      {circles.map((c) => (
        <Link key={c.id} href={href(c.id)} aria-current={current === c.id ? 'page' : undefined} className={chip(current === c.id)}>
          {c.name}
        </Link>
      ))}
    </nav>
  );
}
