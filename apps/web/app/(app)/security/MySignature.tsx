'use client';

// «توقيعي» (spec/44، D126): رفع صورة التوقيع أو رسمه، ومعاينته لصاحبه وحده، وحذفه؛ وكل تغيير بكلمة المرور.
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { BRAND } from '@/lib/brand';

export interface MySignatureState { has: boolean; legacy: boolean; uploaded_at: string | null; disabled: boolean; disabled_reason: string | null; can_upload: boolean }

function DrawPad({ onChange }: { onChange: (b: Blob | null) => void }) {
  const ref = useRef<HTMLCanvasElement>(null);
  const drawing = useRef(false);
  const dirty = useRef(false);
  useEffect(() => {
    const c = ref.current!;
    const ctx = c.getContext('2d')!;
    ctx.lineWidth = 3; ctx.lineCap = 'round'; ctx.lineJoin = 'round'; ctx.strokeStyle = BRAND.navy;
  }, []);
  const pos = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return [((e.clientX - r.left) * e.currentTarget.width) / r.width, ((e.clientY - r.top) * e.currentTarget.height) / r.height] as const;
  };
  const finish = () => {
    if (!drawing.current) return;
    drawing.current = false;
    if (dirty.current) ref.current!.toBlob((b) => onChange(b), 'image/png');
  };
  return (
    <div className="space-y-2">
      <canvas
        ref={ref}
        width={600}
        height={220}
        aria-label="مساحة رسم التوقيع"
        className="w-full max-w-xl touch-none rounded-xl border-2 border-dashed border-gold bg-white"
        onPointerDown={(e) => { drawing.current = true; dirty.current = true; e.currentTarget.setPointerCapture(e.pointerId); const [x, y] = pos(e); const ctx = e.currentTarget.getContext('2d')!; ctx.beginPath(); ctx.moveTo(x, y); }}
        onPointerMove={(e) => { if (!drawing.current) return; const [x, y] = pos(e); const ctx = e.currentTarget.getContext('2d')!; ctx.lineTo(x, y); ctx.stroke(); }}
        onPointerUp={finish}
        onPointerLeave={finish}
      />
      <button type="button" className={btnGhost} onClick={() => { const c = ref.current!; c.getContext('2d')!.clearRect(0, 0, c.width, c.height); dirty.current = false; onChange(null); }}>
        مسح الرسم
      </button>
    </div>
  );
}

export function MySignature({ state }: { state: MySignatureState }) {
  const router = useRouter();
  const [mode, setMode] = useState<'view' | 'upload' | 'draw'>('view');
  const [blob, setBlob] = useState<Blob | null>(null);
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null);
  const [show, setShow] = useState(false);
  const [stamp, setStamp] = useState(0);

  if (!state.can_upload) return <p className="text-sm text-ink-muted">التوقيع للموظفين النشطين.</p>;

  async function save() {
    if (!blob) return;
    setBusy(true); setMsg(null);
    const fd = new FormData();
    fd.set('file', blob, blob.type === 'image/png' ? 'signature.png' : 'signature');
    fd.set('password', password);
    const res = await fetch('/api/v1/me/signature', { method: 'POST', body: fd });
    const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
    setBusy(false);
    if (!res.ok) { setMsg({ kind: 'error', text: j.message_ar ?? 'تعذّر الحفظ' }); return; }
    setMsg({ kind: 'success', text: 'حُفظ توقيعك' }); setMode('view'); setBlob(null); setPassword(''); setStamp(Date.now()); setShow(true);
    router.refresh();
  }
  async function remove() {
    const pw = window.prompt('لحذف توقيعك أدخل كلمة المرور:');
    if (!pw) return;
    setBusy(true); setMsg(null);
    const res = await fetch('/api/v1/me/signature', { method: 'DELETE', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ password: pw }) });
    const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
    setBusy(false);
    if (!res.ok) { setMsg({ kind: 'error', text: j.message_ar ?? 'تعذّر الحذف' }); return; }
    setMsg({ kind: 'success', text: 'حُذف توقيعك' }); setShow(false);
    router.refresh();
  }

  return (
    <div className="space-y-3">
      <p className="text-sm">
        {state.disabled ? (
          <span className="font-bold text-bad-fg">أوقفت الإدارة توقيعك{state.disabled_reason ? `: ${state.disabled_reason}` : ''}. ارفعه من جديد ليُستعمل.</span>
        ) : state.has ? (
          <span className="font-bold text-ok-fg">
            لك توقيع محفوظ{state.uploaded_at ? ` منذ ${new Date(state.uploaded_at).toLocaleDateString('ar-EG')}` : ''}
            {state.legacy ? ' (رفعته الإدارة سابقاً: راجعه أو ارفع توقيعك بنفسك)' : ''}.
          </span>
        ) : (
          <span className="font-bold text-gold-700">لا توقيع محفوظ بعد.</span>
        )}
      </p>
      {state.has && !state.disabled ? (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" className={btnGhost} onClick={() => setShow(!show)}>{show ? 'إخفاء المعاينة' : 'معاينة توقيعي'}</button>
          <button type="button" className={btnDanger} disabled={busy} onClick={() => void remove()}>حذف توقيعي</button>
        </div>
      ) : null}
      {show && state.has ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={`/api/v1/me/signature?t=${stamp}`} alt="توقيعي" className="max-h-40 rounded-xl border border-line bg-white p-2" draggable={false} onContextMenu={(e) => e.preventDefault()} />
      ) : null}
      <div className="flex flex-wrap gap-2">
        <button type="button" className={mode === 'upload' ? btnPrimary : btnGhost} onClick={() => { setMode('upload'); setBlob(null); }}>رفع صورة التوقيع</button>
        <button type="button" className={mode === 'draw' ? btnPrimary : btnGhost} onClick={() => { setMode('draw'); setBlob(null); }}>رسم التوقيع</button>
      </div>
      {mode !== 'view' ? (
        <div className="space-y-3 rounded-2xl border border-gold bg-gold-soft p-4">
          {mode === 'upload' ? (
            <Field label="صورة التوقيع" htmlFor="sig-file" hint="PNG بخلفية شفافة أفضل، حتى 2 م.ب. وقّع على ورقة بيضاء بقلم أزرق داكن أو أسود وصوّرها قريباً">
              <input id="sig-file" type="file" accept="image/png,image/webp,image/jpeg" className={inputCls} onChange={(e) => setBlob(e.target.files?.[0] ?? null)} />
            </Field>
          ) : (
            <DrawPad onChange={setBlob} />
          )}
          <Field label="كلمة المرور" htmlFor="sig-pw" hint="للتأكد أنك صاحب الحساب">
            <input id="sig-pw" type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} className={`${inputCls} max-w-xs`} />
          </Field>
          <div className="flex flex-wrap gap-2">
            <button type="button" className={btnPrimary} disabled={busy || !blob || !password} onClick={() => void save()}>{busy ? 'جارٍ الحفظ…' : 'حفظ توقيعي'}</button>
            <button type="button" className={btnGhost} onClick={() => { setMode('view'); setBlob(null); setPassword(''); }}>إلغاء</button>
          </div>
        </div>
      ) : null}
      {msg ? <Notice kind={msg.kind}>{msg.text}</Notice> : null}
    </div>
  );
}
