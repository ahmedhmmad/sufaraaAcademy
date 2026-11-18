'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Badge, btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { LETTER_DEFAULTS, letterBodyText, parseLetterBody, type LetterBlock } from '@/lib/letters';
import { useAction } from '@/lib/use-action';

interface Signer { user_id: string; name: string; title: string; signed_at: string | null; has_signature: boolean }
export interface Letter {
  id: string; kind: 'circular' | 'letter'; title: string; subject: string | null; addressee: string | null; greeting: string | null;
  body: LetterBlock[]; closing: string | null; issuer_line: string | null; status: 'draft' | 'issuing' | 'issued' | 'cancelled';
  ref_number: string | null; issued_on: string | null; hijri_date: string | null; verify_code: string | null; cancel_reason: string | null;
  access: 'manage' | 'view'; creator: string | null; signers: Signer[]; my_signature_pending: boolean;
  recipients: { name: string; read_at: string | null }[] | null; my_read_at: string | null; created_at: string;
}
export interface SignerOption { id: string; name: string; title: string; has_signature: boolean }
export interface CenterOpt { id: string; name: string }
export interface GroupOpt { id: string; name: string; centers: string[] }

const STATUS: Record<Letter['status'], { label: string; tone: 'gold' | 'navy' | 'green' | 'red' }> = {
  draft: { label: 'مسودة', tone: 'gold' }, issuing: { label: 'قيد الإصدار', tone: 'navy' }, issued: { label: 'صادر', tone: 'green' }, cancelled: { label: 'ملغى', tone: 'red' },
};
const KIND = { circular: 'تعميم', letter: 'كتاب' };

// ---------------------------------------------------------------- المحرّر
function Editor({ letter, options, onDone }: { letter: Letter | null; options: SignerOption[]; onDone: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [kind, setKind] = useState<Letter['kind']>(letter?.kind ?? 'circular');
  const [title, setTitle] = useState(letter?.title ?? LETTER_DEFAULTS.title);
  const [subject, setSubject] = useState(letter?.subject ?? '');
  const [addressee, setAddressee] = useState(letter?.addressee ?? '');
  const [greeting, setGreeting] = useState(letter?.greeting ?? LETTER_DEFAULTS.greeting);
  const [body, setBody] = useState(letter ? letterBodyText(letter.body) : '');
  const [closing, setClosing] = useState(letter?.closing ?? LETTER_DEFAULTS.closing);
  const [issuer, setIssuer] = useState(letter?.issuer_line ?? LETTER_DEFAULTS.issuer_line);
  const [signers, setSigners] = useState<{ user_id: string; title: string }[]>(letter?.signers.map((s) => ({ user_id: s.user_id, title: s.title })) ?? [{ user_id: '', title: '' }]);
  const blocks = parseLetterBody(body);
  const setSigner = (i: number, p: Partial<{ user_id: string; title: string }>) => setSigners(signers.map((s, k) => (k === i ? { ...s, ...p } : s)));
  const ready2 = title.trim().length >= 2 && blocks.length > 0 && signers.some((s) => s.user_id) && signers.every((s) => !s.user_id || s.title.trim().length >= 2);
  return (
    <div className="space-y-3 rounded-2xl border border-gold bg-gold-soft p-4">
      <div className="grid gap-3 sm:grid-cols-3">
        <Field label="النوع" htmlFor="lt-k">
          <select id="lt-k" value={kind} onChange={(e) => setKind(e.target.value as Letter['kind'])} className={inputCls}><option value="circular">تعميم</option><option value="letter">كتاب</option></select>
        </Field>
        <Field label="العنوان" htmlFor="lt-t"><input id="lt-t" value={title} onChange={(e) => setTitle(e.target.value)} className={inputCls} /></Field>
        <Field label="الموضوع" htmlFor="lt-s" hint="مثل: بشأن تثبيت أسماء العاملين"><input id="lt-s" value={subject} onChange={(e) => setSubject(e.target.value)} className={inputCls} /></Field>
        <Field label="المخاطَب" htmlFor="lt-a" hint="مثل: الإخوة والأخوات/ إدارات مراكز الدرداء"><input id="lt-a" value={addressee} onChange={(e) => setAddressee(e.target.value)} className={inputCls} /></Field>
        <Field label="التحية" htmlFor="lt-g"><input id="lt-g" value={greeting} onChange={(e) => setGreeting(e.target.value)} className={inputCls} /></Field>
        <Field label="جهة الإصدار" htmlFor="lt-i"><input id="lt-i" value={issuer} onChange={(e) => setIssuer(e.target.value)} className={inputCls} /></Field>
      </div>
      <Field label="نص الكتاب" htmlFor="lt-b" hint="سطر لكل فقرة. «أولًا: …» عنوان قسم، و«- » أو «1. » في أول السطر بند مرقّم، و«## » عنوان">
        <textarea id="lt-b" rows={12} value={body} onChange={(e) => setBody(e.target.value)} className={`${inputCls} min-h-64 leading-relaxed`} style={{ fontFamily: "'Times New Roman', Amiri, serif", fontSize: '15px' }} />
      </Field>
      <Field label="الختام" htmlFor="lt-c"><textarea id="lt-c" rows={2} value={closing} onChange={(e) => setClosing(e.target.value)} className={inputCls} /></Field>
      <div className="space-y-2">
        <p className="text-sm font-bold text-gold-700">الموقّعون (بالترتيب من اليمين) :</p>
        {signers.map((s, i) => (
          <div key={i} className="flex flex-wrap items-center gap-2">
            <select aria-label="الموقّع" value={s.user_id} className={`${inputCls} w-64`}
              onChange={(e) => { const o = options.find((x) => x.id === e.target.value); setSigner(i, { user_id: e.target.value, title: o?.title || s.title }); }}>
              <option value="">اختر من الموقع</option>
              {options.map((o) => <option key={o.id} value={o.id}>{o.name}{o.has_signature ? ' ✎' : ''}</option>)}
            </select>
            <input aria-label="الصفة" placeholder="الصفة (مثل: مدير الأكاديمية)" value={s.title} onChange={(e) => setSigner(i, { title: e.target.value })} className={`${inputCls} w-64`} />
            <button type="button" className={btnGhost} onClick={() => setSigners(signers.filter((_, k) => k !== i))}>إزالة</button>
          </div>
        ))}
        {signers.length < 6 ? <button type="button" className={btnGhost} onClick={() => setSigners([...signers, { user_id: '', title: '' }])}>إضافة موقّع</button> : null}
        <p className="text-xs text-ink-muted">✎ له توقيع محفوظ: يظهر في الكتاب إن اعتمد. تعديل الكتاب بعد الحفظ يُسقط التوقيعات ليعتمدها أصحابها من جديد.</p>
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !ready2}
          onClick={() => run(() => rpc('save_letter', {
            p_id: letter?.id ?? null, p_kind: kind, p_title: title, p_subject: subject, p_addressee: addressee, p_greeting: greeting,
            p_body: blocks, p_closing: closing, p_issuer_line: issuer, p_signers: signers.filter((x) => x.user_id),
          }), { success: 'حُفظت المسودة وأُبلغ الموقّعون', onOk: onDone })}>
          حفظ المسودة
        </button>
        <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {blocks.length ? (
        <div className="rounded-xl border border-line bg-white p-4" style={{ fontFamily: "'Times New Roman', Amiri, serif" }}>
          <p className="mb-2 text-xs font-bold text-gold-700">معاينة النص</p>
          <h3 className="text-center text-xl font-bold text-navy">{title}</h3>
          {subject ? <p className="text-center font-bold text-navy">{subject}</p> : null}
          {blocks.map((b, i) => (b.t === 'h' ? <p key={i} className="mt-2 font-bold text-navy">{b.x}</p> : b.t === 'li' ? <p key={i} className="ms-6">• {b.x}</p> : <p key={i}>{b.x}</p>))}
        </div>
      ) : null}
    </div>
  );
}

// ---------------------------------------------------------------- الإرسال تعميماً
function SendBox({ letter, centers, groups, amirCenters, isManager }: { letter: Letter; centers: CenterOpt[]; groups: GroupOpt[]; amirCenters: string[]; isManager: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  const allowed = isManager ? centers : centers.filter((c) => amirCenters.includes(c.id));
  const [sel, setSel] = useState<string[]>([]);
  const [mgmt, setMgmt] = useState(false);
  const toggle = (id: string) => setSel(sel.includes(id) ? sel.filter((x) => x !== id) : [...sel, id]);
  return (
    <div className="space-y-2 rounded-xl border border-line bg-navy-50 p-3 text-sm">
      <p className="font-bold text-navy">إرسال تعميماً إلى:</p>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnGhost} onClick={() => setSel(allowed.map((c) => c.id))}>مشرفو كل المراكز</button>
        {groups.filter((g) => isManager || g.centers.every((c) => amirCenters.includes(c))).map((g) => (
          <button key={g.id} type="button" className={btnGhost} onClick={() => setSel([...new Set([...sel, ...g.centers])])}>مراكز {g.name}</button>
        ))}
        <button type="button" className={btnGhost} onClick={() => setSel([])}>لا شيء</button>
      </div>
      <div className="flex flex-wrap gap-2">
        {allowed.map((c) => (
          <label key={c.id} className={`flex items-center gap-1.5 rounded-full border px-3 py-1 ${sel.includes(c.id) ? 'border-gold bg-white font-bold text-navy' : 'border-line bg-white'}`}>
            <input type="checkbox" checked={sel.includes(c.id)} onChange={() => toggle(c.id)} /> {c.name}
          </label>
        ))}
      </div>
      <label className="flex items-center gap-2 font-bold text-navy"><input type="checkbox" checked={mgmt} onChange={(e) => setMgmt(e.target.checked)} /> الإدارة (المدير، والمشرف العام، والسكرتير)</label>
      <button type="button" className={btnPrimary} disabled={busy || !ready || (!sel.length && !mgmt)}
        onClick={() => run(() => rpc<{ sent: number }>('send_letter', { p_id: letter.id, p_centers: sel, p_management: mgmt }), { success: 'أُرسل التعميم' })}>
        إرسال
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

// ---------------------------------------------------------------- بطاقة كتاب
function LetterCard(props: { letter: Letter; options: SignerOption[]; centers: CenterOpt[]; groups: GroupOpt[]; amirCenters: string[]; isManager: boolean; meId: string; onEdit: (l: Letter) => void }) {
  const { letter: l, onEdit } = props;
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [issuing, setIssuing] = useState(false);
  const [showSend, setShowSend] = useState(false);
  const st = STATUS[l.status];
  const manage = l.access === 'manage';
  const pdf = `/api/v1/letters/${l.id}/pdf`;

  async function issue() {
    if (!window.confirm(`إصدار «${l.title}» برقم وتاريخ اليوم؟ بعد الإصدار لا يُعدَّل، ويظهر توقيع من اعتمد فقط${l.signers.some((s) => !s.signed_at) ? ' (بعض الموقّعين لم يعتمدوا بعد)' : ''}.`)) return;
    setIssuing(true);
    try {
      const res = await fetch(`/api/v1/letters/${l.id}/issue`, { method: 'POST' });
      const j = (await res.json().catch(() => ({}))) as { message_ar?: string; ref_number?: string };
      if (!res.ok) window.alert(j.message_ar ?? 'تعذّر الإصدار');
      router.refresh();
    } finally {
      setIssuing(false);
    }
  }

  return (
    <div className="space-y-2 rounded-2xl border border-line bg-white p-4 shadow-card">
      <div className="flex flex-wrap items-center gap-2">
        <Badge tone={st.tone}>{st.label}</Badge>
        <span className="text-xs text-ink-muted">{KIND[l.kind]}</span>
        <b className="text-navy">{l.title}</b>
        {l.subject ? <span className="text-sm text-ink-muted">— {l.subject}</span> : null}
        {l.ref_number && l.status !== 'issuing' ? <span className="ms-auto text-xs font-bold text-gold-700" dir="ltr">{l.ref_number}</span> : null}
      </div>
      <div className="flex flex-wrap gap-2 text-xs">
        {l.signers.map((s) => (
          <span key={s.user_id} className={`rounded-full border px-2 py-0.5 ${s.signed_at ? 'border-ok-bd bg-ok-bg text-ok-fg' : 'border-line text-ink-muted'}`}>
            {s.title}: {s.name} {s.signed_at ? '✓ اعتمد' : '· لم يعتمد بعد'}
          </span>
        ))}
      </div>
      {l.status === 'cancelled' ? <p className="text-sm text-bad-fg">ملغى: {l.cancel_reason}</p> : null}
      {l.my_read_at === null && l.access === 'view' && l.status === 'issued' ? <Badge tone="gold">جديد: لم تطّلع عليه</Badge> : null}
      <div className="flex flex-wrap gap-2">
        {l.my_signature_pending && l.status === 'draft' ? (
          <button type="button" className={btnPrimary} disabled={busy || !ready}
            onClick={() => window.confirm(`اعتماد «${l.title}» بتوقيعك؟`) && run(() => rpc('sign_letter', { p_id: l.id }), { success: 'اعتمدت الكتاب' })}>
            اعتماد وتوقيع
          </button>
        ) : null}
        {l.status === 'draft' ? <a className={btnGhost} href={`/api/v1/letters/${l.id}/preview`} target="_blank" rel="noreferrer">معاينة PDF</a> : null}
        {manage && l.status === 'draft' ? (
          <>
            <button type="button" className={btnGhost} onClick={() => onEdit(l)}>تعديل</button>
            <button type="button" className={btnPrimary} disabled={issuing} onClick={() => void issue()}>{issuing ? 'جارٍ الإصدار…' : 'إصدار PDF مختوم'}</button>
            <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => window.confirm('حذف المسودة؟') && run(() => rpc('delete_letter', { p_id: l.id }), { success: 'حُذفت' })}>حذف</button>
          </>
        ) : null}
        {l.status === 'issued' || l.status === 'cancelled' ? (
          <>
            <a className={btnGhost} href={pdf} target="_blank" rel="noreferrer">فتح PDF</a>
            {l.verify_code ? <a className={btnGhost} href={`/verify/letter/${l.verify_code}`} target="_blank" rel="noreferrer">صفحة التحقق</a> : null}
          </>
        ) : null}
        {manage && l.status === 'issued' ? (
          <>
            <button type="button" className={btnGhost} onClick={() => setShowSend(!showSend)}>إرسال تعميماً</button>
            <button type="button" className={btnDanger} disabled={busy || !ready}
              onClick={() => { const r = window.prompt('سبب إلغاء الكتاب (يظهر في صفحة التحقق):'); if (r) void run(() => rpc('cancel_letter', { p_id: l.id, p_reason: r }), { success: 'أُلغي الكتاب' }); }}>
              إلغاء الكتاب
            </button>
          </>
        ) : null}
      </div>
      {showSend ? <SendBox letter={l} centers={props.centers} groups={props.groups} amirCenters={props.amirCenters} isManager={props.isManager} /> : null}
      {manage && l.recipients?.length ? (
        <details className="text-sm">
          <summary className="cursor-pointer font-bold text-navy">المستلمون ({l.recipients.length}) · اطّلع {l.recipients.filter((r) => r.read_at).length}</summary>
          <ul className="mt-1 grid gap-1 sm:grid-cols-2">
            {l.recipients.map((r) => <li key={r.name}>{r.read_at ? '✓' : '○'} {r.name} {r.read_at ? <span className="text-xs text-ink-muted">({r.read_at.slice(0, 10)})</span> : null}</li>)}
          </ul>
        </details>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export function LettersBoard(props: {
  letters: Letter[]; canWrite: boolean; isManager: boolean; amirCenters: string[]; options: SignerOption[]; centers: CenterOpt[]; groups: GroupOpt[]; meId: string; openId: string | null;
}) {
  const [editing, setEditing] = useState<Letter | null | 'new'>(null);
  const { letters } = props;
  const toSign = letters.filter((l) => l.my_signature_pending && l.status === 'draft');
  const drafts = letters.filter((l) => l.access === 'manage' && l.status === 'draft' && !toSign.includes(l));
  const issued = letters.filter((l) => l.status === 'issued' || l.status === 'issuing');
  const cancelled = letters.filter((l) => l.status === 'cancelled');
  const [allIssued, setAllIssued] = useState(false);
  const card = (l: Letter) => <LetterCard key={l.id} letter={l} {...props} onEdit={(x) => setEditing(x)} />;
  return (
    <section className="mb-6 space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <h2 className="text-lg font-extrabold text-navy">الكتب الرسمية والتعاميم</h2>
        <p className="text-sm text-ink-muted">تُنشأ هنا وتصدر PDF مختوماً على ورق الأكاديمية برقم وتاريخ ورمز تحقق، وتُرسل للمشرفين والإدارة.</p>
        {props.canWrite && !editing ? <button type="button" className={`${btnPrimary} ms-auto`} onClick={() => setEditing('new')}>كتاب جديد</button> : null}
      </div>
      {editing ? <Editor key={editing === 'new' ? 'new' : editing.id} letter={editing === 'new' ? null : editing} options={props.options} onDone={() => setEditing(null)} /> : null}
      {toSign.length ? <div className="space-y-2"><p className="text-sm font-bold text-gold-700">بانتظار توقيعك ({toSign.length})</p>{toSign.map(card)}</div> : null}
      {drafts.length ? <div className="space-y-2"><p className="text-sm font-bold text-gold-700">المسودات ({drafts.length})</p>{drafts.map(card)}</div> : null}
      {issued.length ? (
        <div className="space-y-2">
          <p className="text-sm font-bold text-gold-700">الصادرة والواردة ({issued.length})</p>
          {(allIssued ? issued : issued.slice(0, 5)).map(card)}
          {issued.length > 5 ? <button type="button" className={btnGhost} onClick={() => setAllIssued(!allIssued)}>{allIssued ? 'عرض الأحدث فقط' : `عرض الكل (${issued.length})`}</button> : null}
        </div>
      ) : null}
      {cancelled.length ? (
        <details className="rounded-2xl border border-line bg-white p-3">
          <summary className="cursor-pointer text-sm font-bold text-ink-muted">الكتب الملغاة ({cancelled.length})</summary>
          <div className="mt-2 space-y-2">{cancelled.map(card)}</div>
        </details>
      ) : null}
      {!letters.length && !editing ? <p className="text-sm text-ink-muted">لا كتب بعد.</p> : null}
    </section>
  );
}
