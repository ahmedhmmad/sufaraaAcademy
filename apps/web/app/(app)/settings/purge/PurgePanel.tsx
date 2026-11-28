'use client';

// D196 (spec/83): خطوات الحذف بين تاريخين: (1) البنود والمدة والمرشّحات ← (2) المعاينة ← (3) نسخة Excel إلزامية
// ← (4) كلمة المرور وعبارة التأكيد ← (5) النتيجة. أي تعديل في المدخلات يعيد البدء من المعاينة.
import { useMemo, useState } from 'react';
import { Badge, Field, Notice, btnDanger, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { PURGE_CONFIRM, PURGE_KINDS, PURGE_KIND_AR, purgeParamsError, purgeRpcArgs, type PurgeKind, type PurgeParams, type PurgePreview } from '@/lib/purge';

interface Center { id: string; name: string }
interface Circle { id: string; name: string; center_id: string; active: boolean }
type Msg = { ok: boolean; text: string } | null;

const monthAr = (m: string) => m.replace('-', '/');

export function PurgePanel({ centers, circles }: { centers: Center[]; circles: Circle[] }) {
  const [kinds, setKinds] = useState<PurgeKind[]>([]);
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [center, setCenter] = useState('');
  const [circle, setCircle] = useState('');
  const [preview, setPreview] = useState<PurgePreview | null>(null);
  const [snapshot, setSnapshot] = useState<{ key: string; token: string } | null>(null);
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [busy, setBusy] = useState<'preview' | 'snapshot' | 'execute' | null>(null);
  const [msg, setMsg] = useState<Msg>(null);
  const [done, setDone] = useState<Record<string, number> | null>(null);

  const params: PurgeParams = { kinds, from, to, center: center || null, circle: circle || null };
  const circleOptions = useMemo(() => circles.filter((c) => !center || c.center_id === center), [circles, center]);
  const total = preview?.items.reduce((n, i) => n + i.count, 0) ?? 0;

  /** أي تعديل في المدخلات يلغي المعاينة والنسخة */
  function reset() {
    setPreview(null);
    setSnapshot(null);
    setConfirm('');
    setPassword('');
    setDone(null);
    setMsg(null);
  }

  function toggle(k: PurgeKind) {
    reset();
    setKinds((cur) => (cur.includes(k) ? cur.filter((x) => x !== k) : PURGE_KINDS.filter((x) => x === k || cur.includes(x))));
  }

  async function doPreview() {
    const bad = purgeParamsError(params);
    if (bad) return setMsg({ ok: false, text: bad });
    reset();
    setBusy('preview');
    const r = await rpc<PurgePreview>('admin_purge_preview', purgeRpcArgs(params));
    setBusy(null);
    if (!r.ok) return setMsg({ ok: false, text: r.message });
    setPreview(r.data);
  }

  async function doSnapshot() {
    setBusy('snapshot');
    setMsg(null);
    const res = await fetch('/api/v1/admin-purge/snapshot', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(params) });
    setBusy(null);
    if (!res.ok) {
      const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
      return setMsg({ ok: false, text: j.message_ar ?? 'تعذّر إعداد النسخة' });
    }
    const key = res.headers.get('x-purge-snapshot') ?? '';
    const token = res.headers.get('x-purge-token') ?? '';
    const blob = await res.blob();
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `نسخة-قبل-الحذف-${from}-${to}.xlsx`;
    a.click();
    URL.revokeObjectURL(url);
    if (token !== preview?.token) {
      setPreview(null);
      return setMsg({ ok: false, text: 'تغيّرت البيانات منذ المعاينة. أعد المعاينة ثم نزّل النسخة من جديد' });
    }
    setSnapshot({ key, token });
  }

  async function doExecute() {
    if (!snapshot) return;
    setBusy('execute');
    setMsg(null);
    const res = await fetch('/api/v1/admin-purge/execute', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ params, token: snapshot.token, snapshot: snapshot.key, confirm, password }),
    });
    setBusy(null);
    const j = (await res.json().catch(() => ({}))) as { message_ar?: string; code?: string; deleted?: Record<string, number> };
    if (!res.ok) {
      if (j.code === 'stale_preview') { setPreview(null); setSnapshot(null); }
      return setMsg({ ok: false, text: j.message_ar ?? 'تعذّر الحذف، ولم يُحذف شيء' });
    }
    setPassword('');
    setConfirm('');
    setPreview(null);
    setSnapshot(null);
    setDone(j.deleted ?? {});
  }

  return (
    <div className="space-y-5">
      {/* (1) البنود والمدة */}
      <div className="space-y-4 rounded-2xl border border-line bg-white p-5 shadow-card">
        <h2 className="text-base font-extrabold text-navy">1. ما يُحذف ومدته</h2>
        <fieldset>
          <legend className="mb-2 text-sm font-bold text-gold-700">البنود :</legend>
          <ul className="grid gap-2 md:grid-cols-2">
            {PURGE_KINDS.map((k) => (
              <li key={k}>
                <label className={`flex h-full cursor-pointer gap-3 rounded-xl border-[1.5px] p-3 transition ${kinds.includes(k) ? 'border-gold bg-gold-soft' : 'border-line hover:border-gold/60'}`}>
                  <input type="checkbox" className="mt-1 h-4 w-4 accent-navy" checked={kinds.includes(k)} onChange={() => toggle(k)} />
                  <span>
                    <span className="block text-sm font-extrabold text-navy">{PURGE_KIND_AR[k].label}</span>
                    <span className="mt-0.5 block text-xs leading-5 text-ink-muted">{PURGE_KIND_AR[k].hint}</span>
                  </span>
                </label>
              </li>
            ))}
          </ul>
        </fieldset>
        <div className="grid gap-4 md:grid-cols-4">
          <Field label="من تاريخ" htmlFor="purge-from">
            <input id="purge-from" type="date" className={inputCls} value={from} onChange={(e) => { reset(); setFrom(e.target.value); }} />
          </Field>
          <Field label="إلى تاريخ" htmlFor="purge-to" hint="المدة سنة واحدة على الأكثر">
            <input id="purge-to" type="date" className={inputCls} value={to} onChange={(e) => { reset(); setTo(e.target.value); }} />
          </Field>
          <Field label="المركز" htmlFor="purge-center">
            <select id="purge-center" className={inputCls} value={center} onChange={(e) => { reset(); setCenter(e.target.value); setCircle(''); }}>
              <option value="">كل المراكز</option>
              {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
          <Field label="الحلقة" htmlFor="purge-circle">
            <select id="purge-circle" className={inputCls} value={circle} onChange={(e) => { reset(); setCircle(e.target.value); }}>
              <option value="">كل الحلقات</option>
              {circleOptions.map((c) => <option key={c.id} value={c.id}>{c.name}{c.active ? '' : ' (غير نشطة)'}</option>)}
            </select>
          </Field>
        </div>
        <button type="button" className={btnPrimary} disabled={busy !== null} onClick={() => void doPreview()}>
          {busy === 'preview' ? 'جارٍ…' : 'معاينة ما سيُحذف'}
        </button>
      </div>

      {msg ? <Notice kind={msg.ok ? 'success' : 'error'}>{msg.text}</Notice> : null}
      {done ? (
        <Notice kind="success">
          تم الحذف وسُجّلت العملية في سجل التدقيق: {PURGE_KINDS.filter((k) => k in done).map((k) => `${PURGE_KIND_AR[k].label} ${done[k]}`).join('، ')}.
        </Notice>
      ) : null}

      {/* (2) المعاينة */}
      {preview ? (
        <div className="space-y-4 rounded-2xl border border-line bg-white p-5 shadow-card">
          <h2 className="text-base font-extrabold text-navy">2. المعاينة</h2>
          <div className="overflow-x-auto">
            <table className="w-full min-w-[560px] border-collapse text-sm">
              <thead>
                <tr className="bg-gold text-navy">
                  <th className="border border-navy/30 px-3 py-2 text-right">البند</th>
                  <th className="border border-navy/30 px-3 py-2">سيُحذف</th>
                  <th className="border border-navy/30 px-3 py-2">مستثنى (تقرير معتمد)</th>
                  <th className="border border-navy/30 px-3 py-2">الأشهر المستثناة</th>
                </tr>
              </thead>
              <tbody>
                {preview.items.map((i, n) => (
                  <tr key={i.kind} className={n % 2 ? 'bg-navy-50' : 'bg-white'}>
                    <td className="border border-navy/30 px-3 py-2 font-bold text-navy">
                      {PURGE_KIND_AR[i.kind].label}
                      {i.kind === 'enrollments' && i.active > 0 ? <span className="ms-2"><Badge tone="red">{i.active} نشط سيخرج من حلقته</Badge></span> : null}
                    </td>
                    <td className="border border-navy/30 px-3 py-2 text-center font-extrabold text-navy">{i.count}</td>
                    <td className="border border-navy/30 px-3 py-2 text-center">{i.excluded}</td>
                    <td className="border border-navy/30 px-3 py-2 text-center">{i.excluded_months.length ? i.excluded_months.map(monthAr).join('، ') : '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {total === 0 ? (
            <Notice kind="info">لا شيء يُحذف بهذه المدخلات.</Notice>
          ) : (
            <div className="space-y-4 border-t border-line pt-4">
              {/* (3) النسخة */}
              <div className="flex flex-wrap items-center gap-3">
                <h2 className="text-base font-extrabold text-navy">3. نسخة Excel قبل الحذف</h2>
                <button type="button" className={btnGhost} disabled={busy !== null} onClick={() => void doSnapshot()}>
                  {busy === 'snapshot' ? 'جارٍ الإعداد…' : snapshot ? 'نزّل النسخة مرة أخرى' : 'تنزيل النسخة (إلزامي)'}
                </button>
                {snapshot ? <Badge tone="green">النسخة محفوظة على الخادم</Badge> : null}
              </div>

              {/* (4) التأكيد */}
              {snapshot ? (
                <div className="space-y-3 rounded-xl border-[1.5px] border-bad-bd bg-bad-bg/40 p-4">
                  <h2 className="text-base font-extrabold text-bad-fg">4. تأكيد الحذف النهائي ({total} سجلاً)</h2>
                  <p className="text-sm text-ink">الحذف لا يُتراجع عنه من النظام؛ النسخة التي نزّلتها هي المرجع الوحيد لما حُذف.</p>
                  <div className="grid gap-4 md:grid-cols-2">
                    <Field label="كلمة مرورك" htmlFor="purge-password">
                      <input id="purge-password" type="password" autoComplete="current-password" className={inputCls} value={password} onChange={(e) => setPassword(e.target.value)} />
                    </Field>
                    <Field label={`اكتب «${PURGE_CONFIRM}»`} htmlFor="purge-confirm">
                      <input id="purge-confirm" className={inputCls} value={confirm} onChange={(e) => setConfirm(e.target.value)} />
                    </Field>
                  </div>
                  <button
                    type="button"
                    className={btnDanger}
                    disabled={busy !== null || !password || confirm.trim() !== PURGE_CONFIRM}
                    onClick={() => void doExecute()}
                  >
                    {busy === 'execute' ? 'جارٍ الحذف…' : 'احذف نهائياً'}
                  </button>
                </div>
              ) : null}
            </div>
          )}
        </div>
      ) : null}
    </div>
  );
}
