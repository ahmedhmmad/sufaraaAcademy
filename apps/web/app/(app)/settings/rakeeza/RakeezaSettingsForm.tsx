'use client';

// الاتصال بالركيزة (D230، spec/93 §2): مفتاح التكامل يُكتب ولا يُقرأ (آخر 4 أحرف فقط)، والرابط ومفتاح anon العام، والمركز،
// والتشغيل/الإيقاف، والجدولة (يومي/أسبوعي/شهري، D230 ب)، و«اختبار الاتصال» (export_ping). و«مزامنة الآن» في RakeezaSyncPanel.
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { api } from './api';
import { DOW_LABELS } from './labels';

export interface RakeezaSettings {
  enabled: boolean;
  base_url: string | null;
  anon_key: string | null;
  has_key: boolean;
  key_last4: string | null;
  key_set_at: string | null;
  key_set_by: string | null;
  center_id: string | null;
  center_name: string | null;
  last_seq: number;
  running: boolean;
  pending: Record<string, number> | null;
  conflicts: number;
  schedule: { freq: 'daily' | 'weekly' | 'monthly'; hour: number; dow: number; dom: number; last_scheduled_at: string | null };
}

type Ping = { ok: true; server_time: string; schema_version: number; ms: number } | { ok: false; message: string };

const when = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString('ar-EG-u-nu-latn', { year: 'numeric', month: 'long', day: 'numeric' }) : '');

export function RakeezaSettingsForm({ initial, centers }: { initial: RakeezaSettings; centers: { id: string; name: string }[] }) {
  const [s, setS] = useState(initial);
  const [key, setKey] = useState('');
  const save = useAction();
  const keyAct = useAction();
  const test = useAction();
  const sched = useAction();
  const [ping, setPing] = useState<Ping | null>(null);

  return (
    <div className="space-y-5">
      <p className="text-sm leading-6 text-ink-muted">
        قراءة فقط من نظام الركيزة إلى سفراء: لا يُكتب عندهم شيء. الطالب المطابق برقم الهوية يُربط آلياً، والشبيه يُعرض للمراجعة أدناه، والجديد يُنشأ في المركز المختار
        باسم دخول = رقم الهوية. والتعديل في سفراء يبقى: ما تغيّر عندهم ولم يُعدَّل هنا يُطبَّق، وما عُدِّل في الطرفين يظهر «تعارضاً» تحسمه أدناه.
        ولا يُحذف طالب من سفراء: الحذف عندهم ينهي تسجيلاته.
      </p>

      <div className="space-y-3 rounded-xl border border-line bg-paper p-4">
        <div className="text-sm">
          <span className="font-bold text-gold-700">مفتاح التكامل : </span>
          {s.has_key ? (
            <span className="font-bold text-navy">
              <span dir="ltr">…{s.key_last4}</span>
              {s.key_set_by ? <span className="font-normal text-ink-muted"> (ضبطه {s.key_set_by} في {when(s.key_set_at)}، والمزامنة المجدولة تُسجَّل باسمه)</span> : null}
            </span>
          ) : (
            <span className="font-bold text-ink-muted">غير مضبوط</span>
          )}
        </div>
        <form
          className="flex flex-wrap items-end gap-3"
          onSubmit={(e) => {
            e.preventDefault();
            void keyAct.run(() => api<RakeezaSettings>('/api/v1/settings/rakeeza', 'PUT', { api_key: key }), {
              success: 'حُفظ المفتاح مشفّراً',
              onOk: (d) => {
                setS(d);
                setKey('');
              },
            });
          }}
        >
          <label className="block min-w-[18rem] flex-1">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">{s.has_key ? 'مفتاح جديد بدل الحالي :' : 'الصق المفتاح :'}</span>
            <input type="password" dir="ltr" autoComplete="off" spellCheck={false} placeholder="rkz_…" value={key} onChange={(e) => setKey(e.target.value)} className={inputCls} />
          </label>
          <button type="submit" disabled={keyAct.busy || !keyAct.ready || key.trim().length < 20} className={btnPrimary}>
            {s.has_key ? 'استبدال المفتاح' : 'حفظ المفتاح'}
          </button>
          {s.has_key ? (
            <button
              type="button"
              disabled={keyAct.busy || !keyAct.ready}
              className={btnDanger}
              onClick={() => {
                if (!window.confirm('حذف مفتاح التكامل؟ ستتوقف المزامنة حتى يُحفظ مفتاح جديد.')) return;
                void keyAct.run(() => api<RakeezaSettings>('/api/v1/settings/rakeeza', 'DELETE'), { success: 'حُذف المفتاح', onOk: (d) => setS(d) });
              }}
            >
              حذف المفتاح
            </button>
          ) : null}
        </form>
        {keyAct.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{keyAct.error}</p> : null}
        {keyAct.done ? <p className="text-sm font-bold text-ok-fg">{keyAct.done}</p> : null}
        <p className="text-xs text-ink-muted">
          يولّده المدير العام في الركيزة من «الإعدادات ← التكامل مع سفراء»، ويُعرض هناك مرة واحدة. يُحفظ هنا مشفّراً ولا يظهر بعد الحفظ لأحد، ولا تُرسله في أي محادثة.
        </p>
      </div>

      <form
        className="space-y-4"
        onSubmit={(e) => {
          e.preventDefault();
          void save.run(
            () => rpc<RakeezaSettings>('set_rakeeza_settings', { p_enabled: s.enabled, p_base_url: s.base_url?.trim() || null, p_anon_key: s.anon_key?.trim() || null, p_center: s.center_id || null }),
            { success: 'حُفظ الإعداد', onOk: (d) => setS(d) },
          );
        }}
      >
        <div className="grid gap-4 sm:grid-cols-2">
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">رابط مشروع الركيزة :</span>
            <input dir="ltr" value={s.base_url ?? ''} onChange={(e) => setS({ ...s, base_url: e.target.value })} className={inputCls} placeholder="https://xxxx.supabase.co" />
          </label>
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">المركز في سفراء :</span>
            <select value={s.center_id ?? ''} onChange={(e) => setS({ ...s, center_id: e.target.value || null })} className={inputCls}>
              <option value="">— اختر —</option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
          <label className="block sm:col-span-2">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">مفتاح anon العام لمشروعهم :</span>
            <input dir="ltr" spellCheck={false} value={s.anon_key ?? ''} onChange={(e) => setS({ ...s, anon_key: e.target.value })} className={inputCls} placeholder="eyJhbGciOi…" />
            <span className="mt-1 block text-xs text-ink-muted">مفتاح عام (ليس سراً) يُرسل مع كل طلب؛ وحده لا يكفي للقراءة دون مفتاح التكامل.</span>
          </label>
        </div>
        <label className="flex items-center gap-2 text-sm font-bold text-navy">
          <input type="checkbox" className="h-4 w-4 accent-gold" checked={s.enabled} disabled={!s.has_key} onChange={(e) => setS({ ...s, enabled: e.target.checked })} />
          تفعيل المزامنة المجدولة
          {!s.has_key ? <span className="font-normal text-ink-muted">(احفظ المفتاح أولاً)</span> : null}
        </label>
        {save.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{save.error}</p> : null}
        {save.done ? <p className="text-sm font-bold text-ok-fg">{save.done}</p> : null}
        <div className="flex flex-wrap gap-3">
          <button type="submit" disabled={save.busy || !save.ready} className={btnPrimary}>
            حفظ
          </button>
          <button
            type="button"
            disabled={test.busy || !test.ready || !s.has_key}
            className={btnGhost}
            onClick={() => {
              setPing(null);
              void test.run(() => api<Ping>('/api/v1/settings/rakeeza', 'POST'), { onOk: (d) => setPing(d), refresh: false });
            }}
          >
            {test.busy ? 'جارٍ الاختبار…' : 'اختبار الاتصال'}
          </button>
        </div>
        {test.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{test.error}</p> : null}
        {ping ? (
          <p className={`text-sm font-bold ${ping.ok ? 'text-ok-fg' : 'text-bad-fg'}`}>
            {ping.ok ? `ناجح: وقت خادمهم ${new Date(ping.server_time).toLocaleString('ar-EG-u-nu-latn')}، إصدار العقد ${ping.schema_version}، ${ping.ms} ملّي ثانية` : ping.message}
          </p>
        ) : null}
      </form>

      <form
        className="space-y-3 rounded-xl border border-line bg-paper p-4"
        onSubmit={(e) => {
          e.preventDefault();
          const sc = s.schedule;
          void sched.run(
            () => rpc<RakeezaSettings>('set_rakeeza_schedule', { p_freq: sc.freq, p_hour: sc.hour, p_dow: sc.dow, p_dom: sc.dom }),
            { success: 'حُفظت الجدولة', onOk: (d) => setS(d) },
          );
        }}
      >
        <p className="text-sm font-bold text-navy">الجدولة (بتوقيت القاهرة)</p>
        <div className="flex flex-wrap items-end gap-3">
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">التكرار :</span>
            <select value={s.schedule.freq} onChange={(e) => setS({ ...s, schedule: { ...s.schedule, freq: e.target.value as RakeezaSettings['schedule']['freq'] } })} className={inputCls}>
              <option value="daily">يومي</option>
              <option value="weekly">أسبوعي</option>
              <option value="monthly">شهري</option>
            </select>
          </label>
          {s.schedule.freq === 'weekly' ? (
            <label className="block">
              <span className="mb-1.5 block text-sm font-bold text-gold-700">اليوم :</span>
              <select value={s.schedule.dow} onChange={(e) => setS({ ...s, schedule: { ...s.schedule, dow: Number(e.target.value) } })} className={inputCls}>
                {DOW_LABELS.map((d, i) => (
                  <option key={i} value={i}>
                    {d}
                  </option>
                ))}
              </select>
            </label>
          ) : null}
          {s.schedule.freq === 'monthly' ? (
            <label className="block">
              <span className="mb-1.5 block text-sm font-bold text-gold-700">يوم الشهر :</span>
              <select value={s.schedule.dom} onChange={(e) => setS({ ...s, schedule: { ...s.schedule, dom: Number(e.target.value) } })} className={inputCls}>
                {Array.from({ length: 28 }, (_, i) => i + 1).map((d) => (
                  <option key={d} value={d}>
                    {d}
                  </option>
                ))}
              </select>
            </label>
          ) : null}
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">الساعة :</span>
            <select value={s.schedule.hour} onChange={(e) => setS({ ...s, schedule: { ...s.schedule, hour: Number(e.target.value) } })} className={inputCls}>
              {Array.from({ length: 24 }, (_, h) => h).map((h) => (
                <option key={h} value={h}>
                  {`${String(h).padStart(2, '0')}:00`}
                </option>
              ))}
            </select>
          </label>
          <button type="submit" disabled={sched.busy || !sched.ready} className={btnGhost}>
            حفظ الجدولة
          </button>
        </div>
        {sched.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{sched.error}</p> : null}
        {sched.done ? <p className="text-sm font-bold text-ok-fg">{sched.done}</p> : null}
        <p className="text-xs text-ink-muted">تعمل المزامنة المجدولة إن كانت مفعّلة أعلاه، و«مزامنة الآن» متاحة في أي وقت.</p>
      </form>
    </div>
  );
}
