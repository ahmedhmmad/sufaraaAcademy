'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { arabicIncludes } from '@/lib/arabic';
import { Icon } from '@/components/icons';
import { Badge, btnGhost, inputCls } from '@/components/ui';
import { rpc, type Result } from '@/lib/client-api';
import { formatQuarters, pagesToQuarters } from '@/lib/quarters';
import { CourseAttendance } from '../circles/[id]/day/CourseStudent';
import { EMPTY_POS, formatRange, isEmptyPos, nextAyahIdx, parsePos, positionOf, posAfterInDirection, suggestQuarters, SURAHS, type PosInput } from '@/lib/quran';
import { useAction } from '@/lib/use-action';
import { MarkAllPresent } from '../circles/[id]/day/MarkAllPresent';
import { GuardianSummaryBox, useGuardianWa } from '../circles/[id]/day/GuardianSummary';
import { ATTENDANCE_AR, isProgramWork, JuzConfirm, StudentWork, type AttendanceStatus, type DayStudent } from '../circles/[id]/day/StudentWork';

export interface HistoryItem {
  date: string;
  kind: 'new_memorization' | 'review' | 'new_assignment';
  quarters: number;
  note: string | null;
  start: number | null;
  end: number | null;
}
interface Draft {
  newPages: string;
  newPos: PosInput;
  reviewPages: string;
  revPos: PosInput;
  note: string;
  /** آخر مقدار اقترحه النظام من الآيات (للتمييز بينه وبين ما كتبه المعلم) */
  autoNew: string;
  autoRev: string;
}
const EMPTY: Draft = { newPages: '', newPos: EMPTY_POS, reviewPages: '', revPos: EMPTY_POS, note: '', autoNew: '', autoRev: '' };
// D185: بلا أزرار ربع ونصف وصفحة ونصف؛ والكسور تُكتب في الحقل (D104)
const QUICK = [1, 2, 3];
type Tab = 'all' | 'done' | 'pending' | 'follow';

const ATT_ON: Record<AttendanceStatus, string> = {
  present: 'border-ok-bd bg-ok-bg text-ok-fg',
  absent: 'border-bad-bd bg-bad-bg text-bad-fg',
};
const ATT_DOT: Record<AttendanceStatus, string> = { present: 'bg-ok-fg', absent: 'bg-bad-fg' };
const KIND_AR = { new_memorization: 'حفظ جديد', review: 'مراجعة', new_assignment: 'واجب', reading: 'قراءة', tathbeet: 'تثبيت' } as const;
const doneRange = (s: DayStudent, kind: string) => {
  const w = s.work.filter((x) => x.kind === kind && x.start_idx != null);
  if (!w.length) return null;
  return formatRange(Math.min(...w.map((x) => x.start_idx as number)), Math.max(...w.map((x) => x.end_idx as number)));
};
const sum = (s: DayStudent, kind: string) => s.work.filter((w) => w.kind === kind).reduce((n, w) => n + w.quarters, 0);

export function TeacherBoard({ circleId, circleType, date, disabled, students, history, starts = {}, canConfirmJuz = false, bulkAttendance = true }: { circleId: string; circleType: string; date: string; disabled: boolean; students: DayStudent[]; history: Record<string, HistoryItem[]>; starts?: Record<string, { surah: number; ayah: number; after: string; label: string }>; /** صفحة الحلقة للإدارة: تأكيد إتمام الجزء */ canConfirmJuz?: boolean; /** زر «تسجيل حضور الجميع» (صفحة الحلقة تعرضه في ترويستها) */ bulkAttendance?: boolean }) {
  const isCourse = circleType === 'course';
  const [query, setQuery] = useState('');
  const [tab, setTab] = useState<Tab>('all');
  const [selected, setSelected] = useState<string | null>(students[0]?.student_id ?? null);
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [toast, setToast] = useState<string | null>(null);
  const drawerRef = useRef<HTMLElement>(null);
  // ملخص ولي الأمر (D146): بعد كل حفظ أو تعديل لأداء طالب مختار يُدرج في الانتظار أو يتأجل موعده
  const gw = useGuardianWa(circleId);
  const sigs = useRef<Record<string, string>>({});
  useEffect(() => {
    for (const s of students) {
      const sig = JSON.stringify([s.work.map((w) => [w.id, w.version, w.quarters]), s.attendance]);
      const prev = sigs.current[s.student_id];
      sigs.current[s.student_id] = sig;
      if (prev === undefined || prev === sig || !gw.wanted(s.student_id)) continue;
      if (s.attendance?.status === 'absent') continue;
      if (!s.work.some((w) => w.kind !== 'new_assignment') && !(isCourse && s.attendance) && !s.attendance?.missed?.length) continue;
      void gw.queue(s.student_id, date);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [students]);

  // الغائب والمعذور لا يُرصد لهما شيء؛ تسجيل غيابهما هو إتمام أمرهما
  const isDone = (s: DayStudent) => (isCourse ? s.attendance != null : s.work.some((w) => w.kind !== 'new_assignment') || s.attendance?.status === 'absent' || !!s.attendance?.missed?.length);
  const needsFollow = (s: DayStudent) => s.open_assignments.length > 0 || s.attendance?.status === 'absent';
  const counts = {
    all: students.length,
    done: students.filter(isDone).length,
    pending: students.filter((s) => !isDone(s)).length,
    follow: students.filter(needsFollow).length,
  };
  const dirty = Object.values(drafts).some((d) => d.newPages || d.reviewPages || d.note);

  // تحذير عند مغادرة الصفحة وفيها مدخلات غير محفوظة
  useEffect(() => {
    if (!dirty) return;
    const h = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener('beforeunload', h);
    return () => window.removeEventListener('beforeunload', h);
  }, [dirty]);

  const visible = useMemo(() => {
    const q = query.trim();
    return students.filter((s) => (!q || arabicIncludes(s.name, q)) && (tab === 'all' || (tab === 'done' ? isDone(s) : tab === 'pending' ? !isDone(s) : needsFollow(s))));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [students, query, tab]);

  const current = students.find((s) => s.student_id === selected) ?? null;
  // الحفظ الجديد يبدأ افتراضياً من الآية التي تلي نهاية آخر حفظ للطالب (اليوم أو السابق)
  const lastEnd = (id: string): number | null => {
    const st = students.find((x) => x.student_id === id);
    const today = (st?.work ?? []).filter((w) => w.kind === 'new_memorization' && w.end_idx != null).map((w) => w.end_idx as number);
    if (today.length) return Math.max(...today);
    return (history[id] ?? []).find((h) => h.kind === 'new_memorization' && h.end != null)?.end ?? null;
  };
  // وإن لم يكن له حفظ مسجَّل بالآيات (أغلب الطلاب: سجلهم في ملاحظات التقارير الشهرية) فمن نهاية نطاقه في آخر تقرير سابق (D106)
  // وفي اتجاه الطالب (D161): بعد آخر آية في الجزء أول الجزء التالي في اتجاهه، وبلا سجل أول جزئه الحالي
  const startFor = (id: string): PosInput => {
    const p = students.find((x) => x.student_id === id)?.progress;
    const e = lastEnd(id);
    if (e != null) return posAfterInDirection(e, p?.direction);
    const s = starts[id];
    if (s) return { surah: String(s.surah), from: String(s.ayah), to: '', endSurah: '' };
    return posAfterInDirection(null, p?.direction, p?.current_juz ?? p?.start_juz);
  };
  const defaultDraft = (id: string): Draft => ({ ...EMPTY, newPos: startFor(id) });
  const draftOf = (id: string) => drafts[id] ?? defaultDraft(id);
  const setDraft = (id: string, patch: Partial<Draft>) => setDrafts((d) => ({ ...d, [id]: { ...(d[id] ?? defaultDraft(id)), ...patch } }));
  const flash = (m: string) => {
    setToast(m);
    setTimeout(() => setToast(null), 3000);
  };
  const open = (id: string) => {
    setSelected(id);
    // الجوال: النزول إلى لوحة التسجيل؛ والحاسوب: لوحة التسجيل تُمرَّر وحدها، فتبدأ من أعلاها لكل طالب
    if (window.innerWidth < 1024) drawerRef.current?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    else drawerRef.current?.scrollTo({ top: 0 });
  };
  const nextOf = (id: string) => {
    const i = visible.findIndex((s) => s.student_id === id);
    return visible[i + 1]?.student_id ?? null;
  };

  const tabs: [Tab, string][] = [
    ['all', 'الكل'],
    ['done', 'تم التسجيل'],
    ['pending', 'لم يُسجَّل'],
    ['follow', 'يحتاج متابعة'],
  ];

  return (
    <div className="space-y-5">
      <section className="flex flex-col gap-3 rounded-2xl border border-line bg-white p-3 shadow-card lg:flex-row lg:items-center lg:justify-between">
        <label className="relative block w-full lg:w-80">
          <span className="sr-only">بحث عن طالب</span>
          <span className="pointer-events-none absolute start-3 top-3 text-ink-muted">{Icon.search('h-5 w-5')}</span>
          <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="ابحث باسم الطالب…" className={`${inputCls} w-full ps-10`} />
        </label>
        <div className="flex gap-1 overflow-x-auto rounded-xl bg-navy-50 p-1" role="tablist">
          {tabs.map(([k, label]) => (
            <button key={k} type="button" role="tab" aria-selected={tab === k} onClick={() => setTab(k)} className={`whitespace-nowrap rounded-lg px-3.5 py-1.5 text-sm font-bold transition ${tab === k ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted hover:text-primary-container'}`}>
              {label} <span className="tabular-nums opacity-70">({counts[k]})</span>
            </button>
          ))}
        </div>
      </section>

      {bulkAttendance && !disabled && students.some((s) => !s.attendance) ? (
        <section className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-gold/40 bg-gold-soft p-3">
          <p className="text-sm font-bold text-navy">أسرع طريقة: سجّل الجميع حاضرين بضغطة واحدة، ثم غيّر حالة الغائب فقط.</p>
          <MarkAllPresent circleId={circleId} date={date} studentIds={students.filter((s) => !s.attendance).map((s) => s.student_id)} dark />
        </section>
      ) : null}

      <div className="grid items-start gap-5 lg:grid-cols-[1fr_24rem]">
        <section className="overflow-hidden rounded-2xl border border-line bg-white shadow-card">
          {visible.length ? (
            <ul className="divide-y divide-line-soft">
              {visible.map((s) => {
                const nq = sum(s, 'new_memorization');
                const rq = sum(s, 'review');
                const d = draftOf(s.student_id);
                const active = s.student_id === selected;
                return (
                  <li key={s.student_id}>
                    <button type="button" onClick={() => open(s.student_id)} className={`grid w-full grid-cols-[auto_1fr_auto] items-center gap-3 px-4 py-3.5 text-start transition ${active ? 'bg-gold-50' : 'hover:bg-navy-50/60'}`}>
                      <span className="flex h-11 w-11 items-center justify-center rounded-xl ui-avatar bg-navy-gradient text-lg font-extrabold text-gold-300" aria-hidden="true">
                        {s.name.trim().charAt(0)}
                      </span>
                      <span className="min-w-0">
                        <span className="flex flex-wrap items-center gap-2">
                          <span className="truncate font-extrabold text-primary-container">{s.name}</span>
                          {s.attendance ? (
                            <span className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[11px] font-bold ${ATT_ON[s.attendance.status]}`}>
                              <span className={`h-1.5 w-1.5 rounded-full ${ATT_DOT[s.attendance.status]}`} />
                              {ATTENDANCE_AR[s.attendance.status]}
                            </span>
                          ) : null}
                        </span>
                        {isCourse ? (
                          <span className="mt-1 block truncate text-xs text-ink-muted">{s.attendance?.note ? `ملاحظة: ${s.attendance.note}` : 'لا ملاحظة'}</span>
                        ) : null}
                        <span className={`mt-1 flex flex-wrap gap-x-4 gap-y-0.5 text-xs text-ink-muted ${isCourse ? 'hidden' : ''}`}>
                          <span className="tabular-nums">الجزء {s.progress?.current_juz ?? 1}</span>
                          <span>حفظ: <b className="text-primary-container">{nq ? `${formatQuarters(nq)}${doneRange(s, 'new_memorization') ? ` · ${doneRange(s, 'new_memorization')}` : ''}` : d.newPages ? `${d.newPages} (غير محفوظ)` : '—'}</b></span>
                          <span>مراجعة: <b className="text-primary-container">{rq ? formatQuarters(rq) : d.reviewPages ? `${d.reviewPages} (غير محفوظ)` : '—'}</b></span>
                        </span>
                      </span>
                      <span className="flex flex-col items-end gap-1">
                        {isDone(s) ? (
                          <span className="inline-flex items-center gap-1 text-xs font-bold text-ok-fg">{Icon.check('h-4 w-4')} مسجَّل</span>
                        ) : (
                          <span className="inline-flex items-center gap-1 text-xs font-bold text-warn-fg">{Icon.clock('h-4 w-4')} بالانتظار</span>
                        )}
                        {needsFollow(s) ? <Badge tone="red">متابعة</Badge> : null}
                      </span>
                    </button>
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="p-10 text-center text-sm text-ink-muted">لا طلاب مطابقون.</p>
          )}
          <div className="border-t border-line-soft bg-navy-50/60 px-4 py-2.5 text-xs text-ink-muted">
            عرض <b className="text-primary-container">{visible.length}</b> من {students.length} طالباً
          </div>
        </section>

        <aside ref={drawerRef} className="rounded-2xl border border-line bg-white p-5 shadow-card lg:sticky lg:top-20 lg:max-h-[calc(100vh-6rem)] lg:overflow-y-auto lg:overscroll-contain">
          {current && isCourse ? (
            <div className="space-y-4">
              <div className="flex items-center gap-3 border-b border-line-soft pb-4">
                <span className="ui-avatar flex h-12 w-12 items-center justify-center rounded-2xl bg-navy-gradient text-xl font-extrabold text-gold-300" aria-hidden="true">
                  {current.name.trim().charAt(0)}
                </span>
                <h2 className="min-w-0 truncate text-lg font-extrabold text-primary-container">{current.name}</h2>
              </div>
              <CourseAttendance key={current.student_id} circleId={circleId} date={date} student={current} disabled={disabled} />
            </div>
          ) : current && isProgramWork(current) ? (
            <StudentWork key={current.student_id} circleId={circleId} date={date} student={current} canConfirmJuz={canConfirmJuz} disabled={disabled} />
          ) : current ? (
            <>
            {canConfirmJuz && current.progress?.juz_completion_pending ? (
              <JuzConfirm studentId={current.student_id} excess={(current.progress.quarters_in_current_juz ?? 0) - (current.progress.juz_limit_quarters ?? 80)} />
            ) : null}
            <Drawer
              key={current.student_id}
              circleId={circleId}
              date={date}
              disabled={disabled}
              student={current}
              draft={draftOf(current.student_id)}
              history={history[current.student_id] ?? []}
              startHint={lastEnd(current.student_id) == null ? starts[current.student_id] : undefined}
              onDraft={(p) => setDraft(current.student_id, p)}
              onFlash={flash}
              onSaved={(go, juz) => {
                setDrafts((d) => {
                  const rest = { ...d };
                  delete rest[current.student_id];
                  return rest;
                });
                flash(juz && juz > (current.progress?.current_juz ?? 1) ? `حُفظ تسجيل ${current.name} — أتمّ الجزء ${juz - 1} وانتقل إلى الجزء ${juz}` : `حُفظ تسجيل ${current.name}`);
                const n = go ? nextOf(current.student_id) : null;
                if (n) setSelected(n);
              }}
            />
            </>
          ) : (
            <p className="text-sm text-ink-muted">اختر طالباً لتسجيل أدائه.</p>
          )}
          {current ? <GuardianSummaryBox studentId={current.student_id} date={date} gw={gw} disabled={disabled} /> : null}
        </aside>
      </div>

      <div role="status" aria-live="polite" className={`fixed bottom-6 start-6 z-50 flex items-center gap-3 rounded-xl bg-primary px-5 py-3 text-sm font-bold text-white shadow-lift transition-all duration-300 ${toast ? 'translate-y-0 opacity-100' : 'pointer-events-none translate-y-20 opacity-0'}`}>
        <span className="text-gold-300">{Icon.check('h-5 w-5')}</span>
        {toast}
      </div>
    </div>
  );
}

function Drawer({
  circleId,
  date,
  disabled,
  student,
  draft,
  history,
  startHint,
  onDraft,
  onSaved,
  onFlash,
}: {
  circleId: string;
  date: string;
  disabled: boolean;
  student: DayStudent;
  draft: Draft;
  history: HistoryItem[];
  /** اقتراح البداية من آخر تقرير سابق (حين لا حفظ مسجَّل بالآيات) */
  startHint?: { after: string; label: string };
  onDraft: (p: Partial<Draft>) => void;
  onSaved: (goNext: boolean, juz: number | null) => void;
  onFlash: (m: string) => void;
}) {
  const [view, setView] = useState<'form' | 'log'>('form');
  const [localError, setLocalError] = useState<string | null>(null);
  const { busy, error, ready, run } = useAction();
  const attend = useAction();
  const p = student.progress;
  const off = student.attendance?.status === 'absent';
  const hasNew = student.work.some((w) => w.kind === 'new_memorization');
  const hasRev = student.work.some((w) => w.kind === 'review');
  // «لم يحفظ / لم يراجع» (D185): يُحفظ فوراً مع الحضور، ويقفل الموضع والمقدار لذلك القسم
  const missed = student.attendance?.missed ?? [];
  const missNew = missed.includes('new_memorization');
  const missRev = missed.includes('review');
  function toggleMissed(k: 'new_memorization' | 'review') {
    const next = missed.includes(k) ? missed.filter((x) => x !== k) : [...missed, k];
    void attend.run(
      () => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: student.student_id, status: 'present', missed: next }] }),
      { onOk: () => onFlash(`${student.name}: ${next.includes(k) ? (k === 'review' ? 'لم يراجع' : 'لم يحفظ') : 'أُلغي ' + (k === 'review' ? '«لم يراجع»' : '«لم يحفظ»')}`) },
    );
  }
  const missBtn = (k: 'new_memorization' | 'review', on: boolean) => (
    <button
      type="button"
      aria-pressed={on}
      disabled={attend.busy || !attend.ready || disabled}
      onClick={() => toggleMissed(k)}
      className={`ms-auto rounded-lg border-[1.5px] px-2.5 py-1 text-xs font-bold transition disabled:opacity-60 ${on ? 'border-bad-bd bg-bad-bg text-bad-fg' : 'border-line bg-white text-ink-muted hover:bg-navy-50'}`}
    >
      {k === 'review' ? 'لم يراجع' : 'لم يحفظ'}
    </button>
  );
  const pct = p ? Math.min(100, Math.round((p.quarters_in_current_juz / p.juz_limit_quarters) * 100)) : 0;

  // عند اكتمال النطاق يُقترح عدد الصفحات من الآيات (ما لم يكتبه المعلم بنفسه)
  function onPos(which: 'new' | 'rev', v: PosInput) {
    const [posKey, pagesKey, autoKey] = which === 'new' ? (['newPos', 'newPages', 'autoNew'] as const) : (['revPos', 'reviewPages', 'autoRev'] as const);
    const patch: Partial<Draft> = { [posKey]: v };
    const r = parsePos(v);
    if (!('error' in r)) {
      const q = suggestQuarters(r.start, r.end);
      const cur = draft[pagesKey];
      if (q !== null && (cur.trim() === '' || cur === draft[autoKey])) {
        patch[pagesKey] = String(q / 4);
        patch[autoKey] = String(q / 4);
      }
    }
    onDraft(patch);
  }

  function save(goNext: boolean) {
    setLocalError(null);
    const parts: { kind: string; quarters: number; start: number | null; end: number | null }[] = [];
    for (const [kind, raw, pos] of [['new_memorization', draft.newPages, draft.newPos], ['review', draft.reviewPages, draft.revPos]] as const) {
      if ((kind === 'new_memorization' && hasNew) || (kind === 'review' && hasRev)) continue; // سُجّل اليوم: يُعدَّل لا يُكرَّر
      if ((kind === 'new_memorization' && missNew) || (kind === 'review' && missRev)) continue; // «لم يحفظ / لم يراجع»
      // الحفظ الجديد يُرصد حين تُدخل آية النهاية أو الصفحات؛ مجرد الآية المقترحة للبداية لا تُعدّ إدخالاً
      const touched = raw.trim() !== '' || pos.to.trim() !== '';
      if (!touched) continue;
      const q = pagesToQuarters(raw);
      if (q === null) return setLocalError(raw.trim() ? 'المقدار رقم موجب، الكسور مقبولة (0.25 أو 0.5 أو 1 أو 2.75)' : 'أدخل عدد الصفحات');
      let start: number | null = null;
      let end: number | null = null;
      if (kind === 'new_memorization' || !isEmptyPos(pos)) {
        const r = parsePos(pos);
        if ('error' in r) return setLocalError(`${kind === 'new_memorization' ? 'الحفظ الجديد' : 'المراجعة'}: ${r.error}`);
        start = r.start;
        end = r.end;
      }
      parts.push({ kind, quarters: q, start, end });
    }
    // كلاهما مسجَّل أو «لم يحفظ/لم يراجع»: لا شيء يُحفظ، ويُنتقل للتالي
    if (!parts.length && !draft.note.trim() && (hasNew || missNew) && (hasRev || missRev)) return onSaved(goNext, null);
    if (!parts.length && !draft.note.trim()) return setLocalError('أدخل مقدار الحفظ أو المراجعة أولاً');
    // لا حد للمقدار (D161 ق-3)، لكن 20 صفحة فأكثر غير معتاد: يؤكده المعلم
    const big = parts.filter((x) => x.quarters >= 80);
    if (big.length && !window.confirm(`المقدار ${big.map((x) => formatQuarters(x.quarters)).join(' و')} (20 صفحة فأكثر). هل هو صحيح؟`)) return;
    if (!parts.length) return setLocalError('الملاحظة تُسجَّل مع حفظ أو مراجعة');
    let juz: number | null = null;
    void run(
      async (): Promise<Result<null>> => {
        for (const part of parts) {
          const r = await rpc('create_work', {
            p_student: student.student_id,
            p_circle: circleId,
            p_kind: part.kind,
            p_quarters: part.quarters,
            p_start_idx: part.start,
            p_end_idx: part.end,
            p_work_date: date,
            p_note: draft.note.trim() || null,
            p_fulfills: null,
            p_client_op_id: crypto.randomUUID(),
          });
          if (!r.ok) return r;
          juz = (r.data as { progress?: { current_juz?: number } } | null)?.progress?.current_juz ?? juz;
        }
        return { ok: true, data: null };
      },
      { onOk: () => onSaved(goNext, juz) },
    );
  }

  const chips = (field: 'newPages' | 'reviewPages') => (
    <div className="mt-1.5 flex flex-wrap gap-1.5">
      {QUICK.map((q) => (
        <button key={q} type="button" onClick={() => onDraft({ [field]: String(q) })} className={`h-10 rounded-xl border-[1.5px] px-3.5 text-sm font-bold tabular-nums transition ${draft[field] === String(q) ? 'border-gold bg-gold-50 text-primary-container' : 'border-line text-ink-muted hover:bg-navy-50'}`}>
          {formatQuarters(q * 4)}
        </button>
      ))}
    </div>
  );

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3 border-b border-line-soft pb-4">
        <span className="flex h-12 w-12 items-center justify-center rounded-2xl ui-avatar bg-navy-gradient text-xl font-extrabold text-gold-300" aria-hidden="true">
          {student.name.trim().charAt(0)}
        </span>
        <div className="min-w-0">
          <h2 className="truncate text-lg font-extrabold text-primary-container">{student.name}</h2>
          <div className="mt-1 flex items-center gap-2 text-xs text-ink-muted">
            <span className="tabular-nums">الجزء {p?.current_juz ?? 1}</span>
            <span className="h-1.5 w-20 overflow-hidden rounded-full bg-navy-50">
              <span className="block h-full rounded-full bg-gold-gradient" style={{ width: `${pct}%` }} />
            </span>
            <span className="tabular-nums">{pct}%</span>
          </div>
        </div>
      </div>

      <div className="flex rounded-xl bg-navy-50 p-1" role="tablist">
        {([['form', 'تسجيل اليوم'], ['log', `السجل السابق (${history.length})`]] as const).map(([k, label]) => (
          <button key={k} type="button" role="tab" aria-selected={view === k} onClick={() => setView(k)} className={`flex-1 rounded-lg py-1.5 text-sm font-bold transition ${view === k ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
            {label}
          </button>
        ))}
      </div>

      <LastInfo work={student.work} history={history} direction={student.progress?.direction} />
      <TodayEntries work={student.work} disabled={disabled} />

      {view === 'form' ? (
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault();
            save(true);
          }}
          noValidate
        >
          <fieldset disabled={disabled}>
            <legend className="mb-1.5 text-xs font-bold text-ink-muted">حضور اليوم</legend>
            <div className="grid grid-cols-2 gap-1.5">
              {(Object.keys(ATTENDANCE_AR) as AttendanceStatus[]).map((s) => {
                const on = student.attendance?.status === s;
                return (
                  <button
                    key={s}
                    type="button"
                    aria-pressed={on}
                    disabled={attend.busy || !attend.ready}
                    onClick={() => attend.run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: student.student_id, status: s }] }), { onOk: () => onFlash(`سُجّل حضور ${student.name}: ${ATTENDANCE_AR[s]}`) })}
                    className={`flex h-11 items-center justify-center gap-1 rounded-xl border-[1.5px] text-sm font-bold transition ${on ? ATT_ON[s] : 'border-line text-ink-muted hover:bg-navy-50'}`}
                  >
                    <span className={`h-2 w-2 rounded-full ${ATT_DOT[s]}`} />
                    {ATTENDANCE_AR[s]}
                  </button>
                );
              })}
            </div>
            {attend.error ? <p role="alert" className="mt-1 text-xs text-bad-fg">{attend.error}</p> : null}
          </fieldset>

          {off ? (
            <div className="space-y-3">
              <div className="rounded-xl border border-warn-bd bg-warn-bg p-3 text-sm text-warn-fg">
                الطالب غائب: لا يُسجَّل له حفظ ولا مراجعة، ويكفي تسجيل غيابه. لتسجيل أداء له غيّر حالته إلى حاضر.
              </div>
              {student.work.length ? <p className="text-xs text-bad-fg">يوجد أداء مسجَّل لهذا اليوم؛ ألغِه من شاشة الحلقة التفصيلية إن كان خطأ.</p> : null}
            </div>
          ) : (
          <>
          {hasNew ? null : (
          <div className="rounded-xl bg-navy-50/70 p-3">
            <div className="flex items-center gap-1.5 text-sm font-bold text-primary-container">{Icon.book('h-4 w-4 text-gold-600')} الحفظ الجديد {missBtn('new_memorization', missNew)}</div>
            {missNew ? (
              <p className="mt-2 text-xs font-bold text-bad-fg">لم يحفظ اليوم: لا موضع ولا مقدار. ألغِ «لم يحفظ» لتسجيل حفظه.</p>
            ) : (
            <>
            {startHint ? <p className="mt-1 text-xs text-ink-muted">البداية مقترحة من سجله السابق ({startHint.after}): <b className="text-navy">{startHint.label}</b>. غيّرها إن شئت.</p> : null}
            <PosFields idp="n" value={draft.newPos} disabled={disabled} onChange={(v) => onPos('new', v)} direction={student.progress?.direction} />
            <label htmlFor="d-new" className="mt-3 block text-xs font-bold text-ink-muted">عدد الصفحات <span className="font-normal">(مثل 0.5 أو 1)</span></label>
            <input id="d-new" value={draft.newPages} onChange={(e) => onDraft({ newPages: e.target.value, autoNew: '' })} inputMode="decimal" dir="ltr" disabled={disabled} className={`${inputCls} mt-1.5 w-full`} />
            {draft.autoNew && draft.newPages === draft.autoNew ? <p className="mt-1 text-xs text-ink-muted">مقترح من الآيات؛ عدّله إن لزم.</p> : null}
            {chips('newPages')}
            </>
            )}
          </div>
          )}

          {hasRev ? null : (
          <div className="rounded-xl bg-navy-50/70 p-3">
            <div className="flex items-center gap-1.5 text-sm font-bold text-primary-container">
              {Icon.chart('h-4 w-4 text-gold-600')} المراجعة <span className="text-xs font-normal text-ink-muted">(السورة والآيات اختيارية)</span> {missBtn('review', missRev)}
            </div>
            {missRev ? (
              <p className="mt-2 text-xs font-bold text-bad-fg">لم يراجع اليوم: لا موضع ولا مقدار. ألغِ «لم يراجع» لتسجيل مراجعته.</p>
            ) : (
            <>
            <PosFields idp="r" value={draft.revPos} disabled={disabled} onChange={(v) => onPos('rev', v)} direction={student.progress?.direction} />
            <label htmlFor="d-rev" className="mt-3 block text-xs font-bold text-ink-muted">عدد الصفحات <span className="font-normal">(مثل 2)</span></label>
            <input id="d-rev" value={draft.reviewPages} onChange={(e) => onDraft({ reviewPages: e.target.value, autoRev: '' })} inputMode="decimal" dir="ltr" disabled={disabled} className={`${inputCls} mt-1.5 w-full`} />
            {draft.autoRev && draft.reviewPages === draft.autoRev ? <p className="mt-1 text-xs text-ink-muted">مقترح من الآيات؛ عدّله إن لزم.</p> : null}
            {chips('reviewPages')}
            </>
            )}
          </div>
          )}

          {hasNew && hasRev ? (
            <p className="rounded-xl bg-ok-bg p-3 text-xs font-bold text-ok-fg">سُجّل الحفظ الجديد والمراجعة لهذا اليوم. للتغيير استعمل «تعديل» أو «إلغاء» أعلاه.</p>
          ) : (
          <div>
            <label htmlFor="d-note" className="mb-1 block text-xs font-bold text-ink-muted">ملاحظة المعلم (اختيارية)</label>
            <textarea id="d-note" rows={2} maxLength={1000} value={draft.note} onChange={(e) => onDraft({ note: e.target.value })} disabled={disabled} className={`${inputCls} h-auto w-full resize-none py-2`} placeholder="تنبيه على التجويد أو الوقف…" />
          </div>
          )}


          {localError ? <p role="alert" className="text-sm text-bad-fg">{localError}</p> : null}
          {error ? <p role="alert" className="text-sm text-bad-fg">{error}</p> : null}

          <div className={`flex gap-2 ${hasNew && hasRev ? 'hidden' : ''}`}>
            <button type="submit" disabled={busy || !ready || disabled} className="inline-flex h-11 flex-1 items-center justify-center gap-1.5 rounded-xl bg-gold-gradient text-sm font-bold text-navy-900 shadow-card disabled:opacity-60">
              {Icon.check('h-5 w-5')} {busy ? 'جارٍ الحفظ…' : 'حفظ والانتقال للطالب التالي'}
            </button>
            <button type="button" disabled={busy || !ready || disabled} onClick={() => save(false)} className="inline-flex h-11 items-center gap-1.5 rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container hover:bg-navy-50 disabled:opacity-60">
              حفظ فقط
            </button>
          </div>
          </>
          )}
        </form>
      ) : history.length ? (
        <ul className="max-h-[28rem] space-y-2 overflow-y-auto">
          {history.map((h, i) => (
            <li key={i} className="rounded-xl bg-navy-50/70 p-3 text-sm">
              <div className="flex items-center justify-between">
                <span className="font-bold tabular-nums text-primary-container">{h.date}</span>
                <Badge tone={h.kind === 'new_memorization' ? 'gold' : h.kind === 'review' ? 'navy' : 'green'}>{KIND_AR[h.kind]}</Badge>
              </div>
              <div className="mt-1 text-ink">
                {formatQuarters(h.quarters)}
                {formatRange(h.start, h.end) ? <span className="text-ink-muted"> · {formatRange(h.start, h.end)}</span> : null}
              </div>
              {h.note ? <div className="mt-0.5 text-xs text-ink-muted">{h.note}</div> : null}
            </li>
          ))}
        </ul>
      ) : (
        <p className="py-8 text-center text-sm text-ink-muted">لا سجل سابق لهذا الطالب.</p>
      )}
    </div>
  );
}

// الموضع (D161، بطلب المالك): سطر واحد «السورة · من الآية · إلى الآية». وحين يمتد إلى سورة أخرى تُعطَّل «إلى الآية» الأولى
// (يحفظ حتى آخر سورته)، وتظهر سورة النهاية تلقائياً بحسب اتجاه الطالب (التالية «تنازلي»، والسابقة «تصاعدي») مع آية النهاية،
// و«×» يلغي الامتداد ويعيد تفعيل آية النهاية الأولى. والتسجيل التالي يبدأ بعد آية النهاية المسجلة.
function PosFields({ idp, value, onChange, disabled, direction }: { idp: string; value: PosInput; onChange: (v: PosInput) => void; disabled: boolean; direction?: string | null }) {
  const multi = !!value.endSurah;
  const set = (patch: Partial<PosInput>) => onChange({ ...value, ...patch });
  const cur = SURAHS[Number(value.surah) - 1];
  const endCur = multi ? SURAHS[Number(value.endSurah) - 1] : undefined;
  const label = 'mb-1 block text-xs font-bold text-ink-muted';
  const adjacent = cur ? (direction === 'desc' ? (cur.number === 1 ? 114 : cur.number - 1) : cur.number === 114 ? 1 : cur.number + 1) : null;
  return (
    <div className="mt-2 space-y-2">
      <div>
        <label htmlFor={`${idp}-s`} className={label}>السورة</label>
        <select id={`${idp}-s`} value={value.surah} disabled={disabled} onChange={(e) => set({ surah: e.target.value, endSurah: '' })} className={`${inputCls} w-full`}>
          <option value="">اختر السورة</option>
          {SURAHS.map((s) => (
            <option key={s.number} value={s.number}>
              {s.number}. {s.name} ({s.count})
            </option>
          ))}
        </select>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <div>
          <label htmlFor={`${idp}-f`} className={label}>من الآية</label>
          <input id={`${idp}-f`} value={value.from} disabled={disabled} onChange={(e) => set({ from: e.target.value })} inputMode="numeric" dir="ltr" className={`${inputCls} w-full`} />
        </div>
        <div>
          <label htmlFor={`${idp}-t`} className={label}>
            إلى الآية{cur ? <span className="font-normal"> · آخرها {cur.count}</span> : null}
          </label>
          {multi ? (
            // يمتد إلى سورة أخرى: يحفظ حتى آخر سورة البداية
            <input id={`${idp}-t`} value={cur ? String(cur.count) : ''} disabled readOnly dir="ltr" className={`${inputCls} w-full bg-paper text-ink-muted`} />
          ) : (
            <input id={`${idp}-t`} value={value.to} disabled={disabled} onChange={(e) => set({ to: e.target.value })} inputMode="numeric" dir="ltr" className={`${inputCls} w-full`} />
          )}
        </div>
      </div>
      {multi ? (
        <div className="rounded-xl border border-gold/50 bg-gold-soft/50 p-2">
          <div className="grid grid-cols-[1fr_6rem_auto] items-end gap-2">
            <div>
              <label htmlFor={`${idp}-e`} className={label}>تمتد إلى سورة</label>
              <select id={`${idp}-e`} value={value.endSurah} disabled={disabled} onChange={(e) => set({ endSurah: e.target.value })} className={`${inputCls} w-full`}>
                {SURAHS.filter((s) => s.number !== Number(value.surah || 0)).map((s) => (
                  <option key={s.number} value={s.number}>
                    {s.number}. {s.name} ({s.count})
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label htmlFor={`${idp}-et`} className={label}>آية النهاية{endCur ? <span className="font-normal"> · {endCur.count}</span> : null}</label>
              <input id={`${idp}-et`} value={value.to} disabled={disabled} onChange={(e) => set({ to: e.target.value })} inputMode="numeric" dir="ltr" className={`${inputCls} w-full`} />
            </div>
            <button
              type="button"
              disabled={disabled}
              onClick={() => set({ endSurah: '', to: '' })}
              aria-label="إلغاء الامتداد"
              title="إلغاء الامتداد"
              className="mb-1 grid h-9 w-9 place-items-center rounded-lg border border-line bg-white text-lg font-bold text-bad-fg hover:bg-bad-bg"
            >
              ×
            </button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3 text-xs">
          {cur ? (
            <button type="button" disabled={disabled} onClick={() => set({ to: String(cur.count) })} className="font-bold text-primary-container hover:underline">
              حتى نهاية السورة ({cur.count})
            </button>
          ) : null}
          {adjacent ? (
            <button type="button" disabled={disabled} onClick={() => set({ endSurah: String(adjacent), to: '' })} className="text-ink-muted hover:underline">
              يمتد إلى سورة أخرى
            </button>
          ) : null}
        </div>
      )}
    </div>
  );
}

// ---------------------------------------------------------------- آخر ما حفظه الطالب وما سُجّل اليوم (عرض وتعديل وإلغاء)
const toPosInput = (start: number | null, end: number | null): PosInput => {
  const a = start == null ? null : positionOf(start);
  const b = end == null ? null : positionOf(end);
  if (!a || !b) return EMPTY_POS;
  return { surah: String(a.surah.number), from: String(a.ayah), to: String(b.ayah), endSurah: b.surah.number !== a.surah.number ? String(b.surah.number) : '' };
};

function LastInfo({ work, history, direction }: { work: DayStudent['work']; history: HistoryItem[]; direction?: string | null }) {
  type E = { date: string; start: number | null; end: number | null; quarters: number };
  const pick = (kind: 'new_memorization' | 'review'): E | null => {
    const today = work.filter((w) => w.kind === kind && w.start_idx != null).map((w) => ({ date: 'اليوم', start: w.start_idx, end: w.end_idx, quarters: w.quarters }));
    if (today.length) return today[today.length - 1]!;
    const h = history.find((x) => x.kind === kind && x.start != null);
    return h ? { date: h.date, start: h.start, end: h.end, quarters: h.quarters } : null;
  };
  const lastNew = pick('new_memorization');
  const lastRev = pick('review');
  const nextIdx = lastNew?.end != null ? nextAyahIdx(lastNew.end, direction) : null;
  const next = nextIdx != null ? positionOf(nextIdx) : null;
  const nextText = next ? `${next.surah.name} ${next.ayah}` : null;
  if (!lastNew && !lastRev) return <p className="rounded-xl bg-navy-50/60 p-3 text-xs text-ink-muted">لا حفظ ولا مراجعة مسجَّلان سابقاً بموضع.</p>;
  return (
    <div className="space-y-1 rounded-xl border border-line bg-navy-50/50 p-3 text-xs">
      <div className="font-bold text-primary-container">آخر ما سُجّل للطالب</div>
      {lastNew ? (
        <div>
          الحفظ: <b>{formatRange(lastNew.start, lastNew.end)}</b> <span className="text-ink-muted">({formatQuarters(lastNew.quarters)} · {lastNew.date})</span>
        </div>
      ) : null}
      {lastRev ? (
        <div>
          المراجعة: <b>{formatRange(lastRev.start, lastRev.end)}</b> <span className="text-ink-muted">({formatQuarters(lastRev.quarters)} · {lastRev.date})</span>
        </div>
      ) : null}
      {nextText ? (
        <div className="text-ok-fg">
          الحفظ التالي يبدأ من: <b>{nextText}</b>
        </div>
      ) : null}
    </div>
  );
}

function TodayEntries({ work, disabled }: { work: DayStudent['work']; disabled: boolean }) {
  if (!work.length) return null;
  return (
    <div className="space-y-2 rounded-xl border border-ok-bd bg-ok-bg p-3">
      <div className="text-xs font-bold text-ok-fg">ما سُجّل اليوم ({work.length})</div>
      <ul className="space-y-2">
        {work.map((w) => (
          <EntryRow key={w.id} w={w} disabled={disabled} />
        ))}
      </ul>
    </div>
  );
}

function EntryRow({ w, disabled }: { w: DayStudent['work'][number]; disabled: boolean }) {
  const [mode, setMode] = useState<'view' | 'edit' | 'void'>('view');
  const { busy, error, ready, run } = useAction();
  const [pos, setPos] = useState<PosInput>(toPosInput(w.start_idx, w.end_idx));
  const [pages, setPages] = useState(String(w.quarters / 4));
  const [note, setNote] = useState(w.note ?? '');
  const [reason, setReason] = useState('');
  const [localError, setLocalError] = useState<string | null>(null);
  const range = formatRange(w.start_idx, w.end_idx);

  async function onEdit() {
    setLocalError(null);
    const q = pagesToQuarters(pages);
    if (q === null) return setLocalError('المقدار رقم موجب، الكسور مقبولة');
    let start: number | null = null;
    let end: number | null = null;
    const clear = isEmptyPos(pos);
    if (!clear) {
      const r = parsePos(pos);
      if ('error' in r) return setLocalError(r.error);
      start = r.start;
      end = r.end;
    } else if (w.kind === 'new_memorization') return setLocalError('الحفظ الجديد يتطلب السورة والآيات');
    await run(() => rpc('update_work', { p_work: w.id, p_expected_version: w.version, p_quarters: q, p_start_idx: start, p_end_idx: end, p_clear_position: clear && w.start_idx != null, p_note: note }), { onOk: () => setMode('view') });
  }

  return (
    <li className="rounded-lg bg-white/80 p-2.5 text-sm">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <span className="font-extrabold text-primary-container">{KIND_AR[w.kind]}</span>
          <span className="ms-2 tabular-nums">{formatQuarters(w.quarters)}</span>
          {range ? <span className="ms-2 font-bold">{range}</span> : null}
          {w.note ? <div className="text-xs text-ink-muted">{w.note}</div> : null}
        </div>
        {mode === 'view' && !disabled ? (
          <span className="flex gap-1.5">
            <button type="button" className={btnGhost} onClick={() => setMode('edit')}>
              تعديل
            </button>
            <button type="button" className={btnGhost} onClick={() => setMode('void')}>
              إلغاء
            </button>
          </span>
        ) : null}
      </div>
      {mode === 'edit' ? (
        <div className="mt-2 space-y-2 border-t border-line-soft pt-2">
          <PosFields idp={`e-${w.id}`} value={pos} disabled={false} onChange={setPos} />
          <div>
            <label htmlFor={`ep-${w.id}`} className="mb-1 block text-xs font-bold text-ink-muted">عدد الصفحات</label>
            <input id={`ep-${w.id}`} value={pages} onChange={(e) => setPages(e.target.value)} inputMode="decimal" dir="ltr" className={`${inputCls} w-full`} />
          </div>
          <div>
            <label htmlFor={`en-${w.id}`} className="mb-1 block text-xs font-bold text-ink-muted">ملاحظة</label>
            <input id={`en-${w.id}`} value={note} onChange={(e) => setNote(e.target.value)} maxLength={1000} className={`${inputCls} w-full`} />
          </div>
          <div className="flex gap-2">
            <button type="button" className="inline-flex h-10 items-center rounded-xl bg-gold-gradient px-4 text-sm font-bold text-navy-900" disabled={busy || !ready} onClick={onEdit}>
              {busy ? '…' : 'حفظ التعديل'}
            </button>
            <button type="button" className={btnGhost} onClick={() => setMode('view')}>
              تراجع
            </button>
          </div>
        </div>
      ) : null}
      {mode === 'void' ? (
        <div className="mt-2 space-y-2 border-t border-line-soft pt-2">
          <label htmlFor={`ev-${w.id}`} className="block text-xs font-bold text-ink-muted">سبب الإلغاء (يُسجَّل)</label>
          <input id={`ev-${w.id}`} value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} className={`${inputCls} w-full`} />
          <div className="flex gap-2">
            <button type="button" className="rounded-xl border border-bad-bd bg-white px-4 py-2 text-sm font-bold text-bad-fg hover:bg-bad-bg disabled:opacity-60" disabled={busy || !ready || reason.trim().length < 3} onClick={() => run(() => rpc('void_work', { p_work: w.id, p_reason: reason, p_expected_version: w.version }), { onOk: () => setMode('view') })}>
              {busy ? '…' : 'تأكيد الإلغاء'}
            </button>
            <button type="button" className={btnGhost} onClick={() => setMode('view')}>
              تراجع
            </button>
          </div>
        </div>
      ) : null}
      {localError ? <p role="alert" className="mt-1 text-xs text-bad-fg">{localError}</p> : null}
      {error ? <p role="alert" className="mt-1 text-xs text-bad-fg">{error}</p> : null}
    </li>
  );
}
