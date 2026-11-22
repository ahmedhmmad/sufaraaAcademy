// الشاشة الرئيسية المختصرة للمعلم (D144، spec/57، وتصميم فيجما المعتمد 2026-11-21): ترويسة مضغوطة بالتاريخ والسلام واسم المعلم
// وزر إقرار الحضور والآية، ثم ست بطاقات متساوية على سطرين. «ابدأ يومي» بطاقة واحدة تُدخل المعلم إلى حلقته.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { circleHref } from '@/lib/circle-href';
import { formatQuarters } from '@/lib/quarters';
import { HeaderAttendance, WhatsAppSummary } from './TeacherHomeParts';

export interface TeacherHomeData {
  date: string;
  circles: { id: string; name: string; type: string; center: string | null; today: boolean }[];
  enrolled: number;
  active_today: number;
  new_quarters: number;
  review_quarters: number;
}

const cardCls = 'flex h-full min-h-[172px] flex-col justify-between rounded-[14px] border border-line bg-white p-4 shadow-card';

function Head({ title, icon, extra }: { title: string; icon: keyof typeof Icon; extra?: ReactNode }) {
  return (
    <div className="flex items-center justify-between">
      <div className="flex items-center gap-2">
        <h2 className="text-[18px] font-extrabold leading-6 text-gold-700">{title}</h2>
        {extra}
      </div>
      <span className="inline-flex h-7 w-7 items-center justify-center rounded-lg bg-navy-50 text-navy">{Icon[icon]('h-3.5 w-3.5')}</span>
    </div>
  );
}

function Line({ label, value }: { label: string; value: ReactNode }) {
  return (
    <div className="flex items-center justify-between">
      <dt className="text-ink-muted">{label}</dt>
      <dd className="font-bold tabular-nums text-ink">{value}</dd>
    </div>
  );
}

function Box({ label, value, soft = false }: { label: string; value: ReactNode; soft?: boolean }) {
  return (
    <div className={`flex items-center justify-between rounded-[10px] border px-3 py-2 ${soft ? 'border-navy/10 bg-navy-50/70' : 'border-line/80 bg-paper'}`}>
      <span className={`text-[12.5px] ${soft ? 'font-bold text-navy' : 'font-medium text-ink'}`}>{label}</span>
      <span className="text-[19px] font-extrabold leading-none tabular-nums text-navy">{value}</span>
    </div>
  );
}

const REPORTS: [string, string][] = [
  ['تقرير حضور الطلاب', '/student-attendance'],
  ['تقرير الحلقة الشهري', '/reports/monthly'],
  ['متابعة الخطة', '/reports/plan'],
  ['المقاييس والمقارنة', '/reports/metrics'],
];

export function TeacherHome({
  name,
  dateLine,
  data,
  attendance,
  pending,
  pendingCount,
  month,
}: {
  name: string;
  dateLine: string;
  data: TeacherHomeData;
  attendance: { recordedAt: string | null; excused: boolean; hasCircles: boolean };
  pending: { title: string; link: string }[];
  pendingCount: number;
  month: { present: number; absent: number; decided: number; label: string };
}) {
  const today = data.circles.filter((c) => c.today);
  // حلقة واحدة اليوم: الدخول إليها مباشرة؛ وأكثر من حلقة: «اليوم» وفيه اختيارها
  const entry = today.length === 1 ? circleHref(today[0]!, '/day') : '/today';
  const pct = month.decided ? Math.round((month.present / month.decided) * 100) : null;
  const summary = [
    `${(today.length ? today : data.circles).map((c) => c.name).join('، ')} — ${dateLine.split(' · ')[0]}`,
    `المسجَّلون: ${data.enrolled}`,
    `النشطون اليوم: ${data.active_today}`,
    `الحفظ: ${formatQuarters(data.new_quarters)}`,
    `المراجعة: ${formatQuarters(data.review_quarters)}`,
    `المعلم: ${name}`,
  ].join('\n');

  return (
    <div className="w-full space-y-4">
      <section aria-label="ترحيب المعلم وتسجيل الحضور" className="relative overflow-hidden rounded-[20px] border border-gold/25 bg-navy-gradient text-white shadow-card">
        <div className="px-4 py-3.5 sm:px-6 sm:py-4">
          <p className="text-[12px] font-medium leading-4 text-navy-50/75">{dateLine}</p>
          <div className="mt-1 flex items-end justify-between gap-3 sm:items-center sm:gap-6">
            <div className="min-w-0 flex-1">
              <p className="text-[13px] font-medium leading-[18px] text-navy-50/95">السلام عليكم ورحمة الله وبركاته</p>
              <h1 className="mt-0.5 text-[20px] font-extrabold leading-7 tracking-tight text-gold-300 sm:text-[22px]">{name}</h1>
              <p className="mt-0.5 text-[12.5px] leading-[18px] text-navy-50/80">نسأل الله لك يوماً مباركاً مع طلابك</p>
              <div className="mt-2.5">
                <HeaderAttendance {...attendance} />
              </div>
            </div>
            <div className="shrink-0 py-1 text-left sm:border-r sm:border-gold/20 sm:pr-6">
              <p className="text-[15px] font-bold leading-6 text-gold-soft sm:text-[20px] sm:leading-8">وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا</p>
              <p className="mt-0.5 text-[11.5px] font-medium leading-4 text-gold-300/85">سورة المزمل · 4</p>
            </div>
          </div>
        </div>
      </section>

      <div className="grid auto-rows-fr grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
        <Link
          href={entry}
          className="group relative flex h-full min-h-[172px] flex-col justify-between rounded-[14px] border border-line bg-gradient-to-bl from-white via-white to-gold-soft p-4 shadow-card transition hover:border-gold/70"
        >
          <span className="flex w-full items-center justify-between">
            <span className="inline-flex h-8 w-8 items-center justify-center rounded-[10px] border border-gold/25 bg-gold-soft text-gold-700">{Icon.book('h-4 w-4')}</span>
            <span aria-hidden="true" className="inline-flex h-7 w-7 items-center justify-center rounded-full bg-navy text-gold-soft transition group-hover:bg-gold group-hover:text-navy-900">
              {Icon.arrow('h-4 w-4')}
            </span>
          </span>
          <span className="mt-3 space-y-0.5">
            <span className="block text-[18px] font-extrabold leading-6 text-gold-700">ابدأ يومي</span>
            <span className="block text-[18px] font-extrabold leading-6 text-navy">الدخول للحلقة</span>
            <span className="block text-[12.5px] font-medium leading-5 text-ink-muted">سجل الحلقة</span>
          </span>
        </Link>

        <Link href="/students" className={`${cardCls} transition hover:border-gold/70`}>
          <Head title="طلابي" icon="students" />
          <span className="mt-2.5 flex flex-1 flex-col justify-between gap-2">
            <Box label="الطلاب المسجلون" value={data.enrolled} />
            <Box label="النشطون اليوم" value={data.active_today} soft />
          </span>
        </Link>

        <article className={cardCls}>
          <Head title="إنجاز اليوم" icon="chart" />
          <dl className="mt-2 space-y-1 text-[12px] leading-[18px]">
            <Line label="الطلاب المسجلون" value={data.enrolled} />
            <Line label="النشطون اليوم" value={data.active_today} />
            <Line label="صفحات الحفظ اليوم" value={formatQuarters(data.new_quarters)} />
            <Line label="صفحات المراجعة اليوم" value={formatQuarters(data.review_quarters)} />
          </dl>
          <WhatsAppSummary text={summary} />
        </article>

        <article className={cardCls}>
          <Head title="التقارير الشهرية" icon="clipboard" />
          <nav aria-label="التقارير الشهرية" className="mt-2 flex flex-1 flex-col justify-between">
            {REPORTS.map(([label, href]) => (
              <Link key={href} href={href} className="group -mx-2 flex items-center justify-between rounded-lg px-2 py-1 text-[12.5px] font-medium leading-5 text-ink transition hover:bg-navy-50 hover:text-navy">
                <span>{label}</span>
                <span className="text-ink-muted transition group-hover:text-navy">{Icon.arrow('h-3.5 w-3.5')}</span>
              </Link>
            ))}
          </nav>
        </article>

        <article className={cardCls}>
          <Head
            title="بانتظار إجرائي"
            icon="clock"
            extra={
              <span
                className={`inline-flex h-5 min-w-5 items-center justify-center rounded-full px-1.5 text-[11.5px] font-bold tabular-nums ${pendingCount ? 'border border-gold/35 bg-gold-soft text-gold-700' : 'bg-navy-50 text-ink-muted'}`}
              >
                {pendingCount}
              </span>
            }
          />
          {pending.length ? (
            <ul className="mt-2 flex flex-1 flex-col justify-center gap-2">
              {pending.slice(0, 2).map((i, n) => (
                <li key={`${i.link}-${n}`}>
                  <Link href={i.link} className="flex w-full items-center justify-between gap-2 rounded-[10px] border border-line bg-paper px-2.5 py-2 transition hover:border-gold/50 hover:bg-gold-soft/40">
                    <span className="truncate text-[12px] font-medium text-ink">{i.title}</span>
                  </Link>
                </li>
              ))}
              {pendingCount > 2 ? (
                <li>
                  <Link href="/pending" className="text-[11.5px] font-bold text-gold-700 hover:underline">
                    عرض الكل ({pendingCount})
                  </Link>
                </li>
              ) : null}
            </ul>
          ) : (
            <div className="mt-2 flex flex-1 flex-col items-center justify-center rounded-[10px] border border-dashed border-line bg-paper/70 px-3 py-3 text-center">
              <span className="text-gold-700">{Icon.check('h-4 w-4')}</span>
              <p className="mt-1 text-[12.5px] font-medium text-ink-muted">لا شيء ينتظرك الآن</p>
            </div>
          )}
        </article>

        <Link href="/attendance" className={`${cardCls} transition hover:border-gold/70`}>
          <Head title="حضوري هذا الشهر" icon="today" />
          <span className="mt-2.5 flex flex-1 flex-col justify-between gap-2">
            <Box label="نسبة الحضور" value={pct === null ? '—' : `${pct}%`} soft />
            <span className="grid grid-cols-2 gap-2">
              <span className="flex items-center justify-between rounded-[10px] border border-line/90 bg-paper px-2.5 py-2">
                <span className="inline-flex items-center gap-1.5 text-[11.5px] font-medium text-ink">
                  <span aria-hidden="true" className="h-2 w-2 rounded-full bg-ok-fg" />
                  أيام الحضور
                </span>
                <span className="text-[15px] font-extrabold leading-none tabular-nums text-ok-fg">{month.present}</span>
              </span>
              <span className="flex items-center justify-between rounded-[10px] border border-line/90 bg-paper px-2.5 py-2">
                <span className="inline-flex items-center gap-1.5 text-[11.5px] font-medium text-ink">
                  <span aria-hidden="true" className="h-2 w-2 rounded-full bg-bad-fg" />
                  أيام الغياب
                </span>
                <span className="text-[15px] font-extrabold leading-none tabular-nums text-bad-fg">{month.absent}</span>
              </span>
            </span>
          </span>
        </Link>
      </div>
    </div>
  );
}
