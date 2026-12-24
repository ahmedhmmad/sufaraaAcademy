'use client';

import { useState } from 'react';
import { btnGhost, Card, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

const KINDS = [
  ['hifz', 'معلم تحفيظ'],
  ['course', 'معلم دورات'],
] as const;

/** spec/125 §5-1: صفة المعلم. يعدّلها من يدير الطاقم، ولا يعدّلها المعلم لنفسه. */
export function TeachingKindsForm({ userId, initial, canEdit }: { userId: string; initial: string[]; canEdit: boolean }) {
  const [kinds, setKinds] = useState(initial);
  const { busy, error, done, ready, run } = useAction();
  return (
    <Card title="صفة المعلم">
      <div className="space-y-3">
        <div className="flex flex-wrap gap-4">
          {KINDS.map(([k, label]) => (
            <label key={k} className="inline-flex items-center gap-2 text-sm font-bold text-navy">
              <input type="checkbox" checked={kinds.includes(k)} disabled={!canEdit}
                onChange={() => setKinds((s) => (s.includes(k) ? s.filter((x) => x !== k) : [...s, k]))} />
              {label}
            </label>
          ))}
        </div>
        <p className="text-xs text-ink-muted">معلم التحفيظ يفتتح حلقة، ومعلم الدورات يطلب دورة جديدة، ومن جمعهما يفعل الأمرين.</p>
        {canEdit ? (
          <button type="button" className={btnGhost} disabled={busy || !ready || !kinds.length}
            onClick={() => void run(() => rpc('set_teaching_kinds', { p_user: userId, p_kinds: kinds }), { success: 'حُفظت الصفة' })}>
            حفظ
          </button>
        ) : null}
        {done ? <Notice kind="success">{done}</Notice> : null}
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </Card>
  );
}
