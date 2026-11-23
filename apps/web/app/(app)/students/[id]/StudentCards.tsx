// ملف الطالب للمعلم (D147، spec/60): بطاقة عريضة بالاسم والبرنامج وزر «تعديل»، ثم خمس بطاقات متساوية
// (البيانات والحساب، إنجاز الطالب، الحضور، الاختبارات، ترتيبه في الحلقة). «البيانات والحساب» تفتح شاشة التعديل (D148)، وغيرها يفتح قسمه تحتها (D145).
// الحضور بطاقة مستقلة ويبقى أيضاً في «إنجاز الطالب» (D153): زر «إرسال لولي الأمر» سيُضاف في آخرها بما فيها.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { GuardianMonthlyButton, type GuardianMonthlyState } from './GuardianMonthly';

export interface StudentCardsData {
  editHref: string;
  info: { circle: string; center: string; login: string; phone: string; guardianPhone: string };
  progress: { juz: number | string; total: string; month: string; att: string; plan: string; doneText: string | null; percent: number | null };
  attendance: { present: number; late: number; absent: number; excused: number; pct: string } | null;
  exams: { count: number; last: string };
  rank: { rank: number; total: number } | null;
  /** زر «إرسال لولي الأمر» الشهري (D157)؛ null لمن لا يحق له */
  guardian: { studentId: string; state: GuardianMonthlyState } | null;
}

export function TeacherStudentHero({ name, main, sub, editHref, transfer }: { name: string; main: string; sub: string; editHref: string; transfer?: { href: string; label: string } }) {
  return (
    <section className="relative flex max-h-[20vh] min-h-[96px] items-center justify-between gap-4 overflow-hidden rounded-[20px] border border-gold/25 bg-navy-gradient px-5 py-4 text-white shadow-card sm:px-7">
      <div className="min-w-0">
        <h1 className="truncate text-[26px] font-extrabold leading-9 text-gold-300 sm:text-[30px]">{name}</h1>
        <p className="mt-1 flex flex-wrap items-center gap-x-2 text-[15px] font-bold text-navy-50">
          <span>{main}</span>
          <span aria-hidden="true" className="text-gold-300/70">·</span>
          <span className="text-gold-soft">{sub}</span>
        </p>
      </div>
      <span className="flex shrink-0 flex-wrap items-center gap-2 self-start">
        {transfer ? (
          <Link href={transfer.href} className="inline-flex h-10 items-center gap-1.5 rounded-xl border-2 border-gold-300 px-4 text-sm font-extrabold text-gold-300 transition hover:bg-white/10">
            {transfer.label}
          </Link>
        ) : null}
        <Link href={editHref} className="inline-flex h-10 items-center gap-1.5 rounded-xl bg-gold-gradient px-4 text-sm font-extrabold text-navy-900 shadow-card transition hover:opacity-90">
          تعديل
        </Link>
      </span>
    </section>
  );
}

function Card({ id, tab, title, icon, href, children, top, footer }: { id: string; tab: string; title: string; icon: keyof typeof Icon; href?: string; children: ReactNode; top?: ReactNode; footer?: ReactNode }) {
  const on = tab === id;
  // التذييل (زر) خارج الرابط: الضغط عليه لا يفتح التبويب
  return (
    <div className={`flex h-full min-h-[190px] flex-col rounded-2xl border bg-white p-5 shadow-card transition hover:border-gold hover:shadow-hover ${on ? 'border-gold ring-2 ring-gold/40' : 'border-line'}`}>
    <Link href={href ?? `?tab=${id}`} scroll={false} aria-current={on ? 'page' : undefined} className="flex flex-1 flex-col">
      <span className="mb-2 flex items-center justify-between gap-2">
        <span className="text-lg font-extrabold text-navy">{title}</span>
        <span className={`flex h-10 w-10 items-center justify-center rounded-xl ${on ? 'bg-gold-gradient text-navy-900' : 'bg-gold-100 text-gold-700'}`}>{Icon[icon]('h-5 w-5')}</span>
      </span>
      {top}
      <span className="flex flex-1 flex-col gap-1.5 text-sm">{children}</span>
    </Link>
    {footer}
    </div>
  );
}

function Row({ label, value, tone = 'text-navy', ltr = false }: { label: string; value: ReactNode; tone?: string; ltr?: boolean }) {
  return (
    <span className="flex items-baseline justify-between gap-2 border-b border-line/60 pb-1 last:border-0">
      <span className="shrink-0 whitespace-nowrap text-ink-muted">{label}</span>
      <b dir={ltr ? 'ltr' : undefined} className={`min-w-0 truncate text-end tabular-nums ${tone}`}>{value}</b>
    </span>
  );
}

export function StudentCards({ tab, d }: { tab: string; d: StudentCardsData }) {
  const pct = d.progress.percent;
  return (
    <div className="grid auto-rows-fr grid-cols-1 gap-4 lg:grid-cols-3">
      <Card id="info" tab={tab} href={d.editHref} title="البيانات والحساب" icon="user">
        <Row label="الحلقة" value={d.info.circle} />
        <Row label="المركز" value={d.info.center} />
        <Row label="اسم الدخول" value={d.info.login} ltr />
        <Row label="رقم الطالب" value={d.info.phone} ltr />
        <Row label="رقم ولي الأمر" value={d.info.guardianPhone} ltr />
      </Card>
      <Card
        id="progress"
        tab={tab}
        title="إنجاز الطالب"
        icon="book"
        footer={d.guardian ? <GuardianMonthlyButton studentId={d.guardian.studentId} initial={d.guardian.state} /> : undefined}
        top={
          d.progress.doneText ? (
            <span className="mb-3 block">
              <span className="block text-sm font-bold tabular-nums text-gold-700">{d.progress.doneText}</span>
              <span className="mt-1.5 block h-1.5 overflow-hidden rounded-full bg-navy-50">
                <span className="block h-full rounded-full bg-gold-gradient" style={{ width: `${Math.min(100, pct ?? 0)}%` }} />
              </span>
            </span>
          ) : null
        }
      >
        <Row label="الجزء الحالي" value={d.progress.juz} />
        <Row label="الحفظ الكلي" value={d.progress.total} />
        <Row label="حفظ الشهر" value={d.progress.month} tone="text-gold-700" />
        <Row label="الحضور" value={d.progress.att} />
        <Row label="خطة الشهر" value={d.progress.plan} />
      </Card>
      <Card id="attendance" tab={tab} title="الحضور" icon="clock">
        {d.attendance ? (
          <>
            <Row label="حاضر" value={d.attendance.present} />
            <Row label="متأخر" value={d.attendance.late} />
            <Row label="غائب" value={d.attendance.absent} tone="text-bad-fg" />
            <Row label="معذور" value={d.attendance.excused} />
            <Row label="النسبة (30 يوماً)" value={d.attendance.pct} />
          </>
        ) : (
          <span className="flex flex-1 items-center justify-center text-ink-muted">لا حضور مسجَّل بعد</span>
        )}
      </Card>
      <Card id="exams" tab={tab} title="الاختبارات" icon="exams">
        <Row label="المعتمدة" value={d.exams.count} />
        <Row label="آخر نتيجة" value={d.exams.last} />
      </Card>
      <Card id="rank" tab={tab} href="/reports/leaderboard" title="ترتيبه في الحلقة" icon="star">
        {d.rank ? (
          <span className="flex flex-1 items-center justify-center gap-2">
            <b className="text-5xl font-extrabold tabular-nums text-navy">{d.rank.rank}</b>
            <span className="text-base font-bold text-ink-muted">من {d.rank.total}</span>
          </span>
        ) : (
          <span className="flex flex-1 items-center justify-center text-ink-muted">—</span>
        )}
      </Card>
    </div>
  );
}
