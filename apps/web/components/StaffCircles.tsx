'use client';

// حلقات المعلم عند نقله أو إزالته من المركز وعند عودته إليه (D303 م-3): لا حلقة فيها طلاب تبقى بلا معلم دون اختيار صريح.
import Link from 'next/link';
import { useEffect, useId, useState } from 'react';
import { KindTag } from '@/components/CircleKind';
import { btnDanger, btnGhost, inputCls, Notice } from '@/components/ui';
import { circleLabel } from '@/lib/circle-label';
import { rpc } from '@/lib/client-api';
import { circlesArg, defaultRestore, NO_TEACHER, undecided, type Choices, type StaffMovePreview } from '@/lib/staff-move';
import { useAction } from '@/lib/use-action';

/** معاينة المغادرة (from) والعودة (to)؛ ready=false حتى تصل، فلا إرسال قبل عرض الحلقات */
export function useStaffMove(userId: string, from: string | null, to: string | null) {
  const [preview, setPreview] = useState<StaffMovePreview | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [choices, setChoices] = useState<Choices>({});
  const [restore, setRestore] = useState<string[]>([]);

  useEffect(() => {
    setPreview(null);
    setError(null);
    setChoices({});
    setRestore([]);
    if (!from && !to) return;
    let live = true;
    void rpc<StaffMovePreview>('staff_move_preview', { p_user: userId, p_from_center: from, p_to_center: to }).then((r) => {
      if (!live) return;
      if (!r.ok) return setError(r.message);
      setPreview(r.data);
      setRestore(defaultRestore(r.data));
    });
    return () => { live = false; };
  }, [userId, from, to]);

  return {
    preview, error, choices, setChoices, restore, setRestore,
    loading: !!(from || to) && !preview && !error,
    ready: !!preview && !undecided(preview, choices).length,
    circles: preview ? circlesArg(preview, choices) : [],
  };
}
type Move = ReturnType<typeof useStaffMove>;

const studentsLabel = (n: number) => (n ? `الطلاب: ${n}` : 'بلا طلاب');

export function LeavingCircles({ move, showMove = false }: { move: Move; showMove?: boolean }) {
  const uid = useId();
  const { preview, choices, setChoices } = move;
  if (!preview?.leaving.length) return null;
  const left = undecided(preview, choices).length;
  return (
    <div className="space-y-2">
      <p className="text-sm font-bold text-navy">حلقاته ودوراته في المركز الذي يغادره</p>
      <ul className="space-y-2">
        {preview.leaving.map((c) => (
          <li key={c.id} className="space-y-2 rounded-xl border border-line bg-white p-3">
            <div className="flex flex-wrap items-center gap-2">
              <span className="font-bold text-navy">{circleLabel(c.name, c.group_note)}</span>
              <KindTag type={c.type} short />
              <span className="text-xs text-ink-muted">{studentsLabel(c.students)}{c.kind === 'assistant' ? ' · مساعد فيها' : ''}</span>
            </div>
            {c.needs_choice ? (
              <>
                <label htmlFor={`${uid}-${c.id}`} className="block text-xs font-bold text-gold-700">من يتولاها بعده؟</label>
                <select id={`${uid}-${c.id}`} required value={choices[c.id] ?? ''} onChange={(e) => setChoices((cur) => ({ ...cur, [c.id]: e.target.value }))} className={inputCls}>
                  <option value="" disabled>اختر…</option>
                  {c.can_assign ? preview.teachers.map((t) => <option key={t.id} value={t.id}>{t.name}</option>) : null}
                  <option value={NO_TEACHER}>تبقى بلا معلم</option>
                </select>
              </>
            ) : null}
            {showMove && c.can_move && c.students ? (
              <p className="text-xs text-ink-muted">
                لنقل الحلقة بطلابها مع المعلم: <Link href={`/circles/${c.id}?tab=info`} className="font-bold text-gold-700 hover:underline">نقل الحلقة معه</Link>
              </p>
            ) : null}
          </li>
        ))}
      </ul>
      {left ? <p role="status" className="text-xs font-bold text-warn-fg">بقي اختيار من يتولى الحلقات التي فيها طلاب ({left}).</p> : null}
    </div>
  );
}

export function ReturningCircles({ move }: { move: Move }) {
  const { preview, restore, setRestore } = move;
  if (!preview?.returning.length) return null;
  return (
    <fieldset className="space-y-2">
      <legend className="text-sm font-bold text-navy">حلقاته السابقة في هذا المركز</legend>
      <ul className="space-y-2">
        {preview.returning.map((c) => (
          <li key={c.id} className="rounded-xl border border-line bg-white p-3">
            <label className="flex flex-wrap items-center gap-2">
              {c.can_restore ? (
                <input type="checkbox" checked={restore.includes(c.id)} onChange={(e) => setRestore((cur) => (e.target.checked ? [...cur, c.id] : cur.filter((x) => x !== c.id)))} className="h-4 w-4 accent-gold" />
              ) : null}
              <span className="font-bold text-navy">{circleLabel(c.name, c.group_note)}</span>
              <KindTag type={c.type} short />
              <span className="text-xs text-ink-muted">{studentsLabel(c.students)} · {c.main_teacher ? `معلمها الآن: ${c.main_teacher}` : 'بلا معلم'}</span>
            </label>
          </li>
        ))}
      </ul>
      <p className="text-xs text-ink-muted">تُسند إليه المحددة معلماً رئيسياً من تاريخ اليوم. وما له معلم آخر يُغيَّر من صفحة الحلقة.</p>
    </fieldset>
  );
}

export function MoveStatus({ move }: { move: Move }) {
  if (move.error) return <Notice kind="error">{move.error}</Notice>;
  return move.loading ? <p role="status" className="text-xs text-ink-muted">جارٍ قراءة حلقاته…</p> : null;
}

/** إزالة معلم أو موظف من مركز بخطوتين: تُعرض حلقاته فيه، ثم التأكيد (D166، D303) */
export function RemoveFromCenter({ userId, centerId, label = 'إزالة من المركز' }: { userId: string; centerId: string; label?: string }) {
  const [open, setOpen] = useState(false);
  const move = useStaffMove(userId, open ? centerId : null, null);
  const { busy, error, ready, run } = useAction();
  if (!open) return <button type="button" className={btnDanger} disabled={!ready} onClick={() => setOpen(true)}>{label}</button>;
  return (
    <div className="w-full min-w-64 space-y-3 rounded-xl border border-line bg-paper p-3 text-start">
      <MoveStatus move={move} />
      <LeavingCircles move={move} />
      <div className="flex flex-wrap items-center gap-1.5">
        <button type="button" className={btnDanger} disabled={busy || !move.ready}
          onClick={async () => {
            const ok = await run(() => rpc('remove_staff_from_center', { p_user: userId, p_center: centerId, p_circles: move.circles }));
            if (ok !== null) setOpen(false);
          }}>
          {busy ? 'جارٍ التنفيذ…' : 'تأكيد الإزالة'}
        </button>
        <button type="button" className={btnGhost} disabled={busy} onClick={() => setOpen(false)}>تراجع</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
