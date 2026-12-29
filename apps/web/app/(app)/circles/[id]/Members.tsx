'use client';

import { useRouter } from 'next/navigation';
import { arabicIncludes } from '@/lib/arabic';
import { useHifzPrograms } from '@/lib/use-hifz-programs';
import { useMemo, useState } from 'react';
import { btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { useHydrated } from '@/components/useHydrated';

interface Option {
  id: string;
  name: string;
  hint?: string;
}

function SearchList({ items, selected, onToggle, single, empty }: { items: Option[]; selected: Set<string>; onToggle: (id: string) => void; single?: boolean; empty: string }) {
  return (
    <ul className="max-h-72 divide-y divide-line-soft overflow-y-auto rounded-xl border border-line bg-white" role={single ? 'radiogroup' : 'group'}>
      {items.length ? (
        items.map((o) => {
          const on = selected.has(o.id);
          return (
            <li key={o.id}>
              <label className={`flex cursor-pointer items-center gap-3 px-3 py-2.5 text-sm transition ${on ? 'bg-gold-50' : 'hover:bg-navy-50/60'}`}>
                <input type={single ? 'radio' : 'checkbox'} name={single ? 'pick' : undefined} checked={on} onChange={() => onToggle(o.id)} className="h-4 w-4 accent-gold" />
                <span className="min-w-0 flex-1">
                  <span className="block truncate font-bold text-primary-container">{o.name}</span>
                  {o.hint ? <span className="block truncate text-xs text-ink-muted">{o.hint}</span> : null}
                </span>
              </label>
            </li>
          );
        })
      ) : (
        <li className="px-3 py-6 text-center text-sm text-ink-muted">{empty}</li>
      )}
    </ul>
  );
}

function useFiltered(items: Option[]) {
  const [q, setQ] = useState('');
  const filtered = useMemo(() => {
    const t = q.trim();
    return t ? items.filter((o) => arabicIncludes(o.name, t)) : items;
  }, [items, q]);
  return { q, setQ, filtered };
}

/** تسجيل عدة طلاب دفعة واحدة: بحث، تحديد متعدد، وتقرير بما نجح وما تعذّر. السعة تُراعى هنا وتُفرض في الخادم. */
export function EnrollMany({ circleId, students, capacityLeft, programs = [] }: { circleId: string; students: Option[]; capacityLeft: number | null; programs?: string[] }) {
  // برنامج المسجَّلين (D128): من برامج حلقة التحفيظ النشطة
  const { rows: programRows, name: programName } = useHifzPrograms();
  const progs = programs.filter((p) => programRows.find((r) => r.code === p)?.active !== false);
  const [program, setProgram] = useState('');
  const chosenProgram = program || (progs.includes('hifz') ? 'hifz' : progs[0] ?? '');
  const router = useRouter();
  const ready = useHydrated();
  const { q, setQ, filtered } = useFiltered(students);
  const [sel, setSel] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState(false);
  const [report, setReport] = useState<{ ok: number; failed: string[] } | null>(null);
  const over = capacityLeft !== null && sel.size > capacityLeft;

  const toggle = (id: string) =>
    setSel((s) => {
      const n = new Set(s);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  // D300: من كان في حلقة تحفيظ أخرى بالمركز ينتقل منها، فيُؤكَّد أولاً
  const moving = students.filter((s) => sel.has(s.id) && s.hint);

  async function submit() {
    if (moving.length && !window.confirm(`${moving.length} من المحددين في حلقات تحفيظ أخرى بالمركز، وسينتقلون منها إلى هذه الحلقة (وتبقى دوراتهم):\n${moving.slice(0, 15).map((s) => `${s.name} (${s.hint})`).join('\n')}${moving.length > 15 ? '\n…' : ''}\nهل تتابع؟`)) return;
    setBusy(true);
    setReport(null);
    let ok = 0;
    const failed: string[] = [];
    for (const id of sel) {
      const r = await rpc('enroll_student', { p_student: id, p_circle: circleId, p_client_op_id: crypto.randomUUID(), p_program: progs.length ? chosenProgram : null });
      if (r.ok) ok += 1;
      else failed.push(`${students.find((s) => s.id === id)?.name ?? ''}: ${r.message}`);
    }
    setBusy(false);
    setSel(new Set());
    setReport({ ok, failed });
    router.refresh();
  }

  if (!students.length) return <p className="text-sm text-ink-muted">لا طلاب متاحون للتسجيل: كل طلاب المركز مسجَّلون هنا، أو لم تُضف طلاباً للمركز بعد.</p>;
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="text-sm font-extrabold text-primary-container">تسجيل طلاب في الحلقة</h3>
        <span className="text-xs text-ink-muted">{capacityLeft === null ? 'السعة مفتوحة' : `المتاح في السعة: ${capacityLeft}`}</span>
      </div>
      <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث باسم الطالب…" aria-label="بحث عن طالب" className={`${inputCls} w-full`} />
      <SearchList items={filtered} selected={sel} onToggle={toggle} empty="لا نتائج مطابقة." />
      {progs.length > 1 ? (
        <label className="flex flex-wrap items-center gap-2 text-sm font-bold text-navy">
          برنامج المحددين:
          <select value={chosenProgram} onChange={(e) => setProgram(e.target.value)} className={`${inputCls} w-56`}>
            {progs.map((p) => <option key={p} value={p}>تحفيظ - {programName(p)}</option>)}
          </select>
        </label>
      ) : null}
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} onClick={() => setSel(new Set(filtered.slice(0, capacityLeft ?? filtered.length).map((o) => o.id)))} disabled={!filtered.length}>
          تحديد المعروض
        </button>
        {sel.size ? (
          <button type="button" className={btnGhost} onClick={() => setSel(new Set())}>
            مسح التحديد
          </button>
        ) : null}
        <button type="button" className={btnPrimary} disabled={!ready || busy || !sel.size || over} onClick={submit}>
          {busy ? 'جارٍ التسجيل…' : `تسجيل المحددين (${sel.size})`}
        </button>
      </div>
      {over ? <Notice kind="error">المحددون أكثر من المتاح في سعة الحلقة.</Notice> : null}
      {report ? (
        <div className="space-y-2">
          {report.ok ? <Notice kind="success">سُجّل {report.ok} طالباً.</Notice> : null}
          {report.failed.map((f) => (
            <Notice key={f} kind="error">
              {f}
            </Notice>
          ))}
        </div>
      ) : null}
    </div>
  );
}

/** إسناد معلم لحلقة: بحث واختيار ثم صفته (رئيسي يحل محل الحالي، أو مساعد). */
export function AssignTeacher({ circleId, teachers }: { circleId: string; teachers: Option[] }) {
  const { busy, error, done, ready, run } = useAction();
  const { q, setQ, filtered } = useFiltered(teachers);
  const [pick, setPick] = useState<string | null>(null);
  const [kind, setKind] = useState<'main' | 'assistant'>('main');
  if (!teachers.length) return <p className="text-sm text-ink-muted">لا معلمين متاحين لهذه الحلقة في مركزها (كلهم مسندون، أو لم يُضف معلمون للمركز). أضف معلماً من «المعلمون والطاقم».</p>;
  return (
    <div className="space-y-3">
      <h3 className="text-sm font-extrabold text-primary-container">إسناد معلم</h3>
      {teachers.length > 6 ? <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث باسم المعلم…" aria-label="بحث عن معلم" className={`${inputCls} w-full`} /> : null}
      <SearchList items={filtered} selected={new Set(pick ? [pick] : [])} onToggle={setPick} single empty="لا نتائج مطابقة." />
      <div className="grid grid-cols-2 gap-1.5" role="radiogroup" aria-label="صفة المعلم">
        {(
          [
            ['main', 'رئيسي', 'يحل محل الرئيسي الحالي'],
            ['assistant', 'مساعد', 'يُضاف دون استبدال'],
          ] as const
        ).map(([k, label, note]) => (
          <button key={k} type="button" role="radio" aria-checked={kind === k} onClick={() => setKind(k)} className={`rounded-xl border px-3 py-2 text-start transition ${kind === k ? 'border-gold bg-gold-50' : 'border-line bg-white hover:bg-navy-50'}`}>
            <span className="block text-sm font-bold text-primary-container">{label}</span>
            <span className="block text-[11px] text-ink-muted">{note}</span>
          </button>
        ))}
      </div>
      <button type="button" className={btnPrimary} disabled={!ready || busy || !pick} onClick={() => run(() => rpc('assign_circle_teacher', { p_circle: circleId, p_user: pick, p_kind: kind }), { success: 'أُسند المعلم', onOk: () => setPick(null) })}>
        {busy ? '…' : 'إسناد المعلم'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

/** من صفحة المعلم: إسناده إلى حلقة أو دورة من مراكزه، مجمَّعة بالنوع. */
export function AssignToCircle({ userId, circles }: { userId: string; circles: { id: string; name: string; type: string; center: string }[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [circle, setCircle] = useState('');
  const [kind, setKind] = useState<'main' | 'assistant'>('main');
  if (!circles.length) return <p className="text-sm text-ink-muted">لا حلقات أو دورات متاحة للإسناد في مراكزه (كلها مسندة له، أو لا حلقات بعد).</p>;
  const groups: [string, typeof circles][] = [
    ['حلقات التحفيظ', circles.filter((c) => c.type === 'hifz')],
    ['الدورات', circles.filter((c) => c.type === 'course')],
  ];
  return (
    <div className="space-y-3">
      <select value={circle} onChange={(e) => setCircle(e.target.value)} aria-label="الحلقة أو الدورة" className={`${inputCls} w-full`}>
        <option value="">اختر حلقة أو دورة…</option>
        {groups.map(([label, list]) =>
          list.length ? (
            <optgroup key={label} label={label}>
              {list.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} — {c.center}
                </option>
              ))}
            </optgroup>
          ) : null,
        )}
      </select>
      <div className="grid grid-cols-2 gap-1.5" role="radiogroup" aria-label="الصفة">
        {(
          [
            ['main', 'رئيسي'],
            ['assistant', 'مساعد'],
          ] as const
        ).map(([k, label]) => (
          <button key={k} type="button" role="radio" aria-checked={kind === k} onClick={() => setKind(k)} className={`rounded-xl border px-3 py-2 text-sm font-bold transition ${kind === k ? 'border-gold bg-gold-50 text-primary-container' : 'border-line bg-white text-ink-muted hover:bg-navy-50'}`}>
            {label}
          </button>
        ))}
      </div>
      <button type="button" className={btnPrimary} disabled={!ready || busy || !circle} onClick={() => run(() => rpc('assign_circle_teacher', { p_circle: circle, p_user: userId, p_kind: kind }), { success: 'تم الإسناد', onOk: () => setCircle('') })}>
        {busy ? '…' : 'إسناد'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

/** إسناد معلم من صفحات الإدارة (قائمة الحلقات وصفحة المركز) دون الدخول لصفحة الحلقة. */
export function QuickAssign({ circleId, teachers, currentName }: { circleId: string; teachers: Option[]; currentName: string | null }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="w-full">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="text-sm text-ink-muted">
          المعلم الحالي: <b className="text-primary-container">{currentName ?? 'لم يُعيَّن'}</b>
        </span>
        <button type="button" className={btnGhost} aria-expanded={open} onClick={() => setOpen((v) => !v)}>
          {open ? 'إغلاق' : currentName ? 'تغيير المعلم' : 'إسناد معلم'}
        </button>
      </div>
      {open ? (
        <div className="mt-3 rounded-xl border border-line bg-navy-50/40 p-3 text-start">
          <AssignTeacher circleId={circleId} teachers={teachers} />
        </div>
      ) : null}
    </div>
  );
}
