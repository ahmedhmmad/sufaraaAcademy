'use client';

// D266 (spec/111): اختيار الموظف المعني بالتنبيه أو لفت النظر، ومركزه إن تعدد، مع عرض سطر «بواسطة» كما سيُطبع
import { useState } from 'react';
import { btnGhost, inputCls } from '@/components/ui';
import { arabicIncludes } from '@/lib/arabic';
import { withHonorific } from '@/lib/honorific';
import { viaLine } from '@/lib/letters';

export interface TargetOption { id: string; name: string; honorific: string | null; title: string | null; centers: { id: string; name: string; via: boolean }[] }
type Value = { user_id: string; center_id: string };

export function WarningTarget({ label, targets, value, onChange, savedName }: { label: string; targets: TargetOption[]; value: Value; onChange: (v: Value) => void; savedName: string | null }) {
  const [q, setQ] = useState('');
  const picked = targets.find((t) => t.id === value.user_id);
  const center = picked?.centers.find((c) => c.id === value.center_id) ?? picked?.centers[0];
  const where = (t: TargetOption) => [t.title, t.centers.map((c) => c.name).join('، ')].filter(Boolean).join(' · ');
  const shown = q.trim() ? targets.filter((t) => arabicIncludes(t.name, q) || arabicIncludes(where(t), q)).slice(0, 12) : [];
  return (
    <div className="space-y-2 rounded-xl border border-line bg-white p-3 text-sm">
      <p className="font-bold text-gold-700">الموظف المعني بـ«{label}» :</p>
      {value.user_id ? (
        <div className="flex flex-wrap items-center gap-2">
          <b className="text-navy">{picked ? withHonorific(picked.name, picked.honorific) : savedName}</b>
          {picked ? <span className="text-xs text-ink-muted">{where(picked)}</span> : null}
          <button type="button" className={btnGhost} onClick={() => onChange({ user_id: '', center_id: '' })}>تغيير</button>
        </div>
      ) : (
        <>
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث بالاسم أو المركز أو الصفة…" aria-label="بحث عن الموظف المعني" className={`${inputCls} w-full`} />
          {shown.length ? (
            <ul className="max-h-56 divide-y divide-line overflow-auto rounded-lg border border-line">
              {shown.map((t) => (
                <li key={t.id}>
                  <button type="button" className="w-full px-3 py-1.5 text-start hover:bg-navy-50" onClick={() => { onChange({ user_id: t.id, center_id: t.centers[0]?.id ?? '' }); setQ(''); }}>
                    <b className="text-navy">{withHonorific(t.name, t.honorific)}</b>
                    {where(t) ? <span className="text-xs text-ink-muted"> · {where(t)}</span> : null}
                  </button>
                </li>
              ))}
            </ul>
          ) : q.trim() ? <p className="text-xs text-ink-muted">لا أحد بهذا الاسم ممن تحت مسؤوليتك.</p> : null}
        </>
      )}
      {picked && picked.centers.length > 1 ? (
        <select aria-label="المركز" value={center?.id ?? ''} onChange={(e) => onChange({ ...value, center_id: e.target.value })} className={`${inputCls} w-64`}>
          {picked.centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
        </select>
      ) : null}
      {picked ? <p className="text-xs text-ink-muted">{center?.via ? <>تحت اسمه في الورقة: <b className="text-navy">{viaLine(center.name)}</b></> : 'بلا سطر «بواسطة».'} وتُترك له خانة توقيع «للعلم والاستلام».</p> : null}
    </div>
  );
}
