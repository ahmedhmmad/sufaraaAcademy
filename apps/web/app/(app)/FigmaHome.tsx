// الرئيسية بأسلوب قالب Figma (D60): نفس بيانات لوحة الطاقم تماماً، والاختلاف في الشكل فقط. لا يُحمَّل إلا حين يكون القالب figma.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { Badge, Card, Empty, Meter } from '@/components/ui';
import { formatQuarters } from '@/lib/quarters';

export interface FigmaCircle {
  id: string;
  name: string;
  /** رمز الدورة الفرعي وملاحظة المجموعة (الصف) */
  sub_code?: string | null;
  group_note?: string | null;
  type: string;
  center: string | null;
  teacher: string | null;
  enrolled: number;
  done: number;
}
export interface FigmaHomeProps {
  name: string;
  isTeacher: boolean;
  canStudents: boolean;
  dateLine: string;
  stats: { circlesToday: number; teachersAttended: number; students: number; attPct: number; hasAtt: boolean; workToday: number; examsLive: number; scoring: number; scored: number };
  circles: FigmaCircle[];
  pendingJuz: { student_id: string; current_juz: number; quarters_in_current_juz: number; juz_limit_quarters: number; studentId: string | null; studentName: string | null }[];
  pendingJuzCount: number;
  /** لم تعد تُعرض هنا: الاختبارات بانتظار الاعتماد ضمن «بانتظار إجرائك» */
  liveExams?: { id: string; title: string; kind: string; status: string }[];
  attendanceCard: ReactNode;
  weekCard: ReactNode;
  /** spec/116: عددا الدورات القائمة والمنتهية */
  courseTiles: ReactNode;
  /** العددان في بطاقة خامسة بين المؤشرات (رئيسية الإدارة) */
  courseCard: ReactNode;
  /** spec/32: ما ينتظر قرار المستخدم (أول البنود والعدد الكلي) */
  pending: { title: string; detail: string; link: string; action: string }[];
  pendingCount: number;
  /** ملخص المراكز هذا الشهر للإدارة ومشرف المركز (بطاقات لا جدول) */
  centers: { id: string; name: string; students: number; newQuarters: number; attPct: number | null }[] | null;
  /** جدول حلقات اليوم لمن يدير حلقات بنفسه (المعلم ومشرف المركز)؛ الإدارة العامة تصل إليه من «متابعة أعمال اليوم» */
  showCircles: boolean;
}

const TILE = {
  navy: 'bg-navy-50 text-primary-container',
  gold: 'bg-gold-100 text-gold-700',
  green: 'bg-ok-bg text-ok-fg',
  amber: 'bg-warn-bg text-warn-fg',
} as const;

function Stat({ label, value, note, icon, tone, href }: { label: string; value: number | string; note: string; icon: keyof typeof Icon; tone: keyof typeof TILE; href: string }) {
  return (
    <Link href={href} className="flex items-center gap-3.5 rounded-2xl border border-[rgba(15,35,82,.07)] bg-white p-4 shadow-card transition hover:border-gold">
      <span className={`flex h-[46px] w-[46px] shrink-0 items-center justify-center rounded-[13px] ${TILE[tone]}`}>{Icon[icon]('h-5 w-5')}</span>
      <span className="min-w-0">
        <span className="block text-[11px] text-ink-muted">{label}</span>
        <strong className="block text-[1.65rem] font-extrabold leading-tight tabular-nums">{value}</strong>
        <small className="block text-[10px] text-ok-fg">{note}</small>
      </span>
    </Link>
  );
}

export function FigmaHome(p: FigmaHomeProps) {
  const heroStyle = p.isTeacher ? undefined : { background: 'linear-gradient(125deg,#0a1838,#0f2352 68%,#17356f)' };
  const s = p.stats;
  return (
    <div className="space-y-5">
      <section className={`relative flex min-h-[210px] items-center justify-between overflow-hidden rounded-[20px] p-6 text-white shadow-lift sm:p-9 ${p.isTeacher ? 'bg-navy-gradient' : ''}`} style={heroStyle}>
        <div className="pointer-events-none absolute inset-0 opacity-[.065] [background-image:repeating-linear-gradient(135deg,transparent_0_32px,#fff_33px,transparent_34px_66px)]" aria-hidden="true" />
        <div className="relative">
          <span className="text-[11px] text-white/80">{p.dateLine}</span>
          <h1 className="mt-2 text-2xl font-normal leading-snug sm:text-[1.7rem]">
            السلام عليكم ورحمة الله، <b className="font-extrabold text-gold-300">{p.name}</b>
          </h1>
          <p className="mt-1 text-sm text-white/75">{p.isTeacher ? 'نسأل الله لك يوماً مباركاً مع طلابك' : 'إليك ملخص أداء الأكاديمية لهذا اليوم'}</p>
          <div className="mt-5 flex flex-wrap gap-2.5">
            {p.isTeacher ? (
              <Link href="/today" className="ui-btn-gold inline-flex h-10 items-center gap-2 rounded-[11px] border border-gold/40 bg-gold-gradient px-4 text-xs font-bold text-navy-900 shadow-sm">
                {Icon.today('h-4 w-4')} ابدأ يومي
              </Link>
            ) : (
              <Link href="/circles" className="inline-flex h-10 items-center gap-2 rounded-[11px] border border-gold/40 bg-gold-gradient px-4 text-xs font-bold text-navy-900 shadow-sm">
                {Icon.today('h-4 w-4')} متابعة أعمال اليوم
              </Link>
            )}
            {p.canStudents ? (
              <Link href="/students" className="inline-flex h-10 items-center gap-2 rounded-[11px] border border-white/30 bg-white/10 px-4 text-xs font-bold text-white">
                {Icon.students('h-4 w-4')} عرض الطلاب
              </Link>
            ) : null}
          </div>
        </div>
        <div className="relative hidden min-w-[260px] text-center text-gold-300 lg:block">
          <span className="text-2xl">﴿</span>
          <p className="my-1 text-[1.35rem] font-bold text-[#f4e3b8]">وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا</p>
          <span className="text-2xl">﴾</span>
          <small className="block text-[10px] text-white/60">سورة المزمل · 4</small>
        </div>
      </section>

      {p.attendanceCard}

      {p.courseTiles}

      <div className={`grid grid-cols-2 gap-3.5 ${p.courseCard ? 'xl:grid-cols-5' : 'xl:grid-cols-4'}`}>
        <Stat label="حلقات اليوم" value={s.circlesToday} note={`${s.teachersAttended} معلم أقرّ حضوره`} icon="book" tone="gold" href="/circles" />
        <Stat label="الطلاب النشطون" value={s.students} note={s.hasAtt ? `نسبة الحضور اليوم ${s.attPct}%` : 'لم يُسجَّل حضور بعد'} icon="students" tone="green" href={p.canStudents ? '/students' : '/centers'} />
        <Stat label="أعمال سُجّلت اليوم" value={s.workToday} note="حفظ ومراجعة وواجبات" icon="chart" tone="navy" href="/circles" />
        <Stat label="اختبارات جارية" value={s.examsLive} note={`${s.scoring} قيد الرصد · ${s.scored} بانتظار الاعتماد`} icon="exams" tone="amber" href="/exams" />
        {p.courseCard}
      </div>

      <div className="grid gap-4 xl:grid-cols-[1.35fr_1fr]">
        <div className="space-y-4">
        <Card title="بانتظار إجرائك" action={p.pendingCount ? <Badge tone="gold">{p.pendingCount}</Badge> : undefined}>
          {p.pending.length ? (
            <ul className="divide-y divide-line">
              {p.pending.map((i, n) => (
                <li key={`${i.link}-${n}`} className="flex items-center gap-2.5 py-2.5">
                  <span className="flex h-[37px] w-[37px] shrink-0 items-center justify-center rounded-[10px] bg-gold-100 text-gold-700">{Icon.alert('h-4 w-4')}</span>
                  <p className="min-w-0 flex-1 text-xs">
                    <Link href={i.link} className="block truncate font-bold hover:underline">{i.title}</Link>
                    <small className="block truncate text-[10px] text-ink-muted">{i.detail}</small>
                  </p>
                  <Link href={i.link} className="shrink-0 text-[11px] font-bold text-gold-700 hover:underline">{i.action}</Link>
                </li>
              ))}
            </ul>
          ) : (
            <p className="rounded-xl bg-ok-bg px-3 py-4 text-sm text-ok-fg">لا شيء معلَّق الآن. بارك الله في جهودكم.</p>
          )}
          {p.pendingCount > p.pending.length ? (
            <Link href="/pending" className="mt-3 inline-flex items-center gap-1 text-xs font-bold text-gold-700 hover:underline">عرض الكل ({p.pendingCount}) {Icon.arrow('h-3.5 w-3.5')}</Link>
          ) : null}
        </Card>

        {/* D306: متابعة تعليمية لا قرار، فلا تدخل في «بانتظار إجرائك» ولا في عدده */}
        {p.pendingJuz.length ? (
          <Card title="متابعة التثبيت" action={<Badge tone="gold">{p.pendingJuzCount}</Badge>}>
            <p className="mb-1 text-[11px] text-ink-muted">طلاب بلغوا حد الجزء ويحتاجون إلى تثبيته قبل المتابعة</p>
            <ul className="divide-y divide-line">
              {p.pendingJuz.map((j) => (
                <li key={j.student_id} className="flex items-center gap-2.5 py-2.5">
                  <span className="flex h-[37px] w-[37px] shrink-0 items-center justify-center rounded-[10px] bg-warn-bg text-warn-fg">{Icon.alert('h-4 w-4')}</span>
                  <p className="min-w-0 flex-1 text-xs">
                    <b className="block">متابعة تثبيت: الجزء {j.current_juz}</b>
                    <small className="block text-[10px] text-ink-muted">
                      <Link href={`/students/${j.studentId}`} className="font-bold text-primary-container hover:underline">{j.studentName}</Link> بلغ حد الجزء ({formatQuarters(j.quarters_in_current_juz)} من {formatQuarters(j.juz_limit_quarters)})
                    </small>
                  </p>
                </li>
              ))}
            </ul>
          </Card>
        ) : null}
        </div>

        {p.centers ? (
          <Card title="المراكز هذا الشهر" action={<Link href="/reports/metrics" className="text-xs font-bold text-gold-700 hover:underline">المقاييس والمقارنة</Link>}>
            {p.centers.length ? (
              <ul className="divide-y divide-line">
                {p.centers.map((c) => (
                  <li key={c.id} className="flex items-center gap-2.5 py-2.5">
                    <span className="flex h-[37px] w-[37px] shrink-0 items-center justify-center rounded-[10px] bg-navy-50 text-primary-container">{Icon.pin('h-4 w-4')}</span>
                    <Link href={`/centers/${c.id}`} className="min-w-0 flex-1 truncate text-sm font-bold hover:underline">{c.name}</Link>
                    <span className="text-[11px] text-ink-muted"><b className="tabular-nums text-ink">{c.students}</b> طالب</span>
                    <span className="hidden text-[11px] text-ink-muted sm:inline"><b className="tabular-nums text-ink">{formatQuarters(c.newQuarters)}</b> حفظ</span>
                    <span className="text-[11px] text-ink-muted">حضور <b className="tabular-nums text-ink">{c.attPct === null ? '—' : `${c.attPct}%`}</b></span>
                  </li>
                ))}
              </ul>
            ) : (
              <Empty>لا مراكز في نطاقك.</Empty>
            )}
          </Card>
        ) : null}

        {p.showCircles ? (
        <div className="xl:col-span-2">
          <Card title="جدول حلقات اليوم" action={<Badge tone="gray">{p.circles.length} حلقة</Badge>}>
            {p.circles.length ? (
              <ul className="divide-y divide-line">
                {p.circles.map((c) => (
                  <li key={c.id} className="grid grid-cols-[2.6rem_1fr_auto] items-center gap-3 py-3 md:grid-cols-[2.6rem_1fr_12rem_auto]">
                    <span className="flex h-[38px] w-[38px] items-center justify-center rounded-[10px] bg-gold-100 text-gold-700">{Icon.book('h-4 w-4')}</span>
                    <div className="min-w-0">
                      <b className="block truncate text-sm">{c.name}{c.sub_code ? <span className="ms-1.5 rounded bg-gold-soft px-1.5 text-[11px] font-bold text-gold-700">{c.sub_code}</span> : null}{c.group_note ? <span className="ms-1.5 text-[11px] font-normal text-ink-muted">- {c.group_note}</span> : null}</b>
                      <small className="block text-[11px] text-ink-muted">
                        {c.type === 'hifz' ? 'تحفيظ' : 'دورة'}
                        {c.center ? ` · ${c.center}` : ''}
                        {` · ${c.teacher ? `المعلم: ${c.teacher}` : 'لم يُعيَّن معلم'}`}
                      </small>
                    </div>
                    <div className="hidden md:block">
                      <div className="mb-1 flex justify-between text-[10px] text-ink-muted">
                        <span>سُجّلت أعمالهم</span>
                        <b className="tabular-nums text-ink">
                          {c.done} / {c.enrolled}
                        </b>
                      </div>
                      <Meter value={c.done} max={c.enrolled || 1} label="تقدم تسجيل الأعمال اليوم" />
                    </div>
                    <Link href={`/circles/${c.id}/day`} className="ui-btn-ghost inline-flex h-9 items-center gap-1.5 rounded-[11px] border border-[#cbd2e1] bg-white px-3 text-xs font-bold text-primary-container">
                      دخول الحلقة
                    </Link>
                  </li>
                ))}
              </ul>
            ) : (
              <Empty>لا حلقات منعقدة اليوم حسب الجداول.</Empty>
            )}
          </Card>
        </div>
        ) : null}
        {p.weekCard}
      </div>
    </div>
  );
}
