// الشاشة الرئيسية المختصرة للمعلم (D144، spec/57): ترويسة بالتاريخ والسلام واسم المعلم وزر إقرار الحضور والآية،
// ثم ست بطاقات متساوية: ابدأ يومي، وطلابي، وإنجاز اليوم (مع إرسال الملخص إلى جروب المركز)، والتقارير الشهرية،
// وبانتظار إجرائي، وحضوري هذا الشهر. الأرقام لحلقات المعلم وحدها (teacher_home).
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { circleHref } from '@/lib/circle-href';
import { formatQuarters } from '@/lib/quarters';
import { CirclePick, HeaderAttendance, WhatsAppSummary } from './TeacherHomeParts';

export interface TeacherHomeData {
  date: string;
  circles: { id: string; name: string; type: string; center: string | null; today: boolean }[];
  enrolled: number;
  active_today: number;
  new_quarters: number;
  review_quarters: number;
}

function Tile({ title, icon, children, href }: { title: string; icon: keyof typeof Icon; children: ReactNode; href?: string }) {
  return (
    <section className="flex min-h-[200px] flex-col rounded-2xl border border-line bg-white p-5 shadow-card">
      <header className="mb-3 flex items-center justify-between gap-2">
        {href ? (
          <Link href={href} className="text-lg font-extrabold text-navy hover:underline">
            {title}
          </Link>
        ) : (
          <h2 className="text-lg font-extrabold text-navy">{title}</h2>
        )}
        <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-gold-100 text-gold-700">{Icon[icon]('h-5 w-5')}</span>
      </header>
      <div className="flex flex-1 flex-col gap-2 text-sm">{children}</div>
    </section>
  );
}

function Num({ label, value, tone = 'text-navy' }: { label: string; value: ReactNode; tone?: string }) {
  return (
    <p className="flex items-baseline justify-between gap-2 border-b border-line/60 pb-1.5 last:border-0">
      <span className="text-ink-muted">{label}</span>
      <b className={`text-xl tabular-nums ${tone}`}>{value}</b>
    </p>
  );
}

const linkCls = 'flex items-center justify-between rounded-xl border border-line px-3 py-2.5 font-bold text-navy hover:border-gold hover:bg-gold-soft';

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
  const pick = today.length ? today : data.circles;
  const pct = month.decided ? Math.round((month.present / month.decided) * 100) : null;
  const summary = [
    `${today.map((c) => c.name).join('، ') || data.circles.map((c) => c.name).join('، ')} — ${dateLine.split(' · ')[0]}`,
    `المسجَّلون: ${data.enrolled}`,
    `النشطون اليوم: ${data.active_today}`,
    `الحفظ: ${formatQuarters(data.new_quarters)}`,
    `المراجعة: ${formatQuarters(data.review_quarters)}`,
    `المعلم: ${name}`,
  ].join('\n');

  return (
    <div className="space-y-5">
      <section className="relative flex min-h-[220px] items-center justify-between gap-6 overflow-hidden rounded-[20px] bg-navy-gradient p-6 text-white shadow-lift sm:p-9">
        <div className="pointer-events-none absolute inset-0 opacity-[.065] [background-image:repeating-linear-gradient(135deg,transparent_0_32px,#fff_33px,transparent_34px_66px)]" aria-hidden="true" />
        <div className="relative space-y-1.5">
          <p className="text-xs text-white/80">{dateLine}</p>
          <p className="text-lg">السلام عليكم ورحمة الله وبركاته</p>
          <h1 className="text-3xl font-extrabold text-gold-300 sm:text-4xl">{name}</h1>
          <p className="text-sm text-white/80">نسأل الله لك يوماً مباركاً مع طلابك</p>
          <div className="pt-3">
            <HeaderAttendance {...attendance} />
          </div>
        </div>
        <div className="relative hidden min-w-[240px] text-center lg:block">
          <p className="text-[1.6rem] font-bold leading-relaxed text-gold-200">وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا</p>
          <small className="block text-[11px] text-white/60">سورة المزمل · 4</small>
        </div>
      </section>

      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
        <Tile title="ابدأ يومي" icon="today">
          <Link href="/today" className={linkCls}>
            ابدأ يومي {Icon.arrow('h-4 w-4')}
          </Link>
          {pick.length > 1 ? (
            <CirclePick circles={pick.map((c) => ({ id: c.id, name: c.name, day: circleHref(c, '/day'), sheet: `${circleHref(c)}?tab=sheet` }))} className={linkCls} />
          ) : pick[0] ? (
            <>
              <Link href={circleHref(pick[0], '/day')} className={linkCls}>
                الدخول للحلقة {Icon.arrow('h-4 w-4')}
              </Link>
              <Link href={`${circleHref(pick[0])}?tab=sheet`} className={linkCls}>
                سجل الحلقة {Icon.arrow('h-4 w-4')}
              </Link>
            </>
          ) : (
            <p className="text-ink-muted">لا حلقات مسندة إليك.</p>
          )}
        </Tile>

        <Tile title="طلابي" icon="students" href="/students">
          <Num label="المسجَّلون" value={data.enrolled} />
          <Num label="النشطون اليوم" value={data.active_today} tone="text-ok-fg" />
          <p className="mt-auto text-xs text-ink-muted">النشط: من سُجّل له اليوم حفظ أو مراجعة أو قراءة أو تثبيت</p>
        </Tile>

        <Tile title="إنجاز اليوم" icon="chart">
          <Num label="المسجَّلون" value={data.enrolled} />
          <Num label="النشطون اليوم" value={data.active_today} tone="text-ok-fg" />
          <Num label="صفحات الحفظ" value={formatQuarters(data.new_quarters)} tone="text-gold-700" />
          <Num label="صفحات المراجعة" value={formatQuarters(data.review_quarters)} />
          <div className="mt-auto pt-1">
            <WhatsAppSummary text={summary} />
          </div>
        </Tile>

        <Tile title="التقارير الشهرية" icon="clipboard">
          <Link href="/student-attendance" className={linkCls}>
            تقرير حضور الطلاب {Icon.arrow('h-4 w-4')}
          </Link>
          <Link href="/reports/monthly" className={linkCls}>
            تقرير الحلقة الشهري {Icon.arrow('h-4 w-4')}
          </Link>
          <Link href="/reports/plan" className={linkCls}>
            متابعة الخطة {Icon.arrow('h-4 w-4')}
          </Link>
          <Link href="/reports/metrics" className={linkCls}>
            المقاييس والمقارنة {Icon.arrow('h-4 w-4')}
          </Link>
        </Tile>

        <Tile title="بانتظار إجرائي" icon="alert" href="/pending">
          {pending.length ? (
            <ul className="space-y-1.5">
              {pending.slice(0, 4).map((i, n) => (
                <li key={`${i.link}-${n}`}>
                  <Link href={i.link} className="block truncate rounded-lg px-2 py-1.5 font-bold text-navy hover:bg-gold-soft">
                    {i.title}
                  </Link>
                </li>
              ))}
            </ul>
          ) : (
            <p className="rounded-xl bg-ok-bg px-3 py-3 text-ok-fg">لا شيء ينتظرك الآن.</p>
          )}
          {pendingCount > 4 ? (
            <Link href="/pending" className="mt-auto text-xs font-bold text-gold-700 hover:underline">
              عرض الكل ({pendingCount})
            </Link>
          ) : null}
        </Tile>

        <Tile title="حضوري هذا الشهر" icon="check" href="/attendance">
          <Num label="أيام الحضور" value={month.present} tone="text-ok-fg" />
          <Num label="أيام الغياب" value={month.absent} tone={month.absent ? 'text-bad-fg' : 'text-navy'} />
          <Num label="نسبة الحضور" value={pct === null ? '—' : `${pct}%`} />
          <p className="mt-auto text-xs text-ink-muted">{month.label}</p>
        </Tile>
      </div>
    </div>
  );
}
