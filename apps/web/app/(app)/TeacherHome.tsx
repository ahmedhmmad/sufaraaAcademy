// الشاشة الرئيسية للمعلم (D149 وD151 وD153، spec/62 و64): الترحيب بالتاريخين وإقرار الحضور والموعد والآية، ثم الخطوة التالية (بعد الإقرار)،
// ثم ثلاثة أرقام (ومنها نسبة إنجازه هذا الشهر)، ثم إنجازه هذا اليوم برسالة واتساب، وما ينتظره، ثم الإجراءات السريعة ومعها التقارير.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { LinkPending } from '@/components/LinkPending';
import { circleHref } from '@/lib/circle-href';
import { gregorianDayLine, hijriLine } from '@/lib/date-line';
import { shortName } from '@/lib/honorific';
import { HeaderAttendance, WhatsAppSummary } from './TeacherHomeParts';

export interface TeacherHomeData {
  date: string;
  circles: { id: string; name: string; type: string; center: string | null; today: boolean }[];
  enrolled: number;
  active_today: number;
  new_quarters: number;
  review_quarters: number;
}

type IconKey = keyof typeof Icon;

const REPORTS: [string, string][] = [
  ['تقرير حضور الطلاب', '/student-attendance'],
  ['تقرير الحلقة الشهري', '/reports/monthly'],
  ['متابعة الخطة', '/reports/plan'],
];

const panel = 'min-w-0 rounded-[17px] border border-line bg-white p-5 shadow-card sm:p-6';
const pages = (quarters: number) => String(Math.round((quarters / 4) * 100) / 100);

function IconBox({ icon }: { icon: IconKey }) {
  return <span className="grid h-11 w-11 shrink-0 place-items-center rounded-[11px] bg-navy-50 text-navy">{Icon[icon]('h-5 w-5')}</span>;
}

function Heading({ eyebrow, title, extra }: { eyebrow: string; title: string; extra?: ReactNode }) {
  return (
    <div className="flex items-center justify-between gap-3">
      <div>
        <span className="block text-xs font-bold text-gold-700">{eyebrow}</span>
        <h2 className="mt-0.5 text-[19px] font-extrabold text-navy">{title}</h2>
      </div>
      {extra}
    </div>
  );
}

function Stat({ href, icon, value, label, note, prefetch = false }: { href: string; icon: IconKey; value: ReactNode; label: string; note: string | null; prefetch?: boolean }) {
  return (
    <Link href={href} prefetch={prefetch} className="relative flex min-h-[112px] items-start gap-4 rounded-2xl border border-line bg-white p-5 shadow-card transition hover:border-gold/70 active:scale-[0.99]">
      <LinkPending />
      <IconBox icon={icon} />
      <span className="min-w-0">
        <span className="flex flex-wrap items-baseline gap-x-2 gap-y-1">
          <b className="text-[26px] font-extrabold leading-none tabular-nums text-navy">{value}</b>
          <span className="text-sm font-bold text-ink">{label}</span>
        </span>
        {note ? <span className="mt-2 block text-xs text-ink-muted">{note}</span> : null}
      </span>
    </Link>
  );
}

/** رقم في «إنجازي هذا اليوم» */
function Figure({ value, label }: { value: ReactNode; label: string }) {
  return (
    <div className="rounded-[13px] border border-line bg-paper px-3 py-3 text-center">
      <b className="block text-[24px] font-extrabold leading-tight tabular-nums text-navy">{value}</b>
      <span className="text-xs font-bold text-ink-muted">{label}</span>
    </div>
  );
}

/** زر واتساب لكل حلقة اليوم برسالة «الإنجاز اليومي» (D153) */
function DailyWhatsApp({ summaries }: { summaries: { circle: string; text: string }[] }) {
  if (!summaries.length) return null;
  return (
    <div className="flex flex-wrap gap-2">
      {summaries.map((s) => (
        <WhatsAppSummary key={s.circle} text={s.text} label={summaries.length > 1 ? `واتساب: ${s.circle}` : undefined} />
      ))}
    </div>
  );
}

export function TeacherHome({
  name,
  gender,
  today: workDate,
  resume = false,
  data,
  nextSession,
  activeMonth,
  plan,
  attendance,
  canStart,
  review,
  pending,
  summaries,
  openCircle = false,
  requestCourse = false,
}: {
  name: string;
  gender: string | null;
  /** يوم المركز YYYY-MM-DD */
  today: string;
  /** جلسة رصد عبرت منتصف الليل ولم تكتمل: today يومها */
  resume?: boolean;
  data: TeacherHomeData;
  nextSession: string | null;
  activeMonth: number;
  plan: { done: number; target: number };
  attendance: { recordedAt: string | null; timeZone: string; excused: boolean; hasCircles: boolean };
  /** من الخادم: أقرّ بحضوره وله حلقة منعقدة اليوم */
  canStart: boolean;
  review: { id: string; name: string }[];
  pending: { title: string; link: string }[];
  /** رسالة «الإنجاز اليومي» لكل حلقة اليوم */
  summaries: { circle: string; text: string }[];
  /** D186: له أن يفتتح حلقة تحفيظ (circles.teacher_open) */
  openCircle?: boolean;
  /** spec/125: معلم دورات يطلب دورة جديدة */
  requestCourse?: boolean;
}) {
  const today = data.circles.filter((c) => c.today);
  // حلقة واحدة اليوم: الدخول إليها مباشرة؛ وأكثر من حلقة: «يومي» وفيه اختيارها
  const entry = today.length === 1 && !resume ? circleHref(today[0]!, '/day') : '/today';
  const title = gender === 'f' ? 'أستاذة ' : gender === 'm' ? 'أستاذ ' : '';
  const planPct = plan.target > 0 ? Math.round((plan.done / plan.target) * 100) : null;
  const shownReview = review.slice(0, 3);
  const shownOther = pending.slice(0, 3 - shownReview.length);
  const waiting = review.length + pending.length;
  const actions: [string, IconKey, string][] = [
    ['تسجيل الحضور', 'check', entry],
    ['قائمة الطلاب', 'students', '/students'],
    // D165: البطاقة تفتح لوحة الأوائل أولاً (حلقة المعلم)، والمقاييس في تبويبات التقارير
    ['المقاييس والمقارنة', 'chart', '/reports/leaderboard'],
    // D277: بيانات المعلم وسيرته الذاتية
    ['بياناتي', 'user', '/my-profile'],
  ];

  return (
    <div className="mx-auto w-full max-w-[1440px] space-y-[18px]">
      <section aria-label="ترحيب المعلم وتسجيل الحضور" className="relative overflow-hidden rounded-[21px] bg-navy-gradient px-6 py-7 text-white shadow-card sm:px-10 sm:py-8">
        <div className="grid items-center gap-5 md:grid-cols-2 xl:grid-cols-[minmax(0,1.4fr)_auto_minmax(0,1fr)] xl:gap-6 2xl:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]">
          <div className="min-w-0 md:col-span-2 xl:col-span-1">
            <p className="mb-3 flex flex-wrap gap-x-1.5 text-[13px] font-bold tabular-nums sm:text-sm">
              <time dateTime={workDate}>{gregorianDayLine(workDate)}</time>
              <span>
                <span className="text-gold-300">الموافق</span> {hijriLine(workDate)}
              </span>
            </p>
            <p className="text-sm text-white/80">السلام عليكم ورحمة الله وبركاته</p>
            <h1 className="mt-1.5 text-[27px] font-extrabold leading-[1.35] text-gold-300 min-[1680px]:text-[34px]">
              أهلاً بك، {title}
              {shortName(name)}
            </h1>
            <p className="mt-1 text-sm text-white/85">نسأل الله لك يوماً مباركاً مع طلابك</p>
            <div className="mt-4">
              <HeaderAttendance {...attendance} />
            </div>
          </div>
          {nextSession ? (
            <div className="border-t border-white/15 pt-4 text-center xl:border-x xl:border-t-0 xl:px-6 xl:py-3">
              <span className="block text-xs text-white/75">موعد الحلقة القادمة</span>
              <strong className="mt-1.5 flex items-center justify-center gap-2 whitespace-nowrap text-[17px] font-extrabold">
                {Icon.clock('h-5 w-5')}
                {nextSession}
              </strong>
            </div>
          ) : null}
          <p className={`whitespace-nowrap border-t border-white/15 pt-3 text-center text-[27px] font-extrabold leading-[2] text-gold-200 xl:col-span-1 xl:col-start-3 xl:justify-self-end xl:border-t-0 xl:pt-0 2xl:text-[34px] ${nextSession ? '' : 'md:col-span-2'}`}>
            وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا
          </p>
        </div>
      </section>
      {openCircle && data.circles.length === 0 ? (
        <section aria-label="افتتاح حلقة" className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-gold bg-gold-soft p-5">
          <p className="font-bold text-navy">ليست لك حلقة بعد. افتتح حلقة تحفيظ ثم أضف طلابها.</p>
          <Link prefetch={false} href="/circles/open" className="rounded-xl bg-gold-gradient px-5 py-2.5 text-sm font-bold text-navy shadow-card">افتتاح حلقة تحفيظ</Link>
        </section>
      ) : null}

      {requestCourse ? (
        <section aria-label="دوراتي" className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-navy-200 bg-navy-50 p-5">
          <p className="font-bold text-navy">تريد فتح دورة؟ أرسل طلبها للاعتماد.</p>
          <span className="flex flex-wrap items-center gap-3">
            <Link prefetch={false} href="/course-requests" className="text-sm font-bold text-gold-700 hover:underline">طلباتي</Link>
            <Link prefetch={false} href="/course-requests/new" className="rounded-xl bg-gold-gradient px-5 py-2.5 text-sm font-bold text-navy shadow-card">إضافة دورة جديدة</Link>
          </span>
        </section>
      ) : null}

      <section aria-label="الخطوة التالية" className="flex flex-wrap items-center gap-4 rounded-[18px] border border-gold-200 bg-gradient-to-l from-white to-gold-soft p-5 shadow-card sm:gap-5 sm:px-7 sm:py-6">
        <span className="grid h-[52px] w-[52px] shrink-0 place-items-center rounded-[17px] bg-gold-200 text-gold-700 sm:h-16 sm:w-16">{Icon.book('h-7 w-7')}</span>
        <span className="min-w-0 flex-1">
          <span className="block text-xs font-bold text-gold-700">خطوتك التالية</span>
          <h2 className="mt-0.5 text-xl font-extrabold text-navy sm:text-2xl">{resume ? 'أكمل رصد جلستك' : 'ابدأ حلقة اليوم'}</h2>
        </span>
        {canStart ? (
          <Link prefetch={false} href={entry} className="relative inline-flex h-[50px] w-full items-center justify-center gap-2.5 rounded-xl bg-navy px-6 text-sm font-bold text-white shadow-lift transition hover:bg-navy-700 sm:w-auto">
            <LinkPending />
            {resume ? 'متابعة الرصد' : 'بدء الحلقة الآن'}
            {Icon.arrow('h-5 w-5')}
          </Link>
        ) : (
          // لا رابط ولا معالج، فحذف disabled من HTML لا يفعل شيئاً؛ والمنع نفسه في الخادم (D54، D151)
          <button type="button" disabled className="inline-flex h-[50px] w-full cursor-not-allowed items-center justify-center gap-2.5 rounded-xl border border-line bg-line-soft px-6 text-sm font-bold text-ink-muted sm:w-auto">
            بدء الحلقة الآن
            {Icon.shield('h-5 w-5')}
          </button>
        )}
      </section>

      <section aria-label="ملخص الحلقة" className="grid gap-3 md:grid-cols-3 md:gap-4">
        <Stat href="/students" icon="students" value={data.enrolled} label="الطلاب المسجلون" note={null} prefetch={data.enrolled <= 100} />
        <Stat href="/students" icon="star" value={activeMonth} label="الطلاب النشطون" note="خلال هذا الشهر" />
        <Stat
          href="/reports/plan"
          icon="chart"
          value={planPct === null ? '—' : `${planPct}%`}
          label="نسبة إنجازي"
          note={plan.target > 0 ? `هذا الشهر: ${pages(plan.done)} من ${pages(plan.target)} صفحة` : 'لا خطة مسجَّلة لهذا الشهر'}
        />
      </section>

      <div className="grid gap-[18px] xl:grid-cols-[1.15fr_0.85fr]">
        <section className={panel}>
          <Heading eyebrow="أداء الحلقة" title="إنجازي هذا اليوم" />
          <div className="mt-5 grid grid-cols-2 gap-3 sm:grid-cols-4">
            <Figure value={data.enrolled} label="المسجلون" />
            <Figure value={data.active_today} label="النشطون" />
            <Figure value={pages(data.new_quarters)} label="صفحات الحفظ" />
            <Figure value={pages(data.review_quarters)} label="صفحات المراجعة" />
          </div>
          <div className="mt-4 border-t border-line pt-4">
            <DailyWhatsApp summaries={summaries} />
          </div>
        </section>

        <section className={panel}>
          <Heading
            eyebrow="بحاجة إلى انتباهك"
            title="بانتظار إجراء"
            extra={<b className={`grid h-7 min-w-7 place-items-center rounded-[9px] px-1.5 text-[13px] tabular-nums ${waiting ? 'bg-gold-soft text-gold-700' : 'bg-navy-50 text-ink-muted'}`}>{waiting}</b>}
          />
          {waiting ? (
            <ul className="mt-5 space-y-2">
              {shownReview.map((s) => (
                <li key={s.id}>
                  <Link prefetch={false} href={`/students/${s.id}/edit`} className="relative flex w-full items-center gap-3 rounded-[13px] border border-line bg-paper p-3 transition hover:border-gold/60">
                    <LinkPending />
                    <span className="grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-navy-50 font-extrabold text-navy">{s.name.trim().charAt(0)}</span>
                    <span className="min-w-0 flex-1">
                      <b className="block truncate text-[13px] text-ink">{s.name}</b>
                      <span className="mt-0.5 block text-xs text-ink-muted">خطته تحتاج إلى مراجعة</span>
                    </span>
                    <span className="flex shrink-0 items-center gap-1 text-xs font-bold text-gold-700">
                      <span className="hidden sm:inline">مراجعة الآن</span>
                      {Icon.arrow('h-4 w-4')}
                    </span>
                  </Link>
                </li>
              ))}
              {shownOther.map((p, i) => (
                <li key={`${p.link}-${i}`}>
                  <Link prefetch={false} href={p.link} className="relative flex w-full items-center justify-between gap-3 rounded-[13px] border border-line bg-paper p-3 text-[13px] font-bold text-ink transition hover:border-gold/60">
                    <LinkPending />
                    <span className="min-w-0 truncate">{p.title}</span>
                    <span className="shrink-0 text-gold-700">{Icon.arrow('h-4 w-4')}</span>
                  </Link>
                </li>
              ))}
              {review.length > shownReview.length || pending.length > shownOther.length ? (
                <li className="flex flex-wrap gap-x-4 gap-y-1 pt-1 text-xs font-bold text-gold-700">
                  {review.length > shownReview.length ? (
                    <Link prefetch={false} href="/students?plan=review" className="hover:underline">
                      كل الخطط التي تحتاج مراجعة ({review.length})
                    </Link>
                  ) : null}
                  {pending.length > shownOther.length ? (
                    <Link prefetch={false} href="/pending" className="hover:underline">
                      بانتظار إجرائي ({pending.length})
                    </Link>
                  ) : null}
                </li>
              ) : null}
            </ul>
          ) : (
            <p className="mt-5 flex min-h-[82px] items-center justify-center gap-2 rounded-[13px] border border-dashed border-line bg-paper text-[13px] font-medium text-ink-muted">
              <span className="text-gold-700">{Icon.check('h-4 w-4')}</span>
              لا شيء ينتظرك الآن
            </p>
          )}
        </section>
      </div>

      <section className={panel}>
        <Heading eyebrow="اختصارات مفيدة" title="إجراءات سريعة" />
        <div className="mt-4 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          {actions.map(([label, icon, href]) => (
            <Link prefetch={false} key={label} href={href} className="relative flex min-h-[72px] items-center gap-3 rounded-[13px] border border-line bg-white p-3 text-ink transition hover:border-gold-400 hover:bg-gold-50">
              <LinkPending />
              <IconBox icon={icon} />
              <b className="min-w-0 flex-1 text-[14px]">{label}</b>
              <span className="text-ink-muted">{Icon.arrow('h-4 w-4')}</span>
            </Link>
          ))}
        </div>
        <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-line pt-4">
          <nav aria-label="التقارير" className="flex min-w-0 flex-wrap gap-2">
            {REPORTS.map(([label, href]) => (
              <Link prefetch={false} key={href} href={href} className="relative inline-flex h-9 items-center rounded-[10px] border border-line bg-paper px-3 text-[13px] font-bold text-navy transition hover:border-gold-400 hover:bg-gold-50">
                <LinkPending />
                {label}
              </Link>
            ))}
          </nav>
          <DailyWhatsApp summaries={summaries} />
        </div>
      </section>
    </div>
  );
}
