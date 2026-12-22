'use client';

// spec/115: تسجيل أسبوع الدورة: الدروس المنجزة وسورة الدورة مرة واحدة، ثم حضور كل طالب، وتُحفظ كلها معاً.
import { useEffect, useState } from 'react';
import { btnGold, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { EnrollmentStateBadge, EnrollmentStateButton } from '@/components/EnrollmentState';
import { attendanceBlocked } from '@/lib/enrollment-state';
import { countsOf, findSurah, markOf, type WeekMark, type WeekStatus } from '@/lib/course-week';
import { rpc } from '@/lib/client-api';
import { SURAHS } from '@/lib/quran';
import { useAction } from '@/lib/use-action';
import { useGuardianWa } from './GuardianSummary';
import type { DayStudent } from './StudentWork';
import { SurahInput } from './SurahInput';

/** get_course_week */
export interface CourseWeek {
  start: string;
  end: string;
  today: string;
  next_due: string | null;
  recorded: boolean;
  open: boolean;
  can_edit: boolean;
  has_surah: boolean;
  sessions_default: number;
  previous_surah: number | null;
  record: { lessons: string; current_surah: number | null; sessions_count: number; version: number } | null;
}

const surahName = (n: number | null | undefined) => (n ? (SURAHS[n - 1]?.name ?? '') : '');
const STATUS: [WeekStatus, string, string][] = [
  ['present', 'حاضر', 'border-ok-bd bg-ok-bg text-ok-fg'],
  ['partial', 'جزئي', 'border-warn-bd bg-warn-bg text-warn-fg'],
  ['absent', 'غائب', 'border-bad-bd bg-bad-bg text-bad-fg'],
];

export function CourseWeekForm({ circleId, week, students, disabled }: { circleId: string; week: CourseWeek; students: DayStudent[]; disabled: boolean }) {
  const eligible = students.filter((s) => !attendanceBlocked(s));
  const [lessons, setLessons] = useState(week.record?.lessons ?? '');
  const [surah, setSurah] = useState(surahName(week.record ? week.record.current_surah : week.previous_surah));
  const [sessionsText, setSessions] = useState(() =>
    String(week.record?.sessions_count ?? (Math.max(0, ...students.map((s) => (s.weekly ? s.weekly.days_present + s.weekly.days_absent : 0))) || week.sessions_default)),
  );
  const [marks, setMarks] = useState<Record<string, WeekMark | null>>(() => Object.fromEntries(students.map((s) => [s.student_id, markOf(s.weekly)])));
  const [notes, setNotes] = useState<Record<string, string>>(() => Object.fromEntries(students.map((s) => [s.student_id, s.weekly?.note ?? ''])));
  const [tellGuardians, setTellGuardians] = useState(true);
  const [dirty, setDirty] = useState(false);
  const { busy, error, done, ready, run, setError, setDone } = useAction();
  const gw = useGuardianWa(circleId);

  useEffect(() => {
    if (!dirty) return;
    const h = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener('beforeunload', h);
    return () => window.removeEventListener('beforeunload', h);
  }, [dirty]);

  const locked = disabled || !week.can_edit;
  const sessions = Number(sessionsText);
  const sessionsOk = Number.isInteger(sessions) && sessions >= 1 && sessions <= 7;
  const remaining = eligible.filter((s) => !countsOf(marks[s.student_id], sessions));
  const change = () => {
    setDirty(true);
    setDone(null);
    setError(null);
  };
  const mark = (id: string, m: WeekMark) => {
    change();
    setMarks((x) => ({ ...x, [id]: m }));
  };

  async function save() {
    const found = findSurah(surah);
    if (!lessons.trim()) return setError('اكتب الدروس المنجزة خلال الأسبوع');
    if (week.has_surah && surah.trim() && !found) return setError(`لا سورة باسم «${surah.trim()}»؛ اخترها من القائمة`);
    if (!sessionsOk) return setError('عدد لقاءات الأسبوع من 1 إلى 7');
    if (remaining.length) return setError(`حدّد حضور: ${remaining.slice(0, 3).map((s) => s.name).join('، ')}${remaining.length > 3 ? ` و${remaining.length - 3} غيرهم` : ''}`);
    const items = eligible.map((s) => ({
      student_id: s.student_id,
      ...countsOf(marks[s.student_id], sessions)!,
      note: notes[s.student_id]?.trim() || null,
      ...(s.weekly ? { base_version: s.weekly.version } : {}),
    }));
    // ولي الأمر: من تغيّر حضوره وحضر لقاءً على الأقل (كما في اليومي: لا رسالة للغائب)
    const changed = items.filter((i) => {
      const old = students.find((s) => s.student_id === i.student_id)?.weekly;
      return i.days_present > 0 && (!old || old.days_present !== i.days_present || old.days_absent !== i.days_absent || (old.note ?? null) !== i.note);
    });
    const ok = await run(
      () =>
        rpc('record_course_week', {
          p_circle: circleId,
          p_week_end: week.end,
          p_lessons: lessons.trim(),
          p_surah: week.has_surah ? (found?.number ?? null) : null,
          p_sessions: sessions,
          p_items: items,
          p_base_version: week.record?.version ?? null,
        }),
      { success: 'حُفظ الأسبوع ✓', onOk: () => setDirty(false) },
    );
    if (ok && tellGuardians) for (const i of changed) if (gw.wanted(i.student_id)) await gw.queue(i.student_id, week.end);
  }

  const withPhone = eligible.filter((s) => gw.rows[s.student_id]?.has_phone).length;
  return (
    <div className="space-y-5">
      <section className="space-y-4 rounded-2xl border border-line bg-white p-5 shadow-card" aria-label="بيانات الأسبوع">
        <Field label="الدروس المنجزة خلال الأسبوع" htmlFor="cw-lessons">
          <textarea
            id="cw-lessons"
            rows={3}
            maxLength={2000}
            value={lessons}
            disabled={locked}
            onChange={(e) => { change(); setLessons(e.target.value); }}
            className={`${inputCls} h-auto py-2.5`}
          />
        </Field>
        <div className="grid gap-4 sm:grid-cols-[1fr_12rem]">
          {week.has_surah ? (
            <Field label="سورة الدورة الحالية" htmlFor="cw-surah">
              <SurahInput id="cw-surah" value={surah} disabled={locked} onChange={(v) => { change(); setSurah(v); }} />
            </Field>
          ) : null}
          <Field label="لقاءات هذا الأسبوع" htmlFor="cw-sessions">
            <input
              id="cw-sessions"
              type="number"
              inputMode="numeric"
              min={1}
              max={7}
              dir="ltr"
              value={sessionsText}
              disabled={locked}
              onChange={(e) => { change(); setSessions(e.target.value); }}
              className={`${inputCls} text-center tabular-nums`}
            />
          </Field>
        </div>
      </section>

      <section className="rounded-2xl border border-line bg-white shadow-card" aria-label="حضور الطلاب">
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-line p-4">
          <p className="text-sm font-bold text-navy">
            حضور الطلاب <span className="font-normal text-ink-muted">{remaining.length ? `(بقي ${remaining.length} من ${eligible.length})` : `(${eligible.length})`}</span>
          </p>
          <button
            type="button"
            className={btnGold}
            disabled={locked || !ready || !eligible.length}
            onClick={() => {
              change();
              setMarks((x) => ({ ...x, ...Object.fromEntries(eligible.map((s) => [s.student_id, { status: 'present', missed: 0 } as WeekMark])) }));
            }}
          >
            تسجيل الجميع حضور
          </button>
        </div>
        <ul className="divide-y divide-line">
          {students.map((s) => {
            const blocked = attendanceBlocked(s);
            const m = marks[s.student_id];
            return (
              <li key={s.student_id} className="space-y-2 p-4">
                <div className="flex flex-wrap items-center gap-3">
                  <span className="min-w-0 flex-1 basis-40 font-bold text-navy">
                    {s.name} <EnrollmentStateBadge s={s} />
                  </span>
                  {blocked ? (
                    <span className="text-xs text-ink-muted">لا يُسجَّل له حضور حتى تتغير حالته إلى «مسجّل»</span>
                  ) : (
                    <div role="radiogroup" aria-label={`حضور ${s.name}`} className="flex gap-2">
                      {STATUS.map(([value, label, tone]) => {
                        const on = m?.status === value;
                        return (
                          <button
                            key={value}
                            type="button"
                            role="radio"
                            aria-checked={on}
                            disabled={locked || !ready || (value === 'partial' && !(sessions >= 2))}
                            title={value === 'partial' && !(sessions >= 2) ? 'الجزئي حين تكون لقاءات الأسبوع 2 فأكثر' : undefined}
                            onClick={() => mark(s.student_id, { status: value, missed: value === 'partial' ? Math.min(Math.max(1, m?.missed ?? 1), sessions - 1) : 0 })}
                            className={`h-11 min-w-16 rounded-xl border-[1.5px] px-3 text-sm font-bold transition disabled:cursor-not-allowed disabled:opacity-50 ${on ? tone : 'border-line bg-white text-ink-muted hover:bg-navy-50'}`}
                          >
                            {label}
                          </button>
                        );
                      })}
                    </div>
                  )}
                </div>
                {!blocked && m?.status === 'partial' && sessions >= 2 ? (
                  <label className="flex items-center gap-2 text-sm text-ink">
                    غاب
                    <select
                      value={m.missed < sessions ? m.missed : ''}
                      disabled={locked}
                      aria-label={`ما غابه ${s.name}`}
                      onChange={(e) => mark(s.student_id, { status: 'partial', missed: Number(e.target.value) })}
                      className={`${inputCls} !w-20 shrink-0`}
                    >
                      {m.missed < sessions ? null : <option value="">—</option>}
                      {Array.from({ length: sessions - 1 }, (_, i) => <option key={i} value={i + 1}>{i + 1}</option>)}
                    </select>
                    من أصل {sessions} هذا الأسبوع
                  </label>
                ) : null}
                {blocked ? null : (
                  <details open={!!s.weekly?.note}>
                    <summary className="cursor-pointer text-xs font-bold text-gold-700">ملاحظة المعلم</summary>
                    <input
                      aria-label={`ملاحظة عن ${s.name}`}
                      maxLength={500}
                      value={notes[s.student_id] ?? ''}
                      disabled={locked}
                      onChange={(e) => { change(); setNotes((x) => ({ ...x, [s.student_id]: e.target.value })); }}
                      className={`${inputCls} mt-1`}
                    />
                  </details>
                )}
                {s.enrollment_id ? <EnrollmentStateButton enrollmentId={s.enrollment_id} current={s} studentName={s.name} /> : null}
              </li>
            );
          })}
        </ul>
      </section>

      {gw.enabled && withPhone ? (
        <label className="flex items-center gap-2 text-sm font-bold text-navy">
          <input type="checkbox" className="h-4 w-4 accent-gold" checked={tellGuardians} disabled={locked} onChange={(e) => setTellGuardians(e.target.checked)} />
          إرسال تقرير الأسبوع لأولياء الأمور <span className="font-normal text-ink-muted">({withPhone} لهم رقم واتساب)</span>
        </label>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <p role="status" className="text-sm font-bold text-ok-fg">{done}</p> : null}
      {!week.can_edit ? <Notice>مضى موعد الأسبوع التالي: تعديل هذا الأسبوع للإدارة فقط.</Notice> : null}
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" className={btnPrimary} disabled={locked || busy || !ready || !eligible.length} onClick={() => void save()}>
          {busy ? 'جارٍ الحفظ…' : week.recorded ? 'حفظ التعديل' : 'حفظ الأسبوع'}
        </button>
        {dirty ? <span className="text-xs text-ink-muted">تعديلات لم تُحفظ بعد</span> : null}
      </div>
    </div>
  );
}
