'use client';

// spec/99 د: تغيير برنامج عدة طلاب في حلقة التحفيظ دفعة واحدة (من اليوم؛ والتاريخ الماضي من ملف الطالب للإدارة).
import { useState } from 'react';
import { btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { useHifzPrograms } from '@/lib/use-hifz-programs';

export interface BulkProgramRow { enrollmentId: string; name: string; program: string | null }

export function BulkProgram({ circleId, programs, rows }: { circleId: string; programs: string[]; rows: BulkProgramRow[] }) {
  const { rows: all, name } = useHifzPrograms();
  const act = useAction();
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [program, setProgram] = useState('');
  const options = all.filter((p) => p.active && programs.includes(p.code));
  const toggle = (id: string) => setPicked((s) => { const n = new Set(s); if (n.has(id)) n.delete(id); else n.add(id); return n; });
  const allPicked = rows.length > 0 && picked.size === rows.length;

  const apply = () => {
    if (!program || !picked.size) return;
    if (!window.confirm(`تغيير برنامج ${picked.size} طالب إلى «${name(program)}» من اليوم؟ يُسجَّل في تاريخ برنامج كل طالب.`)) return;
    void act.run(() => rpc<{ changed: number; skipped: number }>('set_enrollments_program', { p_circle: circleId, p_enrollments: [...picked], p_program: program }), {
      success: 'تم تغيير البرنامج',
      onOk: (d) => { act.setDone(`غُيِّر برنامج ${d.changed} طالب${d.skipped ? `، و${d.skipped} برنامجه هو المختار أصلاً` : ''}`); setPicked(new Set()); },
    });
  };

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <button type="button" className={btnGhost} onClick={() => setPicked(allPicked ? new Set() : new Set(rows.map((r) => r.enrollmentId)))}>
          {allPicked ? 'إلغاء تحديد الكل' : 'تحديد الكل'}
        </button>
        <span className="text-gold-700">المحدَّدون : </span>
        <span className="font-bold text-navy">{picked.size}</span>
        <span className="text-gold-700">البرنامج الجديد : </span>
        <select value={program} onChange={(e) => setProgram(e.target.value)} className={`${inputCls} w-auto min-w-44`}>
          <option value="">— اختر —</option>
          {options.map((p) => <option key={p.code} value={p.code}>{p.name}</option>)}
        </select>
        <button type="button" className={btnPrimary} disabled={act.busy || !act.ready || !program || !picked.size} onClick={apply}>
          تغيير البرنامج
        </button>
      </div>
      <ul className="grid gap-1 sm:grid-cols-2 lg:grid-cols-3">
        {rows.map((r) => (
          <li key={r.enrollmentId}>
            <label className="flex cursor-pointer items-center gap-2 rounded-lg border border-line px-3 py-2 text-sm hover:bg-navy-50">
              <input type="checkbox" checked={picked.has(r.enrollmentId)} onChange={() => toggle(r.enrollmentId)} className="accent-navy" />
              <span className="font-bold text-navy">{r.name}</span>
              <span className="ms-auto text-xs text-ink-muted">{r.program ? name(r.program) : '—'}</span>
            </label>
          </li>
        ))}
      </ul>
      {act.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{act.error}</p> : null}
      {act.done ? <p className="text-sm font-bold text-ok-fg">{act.done}</p> : null}
    </div>
  );
}
