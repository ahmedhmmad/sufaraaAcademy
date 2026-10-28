'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { Icon } from '@/components/icons';
import { Badge, inputCls } from '@/components/ui';
import { rpc, type Result } from '@/lib/client-api';
import { formatQuarters, pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';
import { ATTENDANCE_AR, type AttendanceStatus, type DayStudent } from '../circles/[id]/day/StudentWork';

export interface HistoryItem {
  date: string;
  kind: 'new_memorization' | 'review' | 'new_assignment';
  quarters: number;
  note: string | null;
}
interface Draft {
  newPages: string;
  reviewPages: string;
  note: string;
}
const EMPTY: Draft = { newPages: '', reviewPages: '', note: '' };
const QUICK = [0.25, 0.5, 1, 2];
type Tab = 'all' | 'done' | 'pending' | 'follow';

const ATT_ON: Record<AttendanceStatus, string> = {
  present: 'border-ok-bd bg-ok-bg text-ok-fg',
  late: 'border-warn-bd bg-warn-bg text-warn-fg',
  absent: 'border-bad-bd bg-bad-bg text-bad-fg',
  excused: 'border-info-bd bg-info-bg text-info-fg',
};
const ATT_DOT: Record<AttendanceStatus, string> = { present: 'bg-ok-fg', late: 'bg-warn-fg', absent: 'bg-bad-fg', excused: 'bg-info-fg' };
const KIND_AR = { new_memorization: 'حفظ جديد', review: 'مراجعة', new_assignment: 'واجب' } as const;
const sum = (s: DayStudent, kind: string) => s.work.filter((w) => w.kind === kind).reduce((n, w) => n + w.quarters, 0);

export function TeacherBoard({ circleId, date, disabled, students, history }: { circleId: string; date: string; disabled: boolean; students: DayStudent[]; history: Record<string, HistoryItem[]> }) {
  const [query, setQuery] = useState('');
  const [tab, setTab] = useState<Tab>('all');
  const [selected, setSelected] = useState<string | null>(students[0]?.student_id ?? null);
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [toast, setToast] = useState<string | null>(null);
  const drawerRef = useRef<HTMLElement>(null);

  const isDone = (s: DayStudent) => s.work.some((w) => w.kind !== 'new_assignment');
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
    return students.filter((s) => (!q || s.name.includes(q)) && (tab === 'all' || (tab === 'done' ? isDone(s) : tab === 'pending' ? !isDone(s) : needsFollow(s))));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [students, query, tab]);

  const current = students.find((s) => s.student_id === selected) ?? null;
  const draftOf = (id: string) => drafts[id] ?? EMPTY;
  const setDraft = (id: string, patch: Partial<Draft>) => setDrafts((d) => ({ ...d, [id]: { ...(d[id] ?? EMPTY), ...patch } }));
  const flash = (m: string) => {
    setToast(m);
    setTimeout(() => setToast(null), 3000);
  };
  const open = (id: string) => {
    setSelected(id);
    if (window.innerWidth < 1024) drawerRef.current?.scrollIntoView({ behavior: 'smooth', block: 'start' });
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
      <section className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        {[
          ['طلاب الحلقة', counts.all, 'text-primary-container', 'students'],
          ['تم تسجيل أدائهم', counts.done, 'text-ok-fg', 'check'],
          ['لم يُسجَّل بعد', counts.pending, 'text-warn-fg', 'clock'],
          ['يحتاج متابعة', counts.follow, 'text-bad-fg', 'alert'],
        ].map(([label, n, cls, icon]) => (
          <div key={label as string} className="flex items-center justify-between rounded-2xl border border-line bg-white p-4 shadow-card">
            <div>
              <div className="text-xs font-bold text-ink-muted">{label}</div>
              <div className={`mt-0.5 text-3xl font-extrabold tabular-nums ${cls}`}>{n}</div>
            </div>
            <span className={`flex h-11 w-11 items-center justify-center rounded-xl bg-navy-50 ${cls}`}>{Icon[icon as 'students']('h-5 w-5')}</span>
          </div>
        ))}
      </section>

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
                      <span className="flex h-11 w-11 items-center justify-center rounded-xl bg-navy-gradient text-lg font-extrabold text-gold-300" aria-hidden="true">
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
                        <span className="mt-1 flex flex-wrap gap-x-4 gap-y-0.5 text-xs text-ink-muted">
                          <span className="tabular-nums">الجزء {s.progress?.current_juz ?? 1}</span>
                          <span>حفظ: <b className="text-primary-container">{nq ? formatQuarters(nq) : d.newPages ? `${d.newPages} (غير محفوظ)` : '—'}</b></span>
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

        <aside ref={drawerRef} className="rounded-2xl border border-line bg-white p-5 shadow-card lg:sticky lg:top-20">
          {current ? (
            <Drawer
              key={current.student_id}
              circleId={circleId}
              date={date}
              disabled={disabled}
              student={current}
              draft={draftOf(current.student_id)}
              history={history[current.student_id] ?? []}
              onDraft={(p) => setDraft(current.student_id, p)}
              onSaved={(go) => {
                setDrafts((d) => ({ ...d, [current.student_id]: EMPTY }));
                flash(`حُفظ تسجيل ${current.name}`);
                const n = go ? nextOf(current.student_id) : null;
                if (n) setSelected(n);
              }}
            />
          ) : (
            <p className="text-sm text-ink-muted">اختر طالباً لتسجيل أدائه.</p>
          )}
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
  onDraft,
  onSaved,
}: {
  circleId: string;
  date: string;
  disabled: boolean;
  student: DayStudent;
  draft: Draft;
  history: HistoryItem[];
  onDraft: (p: Partial<Draft>) => void;
  onSaved: (goNext: boolean) => void;
}) {
  const [view, setView] = useState<'form' | 'log'>('form');
  const [localError, setLocalError] = useState<string | null>(null);
  const { busy, error, ready, run } = useAction();
  const attend = useAction();
  const p = student.progress;
  const pct = p ? Math.min(100, Math.round((p.quarters_in_current_juz / p.juz_limit_quarters) * 100)) : 0;
  const newRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    newRef.current?.focus();
  }, []);

  function save(goNext: boolean) {
    setLocalError(null);
    const parts: { kind: string; quarters: number }[] = [];
    for (const [kind, raw] of [['new_memorization', draft.newPages], ['review', draft.reviewPages]] as const) {
      if (!raw.trim()) continue;
      const q = pagesToQuarters(raw);
      if (q === null) return setLocalError('المقدار بمضاعفات ربع الصفحة (0.25 أو 0.5 أو 1 أو 2.75)');
      parts.push({ kind, quarters: q });
    }
    if (!parts.length && !draft.note.trim()) return setLocalError('أدخل مقدار الحفظ أو المراجعة أولاً');
    if (!parts.length) return setLocalError('الملاحظة تُسجَّل مع حفظ أو مراجعة');
    void run(
      async (): Promise<Result<null>> => {
        for (const part of parts) {
          const r = await rpc('create_work', {
            p_student: student.student_id,
            p_circle: circleId,
            p_kind: part.kind,
            p_quarters: part.quarters,
            p_work_date: date,
            p_note: draft.note.trim() || null,
            p_fulfills: null,
            p_client_op_id: crypto.randomUUID(),
          });
          if (!r.ok) return r;
        }
        return { ok: true, data: null };
      },
      { onOk: () => onSaved(goNext) },
    );
  }

  const chips = (field: 'newPages' | 'reviewPages') => (
    <div className="mt-1.5 flex flex-wrap gap-1.5">
      {QUICK.map((q) => (
        <button key={q} type="button" onClick={() => onDraft({ [field]: String(q) })} className={`h-8 rounded-lg border px-2.5 text-xs font-bold tabular-nums transition ${draft[field] === String(q) ? 'border-gold bg-gold-50 text-primary-container' : 'border-line text-ink-muted hover:bg-navy-50'}`}>
          {formatQuarters(q * 4)}
        </button>
      ))}
    </div>
  );

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3 border-b border-line-soft pb-4">
        <span className="flex h-12 w-12 items-center justify-center rounded-2xl bg-navy-gradient text-xl font-extrabold text-gold-300" aria-hidden="true">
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

      {view === 'form' ? (
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault();
            save(false);
          }}
          noValidate
        >
          <fieldset disabled={disabled}>
            <legend className="mb-1.5 text-xs font-bold text-ink-muted">حضور اليوم</legend>
            <div className="grid grid-cols-4 gap-1.5">
              {(Object.keys(ATTENDANCE_AR) as AttendanceStatus[]).map((s) => {
                const on = student.attendance?.status === s;
                return (
                  <button
                    key={s}
                    type="button"
                    aria-pressed={on}
                    disabled={attend.busy || !attend.ready}
                    onClick={() => attend.run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: student.student_id, status: s }] }))}
                    className={`flex items-center justify-center gap-1 rounded-xl border py-2 text-xs font-bold transition ${on ? ATT_ON[s] : 'border-line text-ink-muted hover:bg-navy-50'}`}
                  >
                    <span className={`h-2 w-2 rounded-full ${ATT_DOT[s]}`} />
                    {ATTENDANCE_AR[s]}
                  </button>
                );
              })}
            </div>
            {attend.error ? <p role="alert" className="mt-1 text-xs text-bad-fg">{attend.error}</p> : null}
          </fieldset>

          <div className="rounded-xl bg-navy-50/70 p-3">
            <label htmlFor="d-new" className="flex items-center gap-1.5 text-sm font-bold text-primary-container">
              {Icon.book('h-4 w-4 text-gold-600')} الحفظ الجديد (صفحات)
            </label>
            <input ref={newRef} id="d-new" value={draft.newPages} onChange={(e) => onDraft({ newPages: e.target.value })} inputMode="decimal" dir="ltr" placeholder="0.5" disabled={disabled} className={`${inputCls} mt-1.5 w-full`} />
            {chips('newPages')}
          </div>

          <div className="rounded-xl bg-navy-50/70 p-3">
            <label htmlFor="d-rev" className="flex items-center gap-1.5 text-sm font-bold text-primary-container">
              {Icon.chart('h-4 w-4 text-gold-600')} المراجعة (صفحات)
            </label>
            <input id="d-rev" value={draft.reviewPages} onChange={(e) => onDraft({ reviewPages: e.target.value })} inputMode="decimal" dir="ltr" placeholder="2" disabled={disabled} className={`${inputCls} mt-1.5 w-full`} />
            {chips('reviewPages')}
          </div>

          <div>
            <label htmlFor="d-note" className="mb-1 block text-xs font-bold text-ink-muted">ملاحظة المعلم (اختيارية)</label>
            <textarea id="d-note" rows={2} maxLength={1000} value={draft.note} onChange={(e) => onDraft({ note: e.target.value })} disabled={disabled} className={`${inputCls} h-auto w-full resize-none py-2`} placeholder="تنبيه على التجويد أو الوقف…" />
          </div>

          {student.work.length ? (
            <div className="rounded-xl border border-ok-bd bg-ok-bg p-3 text-xs text-ok-fg">
              <div className="mb-1 font-bold">سُجّل اليوم</div>
              <ul className="space-y-0.5">
                {student.work.map((w) => (
                  <li key={w.id}>
                    {KIND_AR[w.kind]}: {formatQuarters(w.quarters)}
                    {w.note ? ` — ${w.note}` : ''}
                  </li>
                ))}
              </ul>
            </div>
          ) : null}

          {localError ? <p role="alert" className="text-sm text-bad-fg">{localError}</p> : null}
          {error ? <p role="alert" className="text-sm text-bad-fg">{error}</p> : null}

          <div className="flex gap-2">
            <button type="submit" disabled={busy || !ready || disabled} className="inline-flex h-11 flex-1 items-center justify-center gap-1.5 rounded-xl bg-gold-gradient text-sm font-bold text-navy-900 shadow-card disabled:opacity-60">
              {Icon.check('h-5 w-5')} {busy ? 'جارٍ الحفظ…' : 'حفظ التسجيل'}
            </button>
            <button type="button" disabled={busy || !ready || disabled} onClick={() => save(true)} className="inline-flex h-11 items-center gap-1.5 rounded-xl bg-primary px-4 text-sm font-bold text-white hover:bg-primary-container disabled:opacity-60">
              حفظ والتالي {Icon.arrow('h-4 w-4')}
            </button>
          </div>
        </form>
      ) : history.length ? (
        <ul className="max-h-[28rem] space-y-2 overflow-y-auto">
          {history.map((h, i) => (
            <li key={i} className="rounded-xl bg-navy-50/70 p-3 text-sm">
              <div className="flex items-center justify-between">
                <span className="font-bold tabular-nums text-primary-container">{h.date}</span>
                <Badge tone={h.kind === 'new_memorization' ? 'gold' : h.kind === 'review' ? 'navy' : 'green'}>{KIND_AR[h.kind]}</Badge>
              </div>
              <div className="mt-1 text-ink">{formatQuarters(h.quarters)}</div>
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
