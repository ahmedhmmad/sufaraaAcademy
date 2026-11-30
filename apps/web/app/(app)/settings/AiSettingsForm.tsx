'use client';

// الذكاء الاصطناعي (OpenRouter) في «الإعدادات» (D225، spec/91 م-0): المفتاح يُكتب ولا يُقرأ (يظهر آخر 4 أحرف فقط)،
// والنموذج، والتشغيل/الإيقاف، والحد الشهري، و«اختبار الاتصال». يُستعمل لقراءة خلايا تقارير المعلمين غير المفهومة فقط.
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { rpc, type Result } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface AiSettings {
  enabled: boolean;
  model: string;
  fallback_model: string | null;
  monthly_limit: number;
  has_key: boolean;
  key_last4: string | null;
  key_set_at: string | null;
  key_set_by: string | null;
  used_this_month: number;
}

type TestResult = { ok: true; model: string; ms: number } | { ok: false; message: string };
interface Tested {
  free: TestResult;
  fallback: TestResult | null;
}

async function keyApi(method: 'PUT' | 'DELETE' | 'POST', body?: unknown): Promise<Result<Record<string, unknown>>> {
  const res = await fetch('/api/v1/settings/ai', {
    method,
    headers: body ? { 'content-type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  }).catch(() => null);
  if (!res) return { ok: false, code: 'internal', message: 'تعذّر الاتصال بالخادم' };
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (res.ok) return { ok: true, data: json };
  return { ok: false, code: String(json.code ?? 'internal'), message: typeof json.message_ar === 'string' ? json.message_ar : `تعذّر التنفيذ (${res.status})` } as Result<Record<string, unknown>>;
}

const when = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString('ar-EG-u-nu-latn', { year: 'numeric', month: 'long', day: 'numeric' }) : '');

export function AiSettingsForm({ initial }: { initial: AiSettings }) {
  const [s, setS] = useState(initial);
  const [key, setKey] = useState('');
  const save = useAction();
  const keyAct = useAction();
  const test = useAction();
  const [tested, setTested] = useState<Tested | null>(null);

  return (
    <div className="space-y-5">
      <p className="text-sm leading-6 text-ink-muted">
        يُستعمل لقراءة خلايا تقارير المعلمين التي لا تفهمها القواعد الثابتة فقط. يُرسل نص الخلية وحده (مثل «صقحة 4»)، ولا يُرسل اسم طالب ولا أي بيانات شخصية،
        ولا يُحفظ اقتراحه قبل أن يؤكده الرافع.
      </p>

      <div className="space-y-3 rounded-xl border border-line bg-paper p-4">
        <div className="text-sm">
          <span className="font-bold text-gold-700">مفتاح OpenRouter : </span>
          {s.has_key ? (
            <span className="font-bold text-navy">
              <span dir="ltr">…{s.key_last4}</span>
              {s.key_set_by ? <span className="font-normal text-ink-muted"> (ضبطه {s.key_set_by} في {when(s.key_set_at)})</span> : null}
            </span>
          ) : (
            <span className="font-bold text-ink-muted">غير مضبوط</span>
          )}
        </div>
        <form
          className="flex flex-wrap items-end gap-3"
          onSubmit={(e) => {
            e.preventDefault();
            void keyAct.run(() => keyApi('PUT', { api_key: key }), {
              success: 'حُفظ المفتاح مشفّراً',
              onOk: (d) => {
                setS(d as unknown as AiSettings);
                setKey('');
              },
            });
          }}
        >
          <label className="block min-w-[18rem] flex-1">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">{s.has_key ? 'مفتاح جديد بدل الحالي :' : 'الصق المفتاح :'}</span>
            <input
              type="password"
              dir="ltr"
              autoComplete="off"
              spellCheck={false}
              placeholder="sk-or-v1-…"
              value={key}
              onChange={(e) => setKey(e.target.value)}
              className={inputCls}
            />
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
                if (!window.confirm('حذف مفتاح OpenRouter؟ سيتوقف استعمال الذكاء الاصطناعي حتى يُحفظ مفتاح جديد.')) return;
                void keyAct.run(() => keyApi('DELETE'), { success: 'حُذف المفتاح', onOk: (d) => setS(d as unknown as AiSettings) });
              }}
            >
              حذف المفتاح
            </button>
          ) : null}
        </form>
        {keyAct.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{keyAct.error}</p> : null}
        {keyAct.done ? <p className="text-sm font-bold text-ok-fg">{keyAct.done}</p> : null}
        <p className="text-xs text-ink-muted">ينشأ المفتاح من حسابك في openrouter.ai (Keys). يُحفظ مشفّراً على الخادم، ولا يظهر بعد الحفظ لأحد، ولا تُرسله في أي محادثة.</p>
      </div>

      <form
        className="space-y-4"
        onSubmit={(e) => {
          e.preventDefault();
          void save.run(() => rpc<AiSettings>('set_ai_settings', { p_enabled: s.enabled, p_model: s.model.trim(), p_monthly_limit: s.monthly_limit, p_fallback_model: s.fallback_model?.trim() || null }), {
            success: 'حُفظ الإعداد',
            onOk: (d) => setS(d),
          });
        }}
      >
        <label className="flex items-center gap-2 text-sm font-bold text-navy">
          <input type="checkbox" className="h-4 w-4 accent-gold" checked={s.enabled} disabled={!s.has_key} onChange={(e) => setS({ ...s, enabled: e.target.checked })} />
          تفعيل الذكاء الاصطناعي
          {!s.has_key ? <span className="font-normal text-ink-muted">(احفظ المفتاح أولاً)</span> : null}
        </label>
        <div className="grid gap-4 sm:grid-cols-2">
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">النموذج :</span>
            <input dir="ltr" required maxLength={120} value={s.model} onChange={(e) => setS({ ...s, model: e.target.value })} className={inputCls} placeholder="meta-llama/llama-3.3-70b-instruct:free" />
            <span className="mt-1 block text-xs text-ink-muted">نماذج مجانية فقط: اسمها في openrouter.ai/models ينتهي بـ :free</span>
          </label>
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">النموذج الاحتياطي (مدفوع، اختياري) :</span>
            <input dir="ltr" maxLength={120} value={s.fallback_model ?? ''} onChange={(e) => setS({ ...s, fallback_model: e.target.value })} className={inputCls} placeholder="openai/gpt-4o-mini" />
            <span className="mt-1 block text-xs text-ink-muted">يُجرَّب فقط إن فشل المجاني في فهم الخلية. اتركه فارغاً فلا يُستعمل أي نموذج مدفوع.</span>
          </label>
          <label className="block">
            <span className="mb-1.5 block text-sm font-bold text-gold-700">الحد الأقصى للطلبات في الشهر :</span>
            <input type="number" min={0} max={100000} required value={s.monthly_limit} onChange={(e) => setS({ ...s, monthly_limit: Number(e.target.value) })} className={inputCls} />
            <span className="mt-1 block text-xs text-ink-muted">طلبات هذا الشهر : {s.used_this_month}</span>
          </label>
        </div>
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
              setTested(null);
              void test.run(() => keyApi('POST'), { onOk: (d) => setTested(d as unknown as Tested), refresh: false });
            }}
          >
            {test.busy ? 'جارٍ الاختبار…' : 'اختبار الاتصال'}
          </button>
        </div>
        <p className="text-xs text-ink-muted">«اختبار الاتصال» يستعمل المفتاح والنموذجين المحفوظين، ويرسل كلمة واحدة لكل نموذج بلا أي بيانات من النظام.</p>
        {test.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{test.error}</p> : null}
        {tested ? (
          <ul className="space-y-1 text-sm">
            {([['المجاني', tested.free], ['الاحتياطي المدفوع', tested.fallback]] as const).map(([label, r]) =>
              r ? (
                <li key={label} className={`font-bold ${r.ok ? 'text-ok-fg' : 'text-bad-fg'}`}>
                  {label} : {r.ok ? `ناجح (${r.model}، ${r.ms} ملّي ثانية)` : r.message}
                </li>
              ) : null,
            )}
          </ul>
        ) : null}
      </form>
    </div>
  );
}
