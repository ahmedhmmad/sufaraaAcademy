'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { FINANCE_CURRENCIES } from '@/lib/finance-workflows';
import { useAction } from '@/lib/use-action';

interface Row {
  name: string;
  quantity: string;
  unit: string;
  unit_price: string;
  note: string;
}
const EMPTY: Row = { name: '', quantity: '1', unit: '', unit_price: '', note: '' };

export interface RequestType {
  id: string;
  name: string;
}

export interface RequestInit {
  id: string;
  status: 'draft' | 'returned';
  type_id: string | null;
  department?: string | null;
  purchase_currency?: string | null;
  title: string;
  justification: string | null;
  needed_by: string | null;
  items: { name: string; quantity: number; unit: string | null; unit_price: number | null; note: string | null }[];
}

/** إنشاء طلبية جديدة (احتياج) أو إعادة تقديم طلبية أُعيدت للتعديل. الفرض في الخادم. */
export function RequestForm({ centers, types, initial }: { centers: { id: string; name: string }[]; types: RequestType[]; initial?: RequestInit }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(!!initial);
  const [rows, setRows] = useState<Row[]>(
    initial ? initial.items.map((i) => ({ name: i.name, quantity: String(i.quantity), unit: i.unit ?? '', unit_price: i.unit_price === null ? '' : String(i.unit_price), note: i.note ?? '' })) : [{ ...EMPTY }],
  );
  const set = (i: number, patch: Partial<Row>) => setRows((r) => r.map((x, k) => (k === i ? { ...x, ...patch } : x)));

  if (!open)
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        طلبية جديدة
      </button>
    );
  return (
    <Card title={initial ? (initial.status === 'returned' ? 'تعديل الطلبية وإعادة تقديمها' : 'تعديل المسودة') : 'طلبية جديدة (احتياج)'} className="w-full">
      <form
        className="space-y-4"
        onSubmit={async (e) => {
          e.preventDefault();
          // زر «حفظ مسودة» يحفظ بلا إرسال؛ والزر الرئيسي يرسل إلى مسار الاعتماد
          const submit = (e.nativeEvent as SubmitEvent).submitter?.getAttribute('value') !== 'draft';
          const f = new FormData(e.currentTarget);
          const items = rows
            .filter((r) => r.name.trim())
            .map((r) => ({ name: r.name.trim(), quantity: Number(r.quantity), unit: r.unit.trim() || null, unit_price: r.unit_price.trim() === '' ? null : Number(r.unit_price), note: r.note.trim() || null }));
          const common = { p_title: String(f.get('title')), p_justification: String(f.get('justification') ?? ''), p_needed_by: String(f.get('needed_by') ?? '') || null, p_items: items };
          const type = String(f.get('type') ?? '') || null;
          // D110-ب: قسم الطلبية يوصلها إلى رئيس القسم؛ يُضبط قبل الإرسال ليُقرأ عند إنشاء المسار
          const department = String(f.get('department') ?? '') || null;
          const currency = String(f.get('purchase_currency') ?? '') || null;
          if (initial)
            await run(
              async () => {
                if (type !== initial.type_id) {
                  const t = await rpc('set_request_type', { p_id: initial.id, p_type: type });
                  if (!t.ok) return t;
                }
                if (department !== (initial.department ?? null)) {
                  const d = await rpc('set_request_department', { p_id: initial.id, p_department: department });
                  if (!d.ok) return d;
                }
                if (currency !== (initial.purchase_currency ?? null)) {
                  const c = await rpc('set_purchase_currency', { p_id: initial.id, p_currency: currency });
                  if (!c.ok) return c;
                }
                return rpc('save_request', { p_id: initial.id, ...common, p_submit: submit });
              },
              { onOk: () => router.refresh() },
            );
          else
            await run(() => rpc<{ id: string }>('create_request', {
              p_center: String(f.get('center')), p_priority: String(f.get('priority')), ...common,
              p_type: type, p_department: department, p_currency: currency, p_submit: submit,
            }), {
              refresh: false,
              onOk: (r) => router.push(`/requests/${r.id}`),
            });
        }}
      >
        <div className="grid gap-3 sm:grid-cols-2">
          {initial ? null : (
            <Field label="المركز" htmlFor="rq-center">
              <select id="rq-center" name="center" required defaultValue={centers.length === 1 ? centers[0]!.id : ''} className={inputCls}>
                <option value="" disabled>
                  اختر المركز
                </option>
                {centers.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </Field>
          )}
          <Field label="نوع الطلبية" htmlFor="rq-type">
            <select id="rq-type" name="type" defaultValue={initial?.type_id ?? ''} className={inputCls}>
              <option value="">بلا نوع</option>
              {types.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.name}
                </option>
              ))}
            </select>
          </Field>
          <Field label="القسم" htmlFor="rq-dept" hint="تصل طلبية القسم إلى رئيسه إن كان في مسار الاعتماد">
            <select id="rq-dept" name="department" defaultValue={initial?.department ?? ''} className={inputCls}>
              <option value="">عامة (بلا قسم)</option>
              <option value="hifz">حلقات التحفيظ</option>
              <option value="course">الدورات</option>
            </select>
          </Field>
          <Field label="عملة الشراء" htmlFor="rq-currency" hint="تُصرف طلبية الشراء بسند وتُغلق بعد رفع الفاتورة">
            <select id="rq-currency" name="purchase_currency" defaultValue={initial?.purchase_currency ?? ''} className={inputCls}>
              <option value="">طلبية عامة</option>
              {FINANCE_CURRENCIES.map((c) => <option key={c}>{c}</option>)}
            </select>
          </Field>
          <Field label="عنوان الطلبية" htmlFor="rq-title">
            <input id="rq-title" name="title" required minLength={2} maxLength={200} defaultValue={initial?.title ?? ''} className={inputCls} />
          </Field>
          <Field label="مطلوبة قبل" htmlFor="rq-by">
            <input id="rq-by" name="needed_by" type="date" defaultValue={initial?.needed_by ?? ''} className={inputCls} />
          </Field>
          {initial ? null : (
            <Field label="الأولوية" htmlFor="rq-prio">
              <select id="rq-prio" name="priority" defaultValue="normal" className={inputCls}>
                <option value="normal">عادية</option>
                <option value="urgent">عاجلة</option>
              </select>
            </Field>
          )}
          <div className="sm:col-span-2">
            <Field label="المبرر" htmlFor="rq-why">
              <input id="rq-why" name="justification" maxLength={2000} defaultValue={initial?.justification ?? ''} className={inputCls} />
            </Field>
          </div>
        </div>

        <div>
          <div className="mb-2 text-sm font-bold text-primary-container">البنود المطلوبة</div>
          <div className="space-y-2">
            {rows.map((r, i) => (
              <div key={i} className="grid gap-2 rounded-xl border border-line bg-navy-50/40 p-2.5 sm:grid-cols-[1fr_6rem_7rem_7rem_auto]">
                <input value={r.name} onChange={(e) => set(i, { name: e.target.value })} placeholder="البند (مثل: مصاحف)" aria-label="البند" className={inputCls} />
                <input value={r.quantity} onChange={(e) => set(i, { quantity: e.target.value })} inputMode="decimal" dir="ltr" placeholder="الكمية" aria-label="الكمية" className={inputCls} />
                <input value={r.unit} onChange={(e) => set(i, { unit: e.target.value })} placeholder="الوحدة" aria-label="الوحدة" className={inputCls} />
                <input value={r.unit_price} onChange={(e) => set(i, { unit_price: e.target.value })} inputMode="decimal" dir="ltr" placeholder="السعر التقديري" aria-label="السعر التقديري للوحدة" className={inputCls} />
                <button type="button" className={btnGhost} onClick={() => setRows((x) => (x.length > 1 ? x.filter((_, k) => k !== i) : x))} disabled={rows.length === 1} aria-label="حذف البند">
                  حذف
                </button>
                <input value={r.note} onChange={(e) => set(i, { note: e.target.value })} placeholder="ملاحظة (اختيارية)" aria-label="ملاحظة" className={`${inputCls} sm:col-span-5`} />
              </div>
            ))}
          </div>
          <button type="button" className={`${btnGhost} mt-2`} onClick={() => setRows((r) => [...r, { ...EMPTY }])} disabled={rows.length >= 40}>
            إضافة بند
          </button>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button type="submit" value="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الحفظ…' : initial?.status === 'returned' ? 'إعادة التقديم' : 'إرسال للاعتماد'}
          </button>
          <button type="submit" value="draft" className={btnGhost} disabled={busy || !ready}>
            حفظ مسودة
          </button>
          {initial ? (
            <button
              type="button"
              className={btnDanger}
              disabled={busy || !ready}
              onClick={() => {
                if (confirm('إلغاء الطلبية نهائياً؟')) void run(() => rpc('cancel_request', { p_id: initial.id }), { onOk: () => router.refresh() });
              }}
            >
              إلغاء الطلبية
            </button>
          ) : (
            <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
              إلغاء
            </button>
          )}
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}

export interface ReviewItem {
  id: string;
  name: string;
  quantity: number;
  unit: string | null;
  unit_price: number | null;
  note: string | null;
  approved_quantity: number | null;
  approved_unit_price: number | null;
  approved_note: string | null;
}

/**
 * مراجعة المعتمِد (D89): البنود ظاهرة لكل معتمِد بقرار لكل بند (موافق، غير موافق، تغيير العدد والسعر)،
 * ثم اعتماد، أو إعادة للخطوة السابقة (المعتمِد الأدنى)، أو إعادة لصاحب الطلب، أو رفض. التعديلات تُحفظ قبل كل قرار.
 */
export function ReviewPanel({ requestId, items, canEdit, final, hasPrev }: { requestId: string; items: ReviewItem[]; canEdit: boolean; final: boolean; hasPrev: boolean }) {
  const router = useRouter();
  const { busy, error, ready, run, setError } = useAction();
  type Choice = 'ok' | 'no' | 'change';
  const [rows, setRows] = useState(
    items.map((i) => {
      const q = i.approved_quantity ?? i.quantity;
      const choice: Choice = q === 0 ? 'no' : q !== i.quantity || (i.approved_unit_price !== null && i.approved_unit_price !== i.unit_price) ? 'change' : 'ok';
      return { id: i.id, choice, q: String(q), p: String(i.approved_unit_price ?? i.unit_price ?? ''), n: i.approved_note ?? '' };
    }),
  );
  const [note, setNote] = useState('');
  const set = (k: number, patch: Partial<(typeof rows)[number]>) => setRows((r) => r.map((x, i) => (i === k ? { ...x, ...patch } : x)));
  const payload = () =>
    rows.map((r, k) => ({
      id: r.id,
      approved_quantity: r.choice === 'no' ? 0 : r.choice === 'ok' ? items[k]!.quantity : Number(r.q),
      approved_unit_price: r.choice === 'change' ? (r.p.trim() === '' ? null : Number(r.p)) : (items[k]!.approved_unit_price ?? items[k]!.unit_price),
      approved_note: r.n,
    }));

  async function decide(decision: 'approved' | 'returned' | 'returned_prev' | 'rejected') {
    if (decision !== 'approved' && note.trim().length < 3) {
      setError('اكتب ملاحظة القرار (3 أحرف فأكثر)');
      return;
    }
    await run(async () => {
      if (canEdit) {
        const u = await rpc('review_update_items', { p_id: requestId, p_items: payload() });
        if (!u.ok) return u;
      }
      return rpc('decide_request', { p_id: requestId, p_decision: decision, p_note: note });
    }, { onOk: () => router.refresh() });
  }

  return (
    <div className="space-y-4">
      <div className="overflow-x-auto rounded-xl border border-line">
        <table className="w-full min-w-[44rem] border-collapse text-sm">
          <thead className="bg-gold text-navy">
            <tr>
              {['البند', 'المطلوب', 'القرار', 'العدد المعتمد', 'السعر المعتمد', 'ملاحظة'].map((h) => (
                <th key={h} className="whitespace-nowrap px-3 py-2.5 text-right text-xs font-extrabold">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-line-soft">
            {items.map((it, k) => {
              const r = rows[k]!;
              return (
                <tr key={it.id} className={k % 2 ? 'bg-navy-50/60' : ''}>
                  <td className="px-3 py-2.5 font-bold text-navy">{it.name}</td>
                  <td className="px-3 py-2.5 text-xs text-ink-muted tabular-nums">
                    {it.quantity} {it.unit ?? ''}
                    {it.unit_price !== null ? ` × ${it.unit_price}` : ''}
                    {it.note ? <div>{it.note}</div> : null}
                  </td>
                  <td className="px-3 py-2">
                    <div className="flex gap-1" role="radiogroup" aria-label={`القرار على ${it.name}`}>
                      {(
                        [
                          ['ok', 'موافق'],
                          ['no', 'غير موافق'],
                          ['change', 'تغيير العدد'],
                        ] as const
                      ).map(([v, label]) => (
                        <button
                          key={v}
                          type="button"
                          role="radio"
                          aria-checked={r.choice === v}
                          disabled={!canEdit}
                          onClick={() => set(k, { choice: v })}
                          className={`rounded-lg border px-2 py-1 text-xs font-bold ${r.choice === v ? (v === 'no' ? 'border-bad-bd bg-bad-bg text-bad-fg' : 'border-gold bg-gold-soft text-navy') : 'border-line text-ink-muted'}`}
                        >
                          {label}
                        </button>
                      ))}
                    </div>
                  </td>
                  <td className="px-3 py-2">
                    {r.choice === 'change' ? (
                      <input value={r.q} onChange={(e) => set(k, { q: e.target.value })} inputMode="decimal" dir="ltr" aria-label={`العدد المعتمد لـ ${it.name}`} className={`${inputCls} w-24`} />
                    ) : (
                      <span className="tabular-nums">{r.choice === 'no' ? 0 : it.quantity}</span>
                    )}
                  </td>
                  <td className="px-3 py-2">
                    {r.choice === 'change' ? (
                      <input value={r.p} onChange={(e) => set(k, { p: e.target.value })} inputMode="decimal" dir="ltr" aria-label={`السعر المعتمد لـ ${it.name}`} className={`${inputCls} w-28`} />
                    ) : (
                      <span className="tabular-nums text-ink-muted">{it.approved_unit_price ?? it.unit_price ?? '—'}</span>
                    )}
                  </td>
                  <td className="px-3 py-2">
                    <input value={r.n} onChange={(e) => set(k, { n: e.target.value })} maxLength={500} disabled={!canEdit} aria-label={`ملاحظة ${it.name}`} className={`${inputCls} min-w-40`} />
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      <p className="text-xs text-ink-muted">قرارات البنود تُحفظ مع كل قرار وتنتقل مع الطلبية: يراها المعتمِد التالي، ومن تُعاد إليه. «غير موافق» يحذف البند من المعتمد.</p>
      <Field label="ملاحظة القرار" htmlFor="rv-note" hint="إلزامية عند الإعادة أو الرفض، وتظهر لمن تُعاد إليه">
        <input id="rv-note" value={note} onChange={(e) => setNote(e.target.value)} maxLength={2000} className={`${inputCls} w-full`} />
      </Field>
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => decide('approved')}>
          {busy ? '…' : final ? 'اعتماد نهائي' : 'اعتماد وإحالة للخطوة التالية'}
        </button>
        {hasPrev ? (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => decide('returned_prev')}>
            إعادة للخطوة السابقة بالتعديلات
          </button>
        ) : null}
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => decide('returned')}>
          إعادة لصاحب الطلب
        </button>
        <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => decide('rejected')}>
          رفض
        </button>
        {canEdit ? (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('review_update_items', { p_id: requestId, p_items: payload() }), { success: 'حُفظت التعديلات' })}>
            حفظ مؤقت
          </button>
        ) : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function FulfillButton({ requestId, status, purchase = false }: { requestId: string; status: 'approved' | 'in_execution'; purchase?: boolean }) {
  const { busy, error, ready, run } = useAction();
  return (
    <div className="space-y-2">
      <div className="flex flex-wrap gap-2">
        {status === 'approved' ? (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('start_request_execution', { p_id: requestId }))}>
            بدء التنفيذ
          </button>
        ) : null}
        {!purchase ? <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('mark_request_fulfilled', { p_id: requestId }))}>
          {busy ? '…' : 'تأكيد تنفيذ الطلبية'}
        </button> : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export interface Attachment {
  id: string;
  file_name: string;
  file_size: number;
}

/** مرفقات الطلبية: عرض لكل من يرى الطلبية، ورفع وحذف لصاحبها والطلبية مسودة أو مُعادة (الفرض في الخادم) */
export function Attachments({ requestId, items, canEdit }: { requestId: string; items: Attachment[]; canEdit: boolean }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function call(url: string, init: RequestInit2) {
    setBusy(true);
    setError(null);
    try {
      const res = await fetch(url, init);
      if (!res.ok) {
        const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
        setError(j.message_ar ?? 'تعذّر تنفيذ الطلب');
        return;
      }
      router.refresh();
    } catch {
      setError('تعذّر الاتصال بالخادم');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-3">
      {items.length ? (
        <ul className="divide-y divide-line rounded-xl border border-line text-sm">
          {items.map((a) => (
            <li key={a.id} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
              <a href={`/api/v1/request-attachments/${a.id}`} target="_blank" rel="noreferrer" className="font-bold text-navy hover:underline">
                {a.file_name}
              </a>
              <span className="flex items-center gap-3 text-xs text-ink-muted">
                <span className="tabular-nums">{Math.max(1, Math.round(a.file_size / 1024)).toLocaleString('ar-EG')} ك.ب</span>
                {canEdit ? (
                  <button type="button" className="font-bold text-bad-fg hover:underline" disabled={busy} onClick={() => void call(`/api/v1/request-attachments/${a.id}`, { method: 'DELETE' })}>
                    حذف
                  </button>
                ) : null}
              </span>
            </li>
          ))}
        </ul>
      ) : (
        <p className="text-sm text-ink-muted">لا مرفقات.</p>
      )}
      {canEdit && items.length < 10 ? (
        <form
          className="flex flex-wrap items-center gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            void call(`/api/v1/requests/${requestId}/attachments`, { method: 'POST', body: new FormData(e.currentTarget) });
          }}
        >
          <input type="file" name="file" required accept=".pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.webp" aria-label="ملف المرفق" className="text-sm" />
          <button type="submit" className={btnGhost} disabled={busy}>
            {busy ? 'جارٍ الرفع…' : 'رفع مرفق'}
          </button>
          <span className="text-xs text-ink-muted">عرض سعر أو صورة أو فاتورة، حتى 15 م.ب</span>
        </form>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
type RequestInit2 = globalThis.RequestInit;
