// بطاقات صفحة «طلابي» للمعلم (D145، spec/58): بيانات الطلاب، والإحصائيات، والمقياس والمقارنة لطلاب حلقاته في الشهر.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { formatQuarters } from '@/lib/quarters';

interface Top {
  student_id: string;
  name: string;
  value: number;
}
export interface TeacherStudentsOverview {
  month: string;
  total: number;
  enrolled: number;
  present_today: number;
  stopped: number;
  active_month: number;
  top: { new: Top | null; tathbeet: Top | null; review: Top | null; attendance: Top | null };
}

function Tile({ title, icon, children, href }: { title: string; icon: keyof typeof Icon; children: ReactNode; href?: string }) {
  const head = (
    <header className="mb-3 flex items-center justify-between gap-2">
      <h2 className="text-lg font-extrabold text-navy">{title}</h2>
      <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-gold-100 text-gold-700">{Icon[icon]('h-5 w-5')}</span>
    </header>
  );
  return (
    <section className="flex min-h-[190px] flex-col rounded-2xl border border-line bg-white p-5 shadow-card">
      {href ? (
        <Link href={href} className="block hover:opacity-90">
          {head}
        </Link>
      ) : (
        head
      )}
      <div className="flex flex-1 flex-col gap-1.5 text-sm">{children}</div>
    </section>
  );
}

function Row({ label, value, tone = 'text-navy' }: { label: string; value: ReactNode; tone?: string }) {
  return (
    <p className="flex items-baseline justify-between gap-2 border-b border-line/60 pb-1.5 last:border-0">
      <span className="text-ink-muted">{label}</span>
      <b className={`tabular-nums ${tone}`}>{value}</b>
    </p>
  );
}

function TopRow({ label, t, unit }: { label: string; t: Top | null; unit: (v: number) => string }) {
  return (
    <p className="flex items-baseline justify-between gap-2 border-b border-line/60 pb-1.5 last:border-0">
      <span className="text-ink-muted">{label}</span>
      {t ? (
        <span className="min-w-0 truncate text-end">
          <Link href={`/students/${t.student_id}`} className="font-bold text-navy hover:underline">
            {t.name}
          </Link>
          <span className="ms-1 text-xs text-gold-700">({unit(t.value)})</span>
        </span>
      ) : (
        <span className="text-ink-muted">—</span>
      )}
    </p>
  );
}

export function TeacherStudentCards({ o }: { o: TeacherStudentsOverview }) {
  return (
    <div className="grid gap-4 md:grid-cols-3">
      <Tile title="بيانات الطلاب" icon="students" href="#students-table">
        <p className="mt-2 text-5xl font-extrabold tabular-nums text-navy">{o.total}</p>
        <p className="text-ink-muted">طالب في حلقاتك</p>
        <a href="#students-table" className="mt-auto text-xs font-bold text-gold-700 hover:underline">
          عرض الجدول ↓
        </a>
      </Tile>
      <Tile title="إحصائيات" icon="chart">
        <Row label="الطلاب المسجَّلون" value={o.enrolled} />
        <Row label="حضور اليوم" value={o.present_today} tone="text-ok-fg" />
        <Row label="موقوفون أو مغادرون" value={o.stopped} tone={o.stopped ? 'text-bad-fg' : 'text-navy'} />
        <Row label="النشطون هذا الشهر" value={o.active_month} />
        <p className="text-[11px] text-ink-muted">النشط: من سُجّل له حفظ هذا الشهر</p>
      </Tile>
      <Tile title="مقياس ومقارنة" icon="star" href="/reports/metrics">
        <TopRow label="الأكثر حفظاً" t={o.top.new} unit={(v) => formatQuarters(v)} />
        <TopRow label="الأكثر تثبيتاً" t={o.top.tathbeet} unit={(v) => formatQuarters(v)} />
        <TopRow label="الأكثر مراجعة" t={o.top.review} unit={(v) => formatQuarters(v)} />
        <TopRow label="الأكثر حضوراً" t={o.top.attendance} unit={(v) => `${v} يوم`} />
        <Link href="/reports/metrics" className="mt-auto text-xs font-bold text-gold-700 hover:underline">
          المقاييس والمقارنة
        </Link>
      </Tile>
    </div>
  );
}
