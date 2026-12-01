'use client';

// برامج حلقة التحفيظ (D229، يعدّل D104): كل برامج التحفيظ النشطة مسموحة في كل حلقة تحفيظ،
// والقائمة تُضبط في القاعدة من «برامج التحفيظ» (D128) في الإعدادات، فلا اختيار هنا.
// spec/99 ب: البرنامج الافتراضي للحلقة يأخذه كل طالب يُسجَّل فيها (ويُختار مسبقاً في نماذج التسجيل).
import { useState } from 'react';
import { Notice, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { useHifzPrograms } from '@/lib/use-hifz-programs';

export function CirclePrograms({ circleId, programs, defaultProgram }: { circleId: string; programs: string[]; defaultProgram: string | null }) {
  const { rows } = useHifzPrograms();
  const { busy, error, ready, run } = useAction();
  const [current, setCurrent] = useState(defaultProgram ?? '');
  const list = rows.filter((r) => programs.includes(r.code));

  async function choose(next: string) {
    const prev = current;
    setCurrent(next);
    const ok = await run(() => rpc('set_circle_default_program', { p_circle: circleId, p_program: next || null }));
    if (ok === null) setCurrent(prev);
  }

  return (
    <div className="space-y-2">
      <p className="text-sm font-bold text-navy">برامج الحلقة</p>
      <div className="flex flex-wrap gap-2">
        {list.map((p) => (
          <span key={p.code} className="inline-flex items-center rounded-full border border-line bg-gold-soft px-3 py-1 text-sm font-bold text-navy">
            {p.name}{p.measure === 'book' ? ` (كتاب «${p.book_title}» ${p.book_pages} صفحة)` : ''}
          </span>
        ))}
      </div>
      <p className="text-xs text-ink-muted">
        كل برامج التحفيظ متاحة في كل حلقة تحفيظ، ولكل طالب برنامج واحد منها يُحدَّد عند تسجيله ويمكن تعديله. وتُضاف البرامج أو تُوقف من «برامج التحفيظ» في الإعدادات.
      </p>
      <label className="flex flex-wrap items-center gap-2 pt-2">
        <span className="text-sm font-bold text-gold-700">البرنامج الافتراضي للطلاب الجدد :</span>
        <select value={current} disabled={!ready || busy} onChange={(e) => choose(e.target.value)} className={`${inputCls} w-auto min-w-48`}>
          <option value="">تحفيظ (الافتراضي العام)</option>
          {list.filter((p) => p.active).map((p) => <option key={p.code} value={p.code}>{p.name}</option>)}
        </select>
      </label>
      <p className="text-xs text-ink-muted">يأخذه كل طالب يُضاف للحلقة يدوياً أو بالمزامنة، ولا يغيّر برامج الطلاب الحاليين.</p>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
