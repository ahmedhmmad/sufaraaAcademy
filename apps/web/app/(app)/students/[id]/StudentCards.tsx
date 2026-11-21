// صفحة الطالب للمعلم ببطاقات (D145، spec/58): أربع بطاقات تلخّص كل قسم، والضغط عليها يفتح القسم القائم نفسه تحتها.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';

export interface StudentCardsData {
  progress: { juz: number | string; total: string; month: string; att: string };
  info: { circle: string; center: string; guardian: string; login: string };
  exams: { count: number; last: string };
  attendance: { present: number; absent: number; excused: number };
}

function Card({ id, tab, title, icon, children }: { id: string; tab: string; title: string; icon: keyof typeof Icon; children: ReactNode }) {
  const on = tab === id;
  return (
    <Link
      href={`?tab=${id}`}
      scroll={false}
      aria-current={on ? 'page' : undefined}
      className={`flex min-h-[170px] flex-col rounded-2xl border bg-white p-5 shadow-card transition hover:border-gold hover:shadow-hover ${on ? 'border-gold ring-2 ring-gold/40' : 'border-line'}`}
    >
      <span className="mb-3 flex items-center justify-between gap-2">
        <span className="text-lg font-extrabold text-navy">{title}</span>
        <span className={`flex h-10 w-10 items-center justify-center rounded-xl ${on ? 'bg-gold-gradient text-navy-900' : 'bg-gold-100 text-gold-700'}`}>{Icon[icon]('h-5 w-5')}</span>
      </span>
      <span className="flex flex-1 flex-col gap-1.5 text-sm">{children}</span>
    </Link>
  );
}

function Row({ label, value, tone = 'text-navy' }: { label: string; value: ReactNode; tone?: string }) {
  return (
    <span className="flex items-baseline justify-between gap-2 border-b border-line/60 pb-1 last:border-0">
      <span className="text-ink-muted">{label}</span>
      <b className={`min-w-0 truncate text-end tabular-nums ${tone}`}>{value}</b>
    </span>
  );
}

export function StudentCards({ tab, d }: { tab: string; d: StudentCardsData }) {
  return (
    <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
      <Card id="progress" tab={tab} title="إنجاز الطالب" icon="book">
        <Row label="الجزء الحالي" value={d.progress.juz} />
        <Row label="الحفظ الكلي" value={d.progress.total} />
        <Row label="حفظ هذا الشهر" value={d.progress.month} tone="text-gold-700" />
        <Row label="الحضور (30 يوماً)" value={d.progress.att} />
      </Card>
      <Card id="info" tab={tab} title="البيانات والحساب" icon="user">
        <Row label="الحلقة" value={d.info.circle} />
        <Row label="المركز" value={d.info.center} />
        <Row label="ولي الأمر" value={d.info.guardian} />
        <Row label="اسم الدخول" value={<span dir="ltr">{d.info.login}</span>} />
      </Card>
      <Card id="exams" tab={tab} title="الاختبارات" icon="exams">
        <Row label="المعتمدة" value={d.exams.count} />
        <Row label="آخر نتيجة" value={d.exams.last} />
      </Card>
      <Card id="attendance" tab={tab} title="الحضور" icon="clock">
        <Row label="حاضر" value={d.attendance.present} tone="text-ok-fg" />
        <Row label="غائب" value={d.attendance.absent} tone={d.attendance.absent ? 'text-bad-fg' : 'text-navy'} />
        <Row label="معذور" value={d.attendance.excused} />
        <span className="mt-auto text-[11px] text-ink-muted">آخر 30 يوماً</span>
      </Card>
    </div>
  );
}
