'use client';

// البرامج المسموحة داخل حلقة التحفيظ (D104، والقائمة من «برامج التحفيظ» D128): تحفيظ، قراءة عربية، تثبيت، وما تضيفه الإدارة.
import { useState } from 'react';
import { btnPrimary, Notice } from '@/components/ui';
import { useHifzPrograms } from '@/lib/use-hifz-programs';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function CirclePrograms({ circleId, programs }: { circleId: string; programs: string[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [sel, setSel] = useState<string[]>(programs);
  const { rows } = useHifzPrograms();
  // النشطة، وما في الحلقة وإن أوقف
  const list = rows.filter((r) => r.active || programs.includes(r.code));
  const toggle = (p: string) => setSel((s) => (s.includes(p) ? s.filter((x) => x !== p) : [...s, p]));
  return (
    <div className="space-y-2">
      <p className="text-sm font-bold text-navy">برامج الحلقة</p>
      <div className="flex flex-wrap gap-3">
        {list.map((p) => (
          <label key={p.code} className="inline-flex items-center gap-2 text-sm">
            <input type="checkbox" checked={sel.includes(p.code)} onChange={() => toggle(p.code)} />
            {p.name}{p.measure === 'book' ? ` (كتاب «${p.book_title}» ${p.book_pages} صفحة)` : ''}
          </label>
        ))}
      </div>
      <p className="text-xs text-ink-muted">لكل طالب في الحلقة برنامج واحد من هذه البرامج يُحدَّد عند تسجيله ويمكن تعديله بعد ذلك.</p>
      <button
        type="button"
        className={btnPrimary}
        disabled={busy || !ready || !sel.length}
        onClick={() => run(() => rpc('set_circle_programs', { p_circle: circleId, p_programs: sel }), { success: 'حُفظت برامج الحلقة' })}
      >
        {busy ? 'جارٍ الحفظ…' : 'حفظ البرامج'}
      </button>
      {done ? <Notice kind="success">{done}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
