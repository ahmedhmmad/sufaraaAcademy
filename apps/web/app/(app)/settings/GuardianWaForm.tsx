'use client';

// إعداد ملخص ولي الأمر بواتساب (D146، spec/59): التفعيل، ومدة التأجيل بعد الحفظ، والحد الأقصى في كل دورة إرسال.
import { useState } from 'react';
import { btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface GuardianWaSettings {
  enabled: boolean;
  delay_minutes: number;
  batch_max: number;
}

export function GuardianWaForm({ initial }: { initial: GuardianWaSettings }) {
  const [v, setV] = useState(initial);
  const { busy, error, done, ready, run } = useAction();
  return (
    <form
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        void run(() => rpc('set_guardian_wa_settings', { p_enabled: v.enabled, p_delay_minutes: v.delay_minutes, p_batch_max: v.batch_max }), { success: 'حُفظ الإعداد' });
      }}
    >
      <label className="flex items-center gap-2 text-sm font-bold text-navy">
        <input type="checkbox" className="h-4 w-4 accent-gold" checked={v.enabled} onChange={(e) => setV({ ...v, enabled: e.target.checked })} />
        تفعيل ملخص ولي الأمر
      </label>
      <div className="grid gap-4 sm:grid-cols-2">
        <label className="block">
          <span className="mb-1.5 block text-sm font-bold text-gold-700">مدة التأجيل بعد الحفظ (دقيقة) :</span>
          <input type="number" min={10} max={360} required value={v.delay_minutes} onChange={(e) => setV({ ...v, delay_minutes: Number(e.target.value) })} className={inputCls} />
        </label>
        <label className="block">
          <span className="mb-1.5 block text-sm font-bold text-gold-700">الحد الأقصى في كل دورة إرسال :</span>
          <input type="number" min={1} max={200} required value={v.batch_max} onChange={(e) => setV({ ...v, batch_max: Number(e.target.value) })} className={inputCls} />
        </label>
      </div>
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : null}
      {done ? <p className="text-sm font-bold text-ok-fg">{done}</p> : null}
      <button type="submit" disabled={busy || !ready} className={btnPrimary}>
        حفظ
      </button>
    </form>
  );
}

/** ملخص الشهر تلقائياً لكل طالب له رقم في الأيام 1–3 من الشهر التالي (D185)؛ ويبقى زر «إرسال لولي الأمر» للإرسال اليدوي */
export function GuardianMonthlyAutoForm({ initial }: { initial: boolean }) {
  const [on, setOn] = useState(initial);
  const { busy, error, done, ready, run } = useAction();
  return (
    <div className="space-y-2 border-t border-line pt-4">
      <label className="flex items-center gap-2 text-sm font-bold text-navy">
        <input
          type="checkbox"
          className="h-4 w-4 accent-gold"
          checked={on}
          disabled={busy || !ready}
          onChange={(e) => {
            const v = e.target.checked;
            setOn(v);
            void run(() => rpc('set_guardian_monthly_auto', { p_enabled: v }), { success: 'حُفظ الإعداد' });
          }}
        />
        إرسال ملخص الشهر تلقائياً أول كل شهر
      </label>
      <p className="text-xs text-ink-muted">لكل طالب له رقم ولي أمر وله حضور أو حفظ في الشهر الماضي، مرة واحدة، ما دام ملخص ولي الأمر مفعّلاً.</p>
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : null}
      {done ? <p className="text-sm font-bold text-ok-fg">{done}</p> : null}
    </div>
  );
}
