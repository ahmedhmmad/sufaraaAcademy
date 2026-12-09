'use client';

// spec/110: أجزاء المزامنة المجدولة، وسياسة كل حقل شخصي من ملف الطالب في الركيزة (تُطبَّق على اليدوي والمجدول). لمن يملك settings.rakeeza.
import { useState } from 'react';
import { btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { ALL_PARTS, FIELD_LABELS, PART_LABELS, PARTS, POLICY_FIELDS, POLICY_LABELS, type FieldPolicy, type SyncParts } from './labels';

export interface SyncOptions { schedule_parts: Partial<SyncParts>; field_policies: Record<string, FieldPolicy> }

export function RakeezaSyncOptions({ initial }: { initial: SyncOptions | null }) {
  const act = useAction();
  const [parts, setParts] = useState<SyncParts>({ ...ALL_PARTS, ...(initial?.schedule_parts ?? {}) });
  const [policies, setPolicies] = useState<Record<string, FieldPolicy>>(
    Object.fromEntries(POLICY_FIELDS.map((f) => [f, initial?.field_policies?.[f] ?? 'default'])),
  );
  const none = PARTS.every((k) => !parts[k]);

  const save = () => {
    const always = POLICY_FIELDS.filter((f) => policies[f] === 'always');
    if (always.length && !window.confirm(`«الركيزة دائماً» تكتب فوق ما عُدِّل في سفراء بلا تعارض لـ: ${always.map((f) => FIELD_LABELS[f]).join('، ')}. متابعة؟`)) return;
    void act.run(() => rpc('set_rakeeza_sync_options', { p_schedule_parts: parts, p_field_policies: policies }), { success: 'حُفظت خيارات المزامنة' });
  };

  return (
    <div className="space-y-5">
      <div className="space-y-2">
        <p className="text-sm font-bold text-navy">أجزاء المزامنة المجدولة</p>
        <div className="flex flex-wrap gap-x-5 gap-y-2">
          {PARTS.map((k) => (
            <label key={k} className="flex items-center gap-2 text-sm text-navy">
              <input type="checkbox" className="h-4 w-4 accent-gold" checked={parts[k]} onChange={(e) => setParts({ ...parts, [k]: e.target.checked })} />
              {PART_LABELS[k]}
            </label>
          ))}
        </div>
        <p className="text-xs text-ink-muted">«مزامنة الآن» تختار أجزاءها كل مرة؛ وهذه للمزامنة المجدولة فقط.</p>
      </div>

      <div className="space-y-2">
        <p className="text-sm font-bold text-navy">البيانات الشخصية من ملف الطالب في الركيزة</p>
        <div className="grid gap-2 sm:grid-cols-2">
          {POLICY_FIELDS.map((f) => (
            <label key={f} className="flex flex-wrap items-center gap-2 text-sm">
              <span className="min-w-28 font-bold text-gold-700">{FIELD_LABELS[f]} :</span>
              <select value={policies[f]} onChange={(e) => setPolicies({ ...policies, [f]: e.target.value as FieldPolicy })} className={`${inputCls} w-auto min-w-56`}>
                {(Object.keys(POLICY_LABELS) as FieldPolicy[]).map((p) => <option key={p} value={p}>{POLICY_LABELS[p]}</option>)}
              </select>
            </label>
          ))}
        </div>
        <p className="text-xs text-ink-muted">
          تُطبَّق في كل مزامنة تشمل «البيانات الشخصية». ورقم الهوية المسجَّل لطالب آخر يبقى تعارضاً لقرارك في كل السياسات، وتغييره لا يغيّر اسم دخول الطالب.
        </p>
      </div>

      <div className="flex flex-wrap items-center gap-3">
        <button type="button" className={btnPrimary} disabled={act.busy || !act.ready || none} onClick={save}>حفظ خيارات المزامنة</button>
        {none ? <span className="text-xs font-bold text-bad-fg">اختر جزءاً واحداً على الأقل للمزامنة المجدولة.</span> : null}
        {act.error ? <span role="alert" className="text-sm font-bold text-bad-fg">{act.error}</span> : null}
        {act.done ? <span className="text-sm font-bold text-ok-fg">{act.done}</span> : null}
      </div>
    </div>
  );
}
