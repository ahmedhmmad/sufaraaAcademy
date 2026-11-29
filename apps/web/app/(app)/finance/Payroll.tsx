'use client';

import { MonthSelect } from '@/components/MonthSelect';
import { PdfDownload } from '@/components/PdfDownload';
import { useEffect, useMemo, useState } from 'react';
import { Badge, btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { frequencyLabel, guessCenter, parsePayFile, type Frequency, type PayRow } from '@/lib/payroll/parse';
import { useAction } from '@/lib/use-action';
import type { Account } from './FinanceForms';

interface Item {
  id: string; name: string; has_account: boolean; center_id: string | null; center: string | null; section: string | null; job: string | null;
  frequency: string | null; qty: number; rate: number | null; base: number; allowances: number; bonuses: number; deductions: number; advance: number; net: number;
}
interface Run { id: string; year: number; month: number; currency: string; status: string; total: number; items: Item[] }
export interface PayLine {
  id: string; center_id: string; center: string; user_id: string | null; name: string; section: 'hifz' | 'course'; job: string | null; amount: number; currency: string;
  frequency: Frequency; every_months: number | null; start_month: string; active: boolean; note: string | null;
  usd_amount: number | null; local_amount: number | null; local_currency: string | null;
}
interface CenterOpt { id: string; name: string; currency: string; country: string }
interface Rate { country_code: string; pay_currency: string; paying_usd: boolean }
export interface PayrollData {
  runs: Run[]; lines: PayLine[]; centers: CenterOpt[]; rates: Rate[];
  staff: { id: string; name: string; centers: string[] }[];
  can_prepare: boolean; can_approve: boolean; can_pay: boolean;
}

const STATUS: Record<string, { label: string; tone: 'gold' | 'navy' | 'green' }> = {
  draft: { label: 'مسودة', tone: 'gold' },
  approved: { label: 'معتمد، بانتظار الصرف', tone: 'navy' },
  paid: { label: 'مصروف', tone: 'green' },
};
const SECTION: Record<string, string> = { hifz: 'التحفيظ', course: 'الدورات' };
const ITEM_FREQ: Record<string, string> = { monthly: 'شهري', every_n: 'دوري', per_graduate: 'لكل تخريج' };
const COUNTRY: Record<string, string> = { PS: 'فلسطين', EG: 'مصر' };
const fmt = (n: number) => Number(n).toLocaleString('en-US', { maximumFractionDigits: 2 });
const th = 'px-2 py-1.5 text-right text-xs font-bold text-navy';

/** تجميع حسب المركز ثم القسم، بترتيب الظهور */
function groupBy<T>(xs: T[], key: (x: T) => string): [string, T[]][] {
  const m = new Map<string, T[]>();
  for (const x of xs) m.set(key(x), [...(m.get(key(x)) ?? []), x]);
  return [...m.entries()];
}

// ---------------------------------------------------------------- عملة الصرف لكل بلد
function PayRates({ rates }: { rates: Rate[] }) {
  const { busy, error, done, ready, run } = useAction();
  return (
    <div className="space-y-2">
      {rates.map((r) => {
        const country = COUNTRY[r.country_code] ?? r.country_code;
        return (
          <div key={r.country_code} className="flex flex-wrap items-center gap-3 rounded-xl border border-line bg-navy-50 px-3 py-2 text-sm">
            <b className="text-navy">{country}</b>
            {r.paying_usd ? (
              <span>الصرف الآن <b>بالدولار</b> (قيمة كل بند بالدولار كما هي)</span>
            ) : (
              <span>الصرف بـ <b dir="ltr">{r.pay_currency}</b>: لكل بند مبلغ مقطوع ثابت، وقيمته بالدولار محفوظة بجانبه</span>
            )}
            {r.paying_usd ? (
              <button type="button" className={btnGhost} disabled={busy || !ready}
                onClick={() => window.confirm(`العودة إلى الصرف بـ ${r.pay_currency} في ${country}؟ تُستعاد المبالغ المقطوعة كما كانت.`) && run(() => rpc('set_pay_currency', { p_country: r.country_code, p_currency: r.pay_currency }), { success: `عاد الصرف إلى ${r.pay_currency}` })}>
                العودة إلى {r.pay_currency}
              </button>
            ) : (
              <button type="button" className={btnGhost} disabled={busy || !ready}
                onClick={() => window.confirm(`الصرف بالدولار في ${country}؟ يُصرف كل بند بقيمته بالدولار، وتُحفظ مبالغه المقطوعة للعودة إليها. البنود بلا قيمة دولار تبقى كما هي.`) && run(() => rpc<{ converted: number; without_usd: number }>('set_pay_currency', { p_country: r.country_code, p_currency: 'USD' }), { success: 'صار الصرف بالدولار' })}>
                الصرف بالدولار
              </button>
            )}
          </div>
        );
      })}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

// ---------------------------------------------------------------- نموذج بند
const EMPTY = { id: '', center: '', user: '', name: '', section: 'hifz', job: '', amount: '', usd: '', currency: '', frequency: 'monthly', every: '3', start: new Date().toISOString().slice(0, 7), active: true };
type Form = typeof EMPTY;
const fromLine = (l: PayLine): Form => ({
  id: l.id, center: l.center_id, user: l.user_id ?? '', name: l.name, section: l.section, job: l.job ?? '', amount: String(l.amount), usd: l.usd_amount == null ? '' : String(l.usd_amount), currency: l.currency,
  frequency: l.frequency, every: String(l.every_months ?? 3), start: l.start_month.slice(0, 7), active: l.active,
});

function LineForm({ data, initial, onDone }: { data: PayrollData; initial: Form; onDone: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [f, setF] = useState<Form>(initial);
  const set = (p: Partial<Form>) => setF({ ...f, ...p });
  const center = data.centers.find((c) => c.id === f.center);
  const staff = data.staff.filter((s) => !f.center || s.centers.includes(f.center));
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-3">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <Field label="المركز" htmlFor="pl-c">
          <select id="pl-c" value={f.center} className={inputCls} onChange={(e) => set({ center: e.target.value, currency: f.currency || (data.centers.find((c) => c.id === e.target.value)?.currency ?? '') })}>
            <option value="">اختر</option>
            {data.centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </Field>
        <Field label="الشخص" htmlFor="pl-u" hint="أو اكتب الاسم لمن ليس له حساب">
          <select id="pl-u" value={f.user} className={inputCls} onChange={(e) => set({ user: e.target.value, name: staff.find((s) => s.id === e.target.value)?.name ?? f.name })}>
            <option value="">بلا حساب في النظام</option>
            {staff.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </Field>
        <Field label="الاسم" htmlFor="pl-n"><input id="pl-n" value={f.name} disabled={!!f.user} onChange={(e) => set({ name: e.target.value })} className={inputCls} /></Field>
        <Field label="القسم" htmlFor="pl-s">
          <select id="pl-s" value={f.section} className={inputCls} onChange={(e) => set({ section: e.target.value })}>
            <option value="hifz">التحفيظ</option><option value="course">الدورات</option>
          </select>
        </Field>
        <Field label="العمل" htmlFor="pl-j"><input id="pl-j" value={f.job} placeholder="محفظ، مشرف ومحفظ، مراسلة…" onChange={(e) => set({ job: e.target.value })} className={inputCls} /></Field>
        <Field label="المبلغ" htmlFor="pl-a"><input id="pl-a" dir="ltr" inputMode="decimal" value={f.amount} onChange={(e) => set({ amount: e.target.value })} className={inputCls} /></Field>
        <Field label="القيمة بالدولار" htmlFor="pl-usd" hint="اختيارية: يُصرف بها إن عاد الصرف للدولار">
          <input id="pl-usd" dir="ltr" inputMode="decimal" value={(f.currency || center?.currency) === 'USD' ? f.amount : f.usd} disabled={(f.currency || center?.currency) === 'USD'} onChange={(e) => set({ usd: e.target.value })} className={inputCls} />
        </Field>
        <Field label="العملة" htmlFor="pl-cu"><input id="pl-cu" dir="ltr" value={f.currency || center?.currency || ''} onChange={(e) => set({ currency: e.target.value.toUpperCase() })} className={inputCls} /></Field>
        <Field label="طريقة الصرف" htmlFor="pl-f">
          <select id="pl-f" value={f.frequency} className={inputCls} onChange={(e) => set({ frequency: e.target.value })}>
            <option value="monthly">شهرياً</option><option value="every_n">كل عدة أشهر</option><option value="per_graduate">لكل تخريج</option>
          </select>
        </Field>
        {f.frequency === 'every_n' ? (
          <Field label="كل كم شهراً" htmlFor="pl-e"><input id="pl-e" dir="ltr" inputMode="numeric" value={f.every} onChange={(e) => set({ every: e.target.value })} className={inputCls} /></Field>
        ) : null}
        <Field label="البداية" htmlFor="pl-st" hint={f.frequency === 'every_n' ? 'أول صرف بعد مضي المدة من البداية' : undefined}>
          <MonthSelect id="pl-st" value={f.start} onChange={(v) => set({ start: v })} className={inputCls} />
        </Field>
        <label className="flex items-center gap-2 self-end pb-2 text-sm font-bold text-navy">
          <input type="checkbox" checked={f.active} onChange={(e) => set({ active: e.target.checked })} /> البند نشط
        </label>
      </div>
      <div className="flex gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !f.center || !(f.user || f.name.trim()) || f.amount === ''}
          onClick={() => run(() => rpc('save_pay_line', {
            p_id: f.id || null, p_center: f.center, p_user: f.user || null, p_payee_name: f.name, p_section: f.section, p_job: f.job,
            p_amount: Number(f.amount), p_currency: f.currency || center?.currency || null, p_frequency: f.frequency,
            p_every: f.frequency === 'every_n' ? Number(f.every) : null, p_start: `${f.start}-01`, p_active: f.active, p_note: null, p_usd_amount: f.usd === '' ? null : Number(f.usd),
          }), { success: 'حُفظ البند', onOk: onDone })}>
          حفظ البند
        </button>
        <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

// ---------------------------------------------------------------- بنود الرواتب
function PayLines({ data }: { data: PayrollData }) {
  const [editing, setEditing] = useState<Form | null>(null);
  const [center, setCenter] = useState('');
  const [showStopped, setShowStopped] = useState(false);
  const lines = data.lines.filter((l) => (!center || l.center_id === center) && (showStopped || l.active));
  const totals = (ls: PayLine[]) => groupBy(ls.filter((l) => l.active && l.frequency === 'monthly'), (l) => l.currency).map(([c, xs]) => `${fmt(xs.reduce((s, l) => s + Number(l.amount), 0))} ${c}`).join(' + ');
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-end gap-3">
        <Field label="المركز" htmlFor="pl-filter">
          <select id="pl-filter" value={center} onChange={(e) => setCenter(e.target.value)} className={`${inputCls} w-64`}>
            <option value="">كل المراكز</option>
            {data.centers.filter((c) => data.lines.some((l) => l.center_id === c.id)).map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </Field>
        <label className="flex items-center gap-2 pb-2 text-sm text-ink-muted"><input type="checkbox" checked={showStopped} onChange={(e) => setShowStopped(e.target.checked)} /> إظهار الموقوفة</label>
        {data.can_prepare && !editing ? <button type="button" className={btnPrimary} onClick={() => setEditing({ ...EMPTY, center })}>إضافة بند</button> : null}
      </div>
      {editing ? <LineForm key={editing.id || 'new'} data={data} initial={editing} onDone={() => setEditing(null)} /> : null}
      {lines.length === 0 ? <p className="text-sm text-ink-muted">لا بنود بعد: أضف بنداً أو استورد ملف الرواتب.</p> : null}
      {groupBy(lines, (l) => l.center).map(([cname, cl]) => (
        <div key={cname} className="overflow-x-auto rounded-xl border border-line">
          <div className="flex flex-wrap items-center gap-3 bg-navy-50 px-3 py-2">
            <b className="text-navy">{cname}</b>
            <span className="text-xs text-ink-muted">{cl.length} بنداً · الشهري: <span dir="ltr">{totals(cl) || '0'}</span></span>
          </div>
          <table className="w-full min-w-[44rem] text-sm">
            <thead className="bg-gold"><tr><th className={th}>القسم</th><th className={th}>الاسم</th><th className={th}>العمل</th><th className={th}>المبلغ</th><th className={th}>طريقة الصرف</th><th className={th}>البداية</th><th /></tr></thead>
            <tbody>
              {cl.map((l, i) => (
                <tr key={l.id} className={`border-t border-line ${i % 2 ? 'bg-navy-50' : ''} ${l.active ? '' : 'opacity-60'}`}>
                  <td className="px-2 py-1.5">{SECTION[l.section]}</td>
                  <td className="px-2 py-1.5 font-bold text-navy">{l.name} {l.user_id ? null : <Badge tone="amber">بلا حساب</Badge>} {l.active ? null : <Badge tone="gray">موقوف</Badge>}</td>
                  <td className="px-2 py-1.5">{l.job ?? '—'}</td>
                  <td className="px-2 py-1.5 tabular-nums" dir="ltr">
                    {fmt(l.amount)} {l.currency}
                    {l.currency !== 'USD' && l.usd_amount != null ? <span className="block text-xs text-ink-muted">≙ {fmt(l.usd_amount)} USD</span> : null}
                    {l.currency === 'USD' && l.local_amount != null ? <span className="block text-xs text-ink-muted">≙ {fmt(l.local_amount)} {l.local_currency}</span> : null}
                  </td>
                  <td className="px-2 py-1.5">{frequencyLabel(l.frequency, l.every_months)}</td>
                  <td className="px-2 py-1.5 tabular-nums" dir="ltr">{l.start_month.slice(0, 7)}</td>
                  <td className="px-2 py-1.5">{data.can_prepare ? <button type="button" className={btnGhost} onClick={() => setEditing(fromLine(l))}>تعديل</button> : null}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ))}
    </div>
  );
}

// ---------------------------------------------------------------- استيراد ملف الرواتب
interface Preview { rows: { row: number; status: 'match' | 'other_center' | 'not_found' | 'ambiguous'; other_centers: string | null; existing: boolean; start_month: string | null }[]; missing: { name: string; center: string }[] }
const PSTATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'red' }> = {
  match: { label: 'مطابق', tone: 'green' },
  other_center: { label: 'في مركز آخر', tone: 'gold' },
  not_found: { label: 'غير موجود في الموقع', tone: 'red' },
  ambiguous: { label: 'الاسم لأكثر من شخص: يُحفظ دون ربط بحساب', tone: 'gold' },
};

function ImportPayLines({ data }: { data: PayrollData }) {
  const { busy, error, done, ready, run } = useAction();
  const [rows, setRows] = useState<PayRow[]>([]);
  const [errors, setErrors] = useState<string[]>([]);
  const [map, setMap] = useState<Record<string, string>>({});
  const [preview, setPreview] = useState<Preview | null>(null);
  const fileCenters = useMemo(() => [...new Set(rows.map((r) => r.centerText))], [rows]);
  const payload = () => rows.map((r) => ({ row: r.row, center_id: map[r.centerText], section: r.section, name: r.name, job: r.job, amount: r.amount, currency: r.currency, frequency: r.frequency, every_months: r.every_months, usd_amount: r.usd_amount }));
  const mapped = fileCenters.length > 0 && fileCenters.every((c) => map[c]);

  async function onFile(file: File | undefined) {
    setPreview(null);
    if (!file) return;
    const res = await parsePayFile(file);
    if ('error' in res) { setErrors([res.error]); setRows([]); return; }
    setRows(res.rows);
    setErrors(res.errors);
    const m: Record<string, string> = {};
    for (const c of new Set(res.rows.map((r) => r.centerText))) m[c] = guessCenter(c, data.centers);
    setMap(m);
  }
  const byRow = new Map(preview?.rows.map((p) => [p.row, p]) ?? []);
  const counts = preview ? { match: preview.rows.filter((p) => p.status === 'match').length, other: preview.rows.filter((p) => p.status === 'other_center').length, nf: preview.rows.filter((p) => p.status === 'not_found').length } : null;

  return (
    <div className="space-y-3">
      <p className="text-sm text-ink-muted">ملف Excel بالأعمدة بالترتيب: المركز، القسم (تحفيظ/دورات)، الاسم، العمل، المبلغ، العملة، طريقة الصرف (شهرياً / كل 3 شهور / عند تخريج طالبة)، وعمود ثامن اختياري: القيمة بالدولار. تُعرض المقارنة بأسماء الموقع قبل الحفظ.</p>
      <input type="file" accept=".xlsx" aria-label="ملف الرواتب" onChange={(e) => void onFile(e.target.files?.[0])} className="text-sm" />
      {errors.length ? <Notice kind="error">{errors.join(' · ')}</Notice> : null}
      {fileCenters.length ? (
        <div className="grid gap-2 sm:grid-cols-2">
          {fileCenters.map((c) => (
            <label key={c} className="flex flex-wrap items-center gap-2 text-sm">
              <span className="font-bold text-gold-700">«{c}» في الملف = </span>
              <select value={map[c] ?? ''} onChange={(e) => { setMap({ ...map, [c]: e.target.value }); setPreview(null); }} className={`${inputCls} w-64`}>
                <option value="">اختر مركز الموقع</option>
                {data.centers.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
              </select>
            </label>
          ))}
        </div>
      ) : null}
      {rows.length ? (
        <div className="flex flex-wrap gap-2">
          <button type="button" className={btnGhost} disabled={busy || !ready || !mapped} onClick={() => run(() => rpc<Preview>('import_pay_lines', { p_rows: payload(), p_apply: false }), { onOk: setPreview, refresh: false })}>
            قارن بأسماء الموقع ({rows.length} سطراً)
          </button>
          {preview ? (
            <button type="button" className={btnPrimary} disabled={busy || !ready}
              onClick={() => run(() => rpc('import_pay_lines', { p_rows: payload(), p_apply: true }), { success: `حُفظت ${rows.length} بنود`, onOk: () => { setRows([]); setPreview(null); } })}>
              حفظ البنود
            </button>
          ) : null}
        </div>
      ) : null}
      {counts ? <p className="text-sm font-bold text-navy">مطابق {counts.match} · في مركز آخر {counts.other} · غير موجود {counts.nf} (يُحفظ باسمه بلا حساب) · في الموقع وليس في الملف {preview!.missing.length}</p> : null}
      {preview ? (
        <div className="overflow-x-auto rounded-xl border border-line">
          <table className="w-full min-w-[48rem] text-sm">
            <thead className="bg-gold"><tr><th className={th}>الصف</th><th className={th}>المركز</th><th className={th}>الاسم</th><th className={th}>العمل</th><th className={th}>المبلغ</th><th className={th}>الصرف</th><th className={th}>المقارنة</th></tr></thead>
            <tbody>
              {rows.map((r, i) => {
                const p = byRow.get(r.row);
                const st = p ? PSTATUS[p.status]! : null;
                return (
                  <tr key={r.row} className={`border-t border-line ${i % 2 ? 'bg-navy-50' : ''}`}>
                    <td className="px-2 py-1 tabular-nums">{r.row}</td>
                    <td className="px-2 py-1">{data.centers.find((c) => c.id === map[r.centerText])?.name}</td>
                    <td className="px-2 py-1 font-bold text-navy">{r.name}</td>
                    <td className="px-2 py-1">{r.job}</td>
                    <td className="px-2 py-1 tabular-nums" dir="ltr">{fmt(r.amount)} {r.currency}{r.usd_amount != null ? <span className="block text-xs text-ink-muted">≙ {fmt(r.usd_amount)} USD</span> : null}</td>
                    <td className="px-2 py-1">{frequencyLabel(r.frequency, r.every_months)}</td>
                    <td className="px-2 py-1">
                      {st ? <Badge tone={st.tone}>{st.label}</Badge> : null} {p?.other_centers ? <span className="text-xs text-ink-muted">({p.other_centers})</span> : null}
                      {p?.existing ? <span className="text-xs text-ink-muted"> · تحديث بند قائم</span> : null}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {preview.missing.length ? (
            <div className="border-t border-line bg-gold-soft p-3 text-sm">
              <b className="text-gold-700">في الموقع وليسوا في الملف : </b>
              {preview.missing.map((m) => `${m.name} (${m.center})`).join('، ')}
            </div>
          ) : null}
        </div>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

// ---------------------------------------------------------------- سطر في الكشف
function ItemRow({ item, editable, odd }: { item: Item; editable: boolean; odd: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [b, setB] = useState(String(item.bonuses));
  const [d, setD] = useState(String(item.deductions));
  const [q, setQ] = useState(String(item.qty));
  const perGrad = item.frequency === 'per_graduate';
  return (
    <tr className={`border-t border-line ${odd ? 'bg-navy-50' : ''}`}>
      <td className="px-2 py-1 font-bold text-navy">{item.name}</td>
      <td className="px-2 py-1">{item.job ?? '—'}</td>
      <td className="px-2 py-1 text-xs">{item.frequency ? ITEM_FREQ[item.frequency] : '—'}</td>
      <td className="px-2 py-1 tabular-nums">
        {perGrad && editable ? (
          <span className="flex items-center gap-1"><input aria-label="عدد التخريجات" dir="ltr" value={q} onChange={(e) => setQ(e.target.value)} className={`${inputCls} w-16`} /> × {fmt(item.rate ?? 0)}</span>
        ) : perGrad ? `${item.qty} × ${fmt(item.rate ?? 0)}` : fmt(Number(item.base) + Number(item.allowances))}
      </td>
      <td className="px-2 py-1">{editable ? <input aria-label="مكافأة" dir="ltr" value={b} onChange={(e) => setB(e.target.value)} className={`${inputCls} w-24`} /> : fmt(item.bonuses)}</td>
      <td className="px-2 py-1">{editable ? <input aria-label="خصم" dir="ltr" value={d} onChange={(e) => setD(e.target.value)} className={`${inputCls} w-24`} /> : fmt(item.deductions)}</td>
      <td className="px-2 py-1 tabular-nums">{fmt(item.advance)}</td>
      <td className="px-2 py-1 font-bold tabular-nums text-navy">{fmt(item.net)}</td>
      <td className="px-2 py-1">
        {editable ? (
          <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(async () => {
            if (perGrad && Number(q) !== Number(item.qty)) {
              const r = await rpc('set_payroll_item_qty', { p_item: item.id, p_qty: Number(q) });
              if (!r.ok) return r;
            }
            return rpc('set_payroll_item', { p_item: item.id, p_bonuses: Number(b), p_deductions: Number(d) });
          })}>حفظ</button>
        ) : null}
        {error ? <span className="block text-xs text-bad-fg">{error}</span> : null}
      </td>
    </tr>
  );
}

// ---------------------------------------------------------------- الراتب المتوقع
interface FLine { id: string; center: string; name: string; section: string; job: string | null; amount: number; currency: string; usd_amount: number | null; frequency: string; every_months: number | null; status: 'due' | 'not_due' | 'no_course' | 'course_ended' }
const FSTATUS: Record<string, string> = { not_due: 'ليس شهر استحقاقه', no_course: 'لا دورة قائمة له في المركز', course_ended: 'انتهت دورته' };
const nextMonth = () => { const d = new Date(); d.setDate(1); d.setMonth(d.getMonth() + 1); return d.toISOString().slice(0, 7); };

function Forecast() {
  const [month, setMonth] = useState(nextMonth());
  const [rows, setRows] = useState<FLine[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    setRows(null);
    setErr(null);
    void rpc<FLine[]>('payroll_forecast', { p_year: Number(month.slice(0, 4)), p_month: Number(month.slice(5)) }).then((r) => {
      if (live) (r.ok ? setRows(r.data ?? []) : setErr(r.message));
    });
    return () => { live = false; };
  }, [month]);
  const due = (rows ?? []).filter((r) => r.status === 'due');
  const fixed = due.filter((r) => r.frequency !== 'per_graduate');
  const perGrad = due.filter((r) => r.frequency === 'per_graduate');
  const out = (rows ?? []).filter((r) => r.status === 'no_course' || r.status === 'course_ended');
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-3 text-sm">
      <div className="flex flex-wrap items-end gap-3">
        <b className="text-navy">الرواتب المتوقعة لشهر</b>
        <MonthSelect ariaLabel="شهر التوقع" value={month} onChange={setMonth} className={`${inputCls} w-44`} />
        <span className="text-xs text-ink-muted">من البنود النشطة، ودورية كل بند، وقيام دورات المعلمين</span>
      </div>
      {err ? <Notice kind="error">{err}</Notice> : rows == null ? <p className="text-ink-muted">جارٍ الحساب…</p> : (
        <>
          <div className="flex flex-wrap gap-3">
            {groupBy(fixed, (r) => r.currency).map(([c, xs]) => (
              <div key={c} className="rounded-lg border border-line bg-white px-4 py-2">
                <div className="text-xs text-gold-700">المجموع المتوقع</div>
                <div className="text-lg font-extrabold text-navy" dir="ltr">{fmt(xs.reduce((s, r) => s + Number(r.amount), 0))} {c}</div>
                <div className="text-xs text-ink-muted">{xs.length} بنداً{c !== 'USD' && xs.some((r) => r.usd_amount != null) ? ` · ≙ ${fmt(xs.reduce((s, r) => s + Number(r.usd_amount ?? 0), 0))} USD` : ''}</div>
              </div>
            ))}
            {perGrad.length ? (
              <div className="rounded-lg border border-line bg-white px-4 py-2">
                <div className="text-xs text-gold-700">لكل تخريج (يُضاف حسب العدد)</div>
                {perGrad.map((r) => <div key={r.id} className="text-xs"><b className="text-navy">{r.name}</b> · <span dir="ltr">{fmt(r.amount)} {r.currency}</span> لكل متخرجة</div>)}
              </div>
            ) : null}
          </div>
          <div className="overflow-x-auto rounded-lg border border-line bg-white">
            <table className="w-full min-w-[36rem]">
              <thead className="bg-gold"><tr><th className={th}>المركز</th><th className={th}>التحفيظ</th><th className={th}>الدورات</th><th className={th}>المجموع</th></tr></thead>
              <tbody>
                {groupBy(fixed, (r) => `${r.center}|${r.currency}`).map(([k, xs], i) => {
                  const [cn, c] = k.split('|');
                  const sum = (s: string) => xs.filter((r) => r.section === s).reduce((a, r) => a + Number(r.amount), 0);
                  return (
                    <tr key={k} className={`border-t border-line ${i % 2 ? 'bg-navy-50' : ''}`}>
                      <td className="px-2 py-1 font-bold text-navy">{cn}</td>
                      <td className="px-2 py-1 tabular-nums" dir="ltr">{fmt(sum('hifz'))} {c}</td>
                      <td className="px-2 py-1 tabular-nums" dir="ltr">{fmt(sum('course'))} {c}</td>
                      <td className="px-2 py-1 font-bold tabular-nums text-navy" dir="ltr">{fmt(sum('hifz') + sum('course'))} {c}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          {out.length ? (
            <p className="text-xs"><b className="text-gold-700">لا تُصرف هذا الشهر (بنود دورات) : </b>{out.map((r) => `${r.name} (${r.center}): ${FSTATUS[r.status]}`).join('، ')}</p>
          ) : null}
        </>
      )}
    </div>
  );
}

// ---------------------------------------------------------------- الصفحة
const TABS = [['lines', 'بنود الرواتب'], ['import', 'استيراد ملف الرواتب'], ['runs', 'الكشوف الشهرية']] as const;

/** الرواتب (D119): بنود لكل شخص في كل مركز، ثم كشف شهري يجمع المستحق، ثم اعتماد، ثم صرف */
export function Payroll({ data, accounts }: { data: PayrollData; accounts: Account[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [tab, setTab] = useState<(typeof TABS)[number][0]>(data.lines.length ? 'runs' : 'lines');
  const currencies = [...new Set([...data.lines.filter((l) => l.active).map((l) => l.currency), ...accounts.filter((a) => a.subtype === 'treasury').map((a) => a.currency)])];
  const [cur, setCur] = useState(currencies[0] ?? '');
  const [period, setPeriod] = useState(new Date().toISOString().slice(0, 7));
  const [box, setBox] = useState<Record<string, string>>({});
  const [centerFilter, setCenterFilter] = useState('');
  const boxes = (c: string) => accounts.filter((a) => a.can_disburse && (a.subtype === 'treasury' || a.subtype === 'bank') && a.currency === c);

  return (
    <div className="space-y-4">
      {data.rates.length ? <PayRates rates={data.rates} /> : null}
      <div className="flex flex-wrap gap-2 border-b border-line pb-2">
        {TABS.filter(([k]) => k !== 'import' || data.can_prepare).map(([k, label]) => (
          <button key={k} type="button" onClick={() => setTab(k)}
            className={`rounded-full px-4 py-1.5 text-sm font-bold ${tab === k ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}>{label}</button>
        ))}
      </div>

      {tab === 'lines' ? <PayLines data={data} /> : null}
      {tab === 'import' ? <ImportPayLines data={data} /> : null}

      {tab === 'runs' ? (
        <div className="space-y-4">
          <Forecast />
          {data.can_prepare ? (
            <div className="flex flex-wrap items-end gap-3">
              <Field label="شهر الكشف" htmlFor="pr-m"><MonthSelect id="pr-m" value={period} onChange={setPeriod} className={inputCls} /></Field>
              <Field label="العملة" htmlFor="pr-c">
                <select id="pr-c" value={cur} onChange={(e) => setCur(e.target.value)} className={inputCls}>{currencies.map((c) => <option key={c}>{c}</option>)}</select>
              </Field>
              <button type="button" className={btnPrimary} disabled={busy || !ready || !period || !cur}
                onClick={() => run(() => rpc('prepare_payroll', { p_year: Number(period.slice(0, 4)), p_month: Number(period.slice(5)), p_currency: cur }), { success: 'أُعدّ الكشف' })}>
                إعداد كشف الشهر
              </button>
              <p className="w-full text-xs text-ink-muted">يجمع الكشف البنود الشهرية، وبنود «كل عدة أشهر» في شهر استحقاقها، وبنود «لكل تخريج» بعدد صفر تكتب فيه عدد المتخرجات.</p>
            </div>
          ) : null}
          {data.runs.length ? (
            <Field label="عرض مركز واحد" htmlFor="pr-cf">
              <select id="pr-cf" value={centerFilter} onChange={(e) => setCenterFilter(e.target.value)} className={`${inputCls} w-64`}>
                <option value="">كل المراكز</option>
                {data.centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </Field>
          ) : null}
          {data.runs.map((r) => {
            const st = STATUS[r.status]!;
            const t = box[r.id] ?? boxes(r.currency)[0]?.id ?? '';
            const items = r.items.filter((i) => !centerFilter || i.center_id === centerFilter);
            const editable = r.status === 'draft' && data.can_prepare;
            const q = `run=${r.id}${centerFilter ? `&center=${centerFilter}` : ''}`;
            return (
              <div key={r.id} className="rounded-xl border border-line p-3 text-sm">
                <div className="mb-2 flex flex-wrap items-center gap-3">
                  <b className="text-navy">كشف {r.year}-{String(r.month).padStart(2, '0')}</b>
                  <span dir="ltr" className="font-bold">{fmt(r.total)} {r.currency}</span>
                  <Badge tone={st.tone}>{st.label}</Badge>
                  <a className={btnGhost} href={`/payroll-print?${q}`} target="_blank" rel="noreferrer">PDF</a>
                  <PdfDownload path={`/payroll-print?${q}`} className={btnGhost} />
                  <a className={btnGhost} href={`/finance/payroll/excel?${q}`}>Excel</a>
                  {editable ? <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => window.confirm('حذف هذا الكشف (مسودة) لإعادة إعداده؟') && run(() => rpc('delete_payroll_run', { p_run: r.id }), { success: 'حُذف الكشف' })}>حذف المسودة</button> : null}
                  {r.status === 'draft' && data.can_approve ? <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('approve_payroll', { p_run: r.id }), { success: 'اعتُمد الكشف' })}>اعتماد الكشف</button> : null}
                  {r.status === 'approved' && data.can_pay ? (
                    <>
                      <select aria-label="الخزينة" value={t} onChange={(e) => setBox({ ...box, [r.id]: e.target.value })} className={`${inputCls} w-48`}>{boxes(r.currency).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select>
                      <button type="button" className={btnPrimary} disabled={busy || !ready || !t} onClick={() => run(() => rpc('pay_payroll', { p_run: r.id, p_treasury: t }), { success: 'صُرفت الرواتب' })}>صرف الرواتب</button>
                    </>
                  ) : null}
                </div>
                {groupBy(items, (i) => `${i.center ?? 'بلا مركز'}|${i.section ?? ''}`).map(([k, xs]) => {
                  const [cn, sec] = k.split('|');
                  return (
                    <div key={k} className="mb-3 overflow-x-auto rounded-lg border border-line">
                      <div className="flex items-center gap-3 bg-navy-50 px-3 py-1.5">
                        <b className="text-navy">{cn}</b>{sec ? <span className="text-xs text-gold-700">{SECTION[sec]}</span> : null}
                        <span className="ms-auto text-xs font-bold" dir="ltr">{fmt(xs.reduce((s, i) => s + Number(i.net), 0))} {r.currency}</span>
                      </div>
                      <table className="w-full min-w-[52rem]">
                        <thead className="bg-gold"><tr><th className={th}>الاسم</th><th className={th}>العمل</th><th className={th}>الصرف</th><th className={th}>المبلغ</th><th className={th}>مكافأة</th><th className={th}>خصم</th><th className={th}>قسط سلفة</th><th className={th}>الصافي</th><th /></tr></thead>
                        <tbody>{xs.map((i, n) => <ItemRow key={i.id} item={i} editable={editable} odd={n % 2 === 1} />)}</tbody>
                      </table>
                    </div>
                  );
                })}
              </div>
            );
          })}
        </div>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}


