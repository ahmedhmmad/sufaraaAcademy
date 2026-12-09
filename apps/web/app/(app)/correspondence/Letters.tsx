'use client';

// الكتب والتعاميم ومحاضر الاجتماعات (D124، spec/43): قائمة خفيفة بصفحات من 20 لكل تبويب مع «المزيد»، والمحرّر والإرسال.
// القائمة لا تحمل نص الكتاب؛ يُجلب كاملاً (get_letter) عند «تعديل» أو عرض المستلمين.
import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { Badge, btnDanger, btnGhost, btnPrimary, Empty, Field, inputCls, Notice } from '@/components/ui';
import { letterWhatsapp, rpc, type Result } from '@/lib/client-api';
import dynamic from 'next/dynamic';
import { isNoticeKind, LETTER_DEFAULTS, LETTER_LIMITS, NOTICE_KINDS, NOTICE_TITLE, type LetterBlock, type NoticeKind, type NoticeMeta } from '@/lib/letters';
import { WarningTarget, type TargetOption } from './WarningTarget';
import { useAction } from '@/lib/use-action';
import { withHonorific } from '@/lib/honorific';
import { arabicIncludes } from '@/lib/arabic';

export type LetterGroup = 'letters' | 'minutes';
export type LetterTab = 'inbox' | 'outbox' | 'issued' | 'drafts' | 'cancelled';
type Kind = 'circular' | 'letter' | 'minutes' | NoticeKind;
type Status = 'draft' | 'issuing' | 'issued' | 'cancelled';

interface SignerLite { user_id: string; name: string; title: string; signed_at: string | null; honorific?: string | null }
/** صف القائمة المختصر (letters_page) */
export interface LetterLite {
  id: string; kind: Kind; title: string; subject: string | null; status: Status; ref_number: string | null; issued_on: string | null;
  verify_code: string | null; cancel_reason: string | null; created_at: string; meeting_date: string | null; access: 'manage' | 'view' | null;
  creator: string | null; target_name?: string | null; signing_requested_at?: string | null; signers: SignerLite[]; my_signature_pending: boolean; recipients_total: number; recipients_read: number; to_me: boolean; my_read_at: string | null;
}
export interface MinutesMeta {
  meeting_date?: string | null; start_time?: string | null; end_time?: string | null; place?: string | null;
  attendees?: { name: string; user_id?: string | null }[]; absentees?: { name: string }[]; agenda?: string[];
  decisions?: { x: string; owner?: string | null; due?: string | null }[];
}
/** الكتاب كاملاً (get_letter) */
interface LetterFull extends Omit<LetterLite, 'recipients_total' | 'recipients_read' | 'meeting_date' | 'to_me'> {
  addressee: string | null; greeting: string | null; body: LetterBlock[]; closing: string | null; issuer_line: string | null;
  meta: (MinutesMeta & NoticeMeta) | null; recipients: { name: string; read_at: string | null }[] | null;
}
export interface SignerOption { id: string; name: string; title: string; has_signature: boolean; honorific?: string | null }
export interface CenterOpt { id: string; name: string }
export interface GroupOpt { id: string; name: string; centers: string[] }
export interface PageData { items: LetterLite[]; has_more: boolean }

const STATUS: Record<Status, { label: string; tone: 'gold' | 'navy' | 'green' | 'red' }> = {
  draft: { label: 'مسودة', tone: 'gold' }, issuing: { label: 'قيد الإصدار', tone: 'navy' }, issued: { label: 'صادر', tone: 'green' }, cancelled: { label: 'ملغى', tone: 'red' },
};
const KIND: Record<Kind, string> = { circular: 'تعميم', letter: 'كتاب', minutes: 'محضر', ...NOTICE_TITLE };
const PAGE = 20;
const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Gaza' });
const lines = (s: string) => s.split('\n').map((x) => x.trim()).filter(Boolean);
const dateAr = (d: string) => new Date(`${d.slice(0, 10)}T00:00:00Z`).toLocaleDateString('ar-EG', { year: 'numeric', month: 'long', day: 'numeric', timeZone: 'UTC' });

async function loadFull(id: string): Promise<LetterFull | null> {
  const r = await rpc<LetterFull | null>('get_letter', { p_id: id });
  return r.ok ? r.data : null;
}

// ---------------------------------------------------------------- حقول المحضر
function MinutesFields({ meta, setMeta, options }: { meta: MinutesMeta; setMeta: (m: MinutesMeta) => void; options: SignerOption[] }) {
  const [free, setFree] = useState('');
  const att = meta.attendees ?? [];
  const decisions = meta.decisions ?? [];
  const set = (p: Partial<MinutesMeta>) => setMeta({ ...meta, ...p });
  const addAtt = (a: { name: string; user_id?: string | null }) => {
    if (!a.name.trim() || att.some((x) => (a.user_id ? x.user_id === a.user_id : x.name === a.name.trim()))) return;
    set({ attendees: [...att, { name: a.name.trim(), user_id: a.user_id ?? null }] });
  };
  const setDec = (i: number, p: Partial<{ x: string; owner: string; due: string }>) => set({ decisions: decisions.map((d, k) => (k === i ? { ...d, ...p } : d)) });
  return (
    <div className="space-y-3 rounded-xl border border-line bg-white p-3">
      <div className="grid gap-3 sm:grid-cols-4">
        <Field label="تاريخ الاجتماع" htmlFor="mn-d"><input id="mn-d" type="date" value={meta.meeting_date ?? ''} onChange={(e) => set({ meeting_date: e.target.value })} className={inputCls} /></Field>
        <Field label="من الساعة" htmlFor="mn-s"><input id="mn-s" type="time" value={meta.start_time ?? ''} onChange={(e) => set({ start_time: e.target.value })} className={inputCls} /></Field>
        <Field label="إلى الساعة" htmlFor="mn-e"><input id="mn-e" type="time" value={meta.end_time ?? ''} onChange={(e) => set({ end_time: e.target.value })} className={inputCls} /></Field>
        <Field label="المكان" htmlFor="mn-p" hint="أو «عن بُعد»"><input id="mn-p" value={meta.place ?? ''} onChange={(e) => set({ place: e.target.value })} className={inputCls} /></Field>
      </div>
      <div className="space-y-2">
        <p className="text-sm font-bold text-gold-700">الحاضرون ({att.length}) :</p>
        <div className="flex flex-wrap gap-2">
          {att.map((a, i) => (
            <span key={`${a.user_id ?? a.name}-${i}`} className="inline-flex items-center gap-1 rounded-full border border-line bg-navy-50 px-3 py-1 text-sm text-navy">
              {a.name}{a.user_id ? '' : ' (من خارج النظام)'}
              <button type="button" aria-label={`إزالة ${a.name}`} className="font-bold text-ink-muted hover:text-bad-fg" onClick={() => set({ attendees: att.filter((_, k) => k !== i) })}>×</button>
            </span>
          ))}
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <select aria-label="إضافة حاضر من الطاقم" value="" className={`${inputCls} w-64`}
            onChange={(e) => { const o = options.find((x) => x.id === e.target.value); if (o) addAtt({ name: withHonorific(o.name, o.honorific), user_id: o.id }); }}>
            <option value="">إضافة من الطاقم…</option>
            {options.filter((o) => !att.some((a) => a.user_id === o.id)).map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
          </select>
          <input aria-label="اسم حاضر من خارج النظام" placeholder="أو اكتب اسماً من خارج النظام" value={free} onChange={(e) => setFree(e.target.value)} className={`${inputCls} w-64`}
            onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); addAtt({ name: free }); setFree(''); } }} />
          <button type="button" className={btnGhost} disabled={!free.trim()} onClick={() => { addAtt({ name: free }); setFree(''); }}>إضافة</button>
        </div>
      </div>
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label="المعتذرون / الغائبون" htmlFor="mn-ab" hint="اسم في كل سطر">
          <textarea id="mn-ab" rows={3} value={(meta.absentees ?? []).map((a) => a.name).join('\n')} onChange={(e) => set({ absentees: e.target.value.split('\n').map((name) => ({ name })) })} className={inputCls} />
        </Field>
        <Field label="جدول الأعمال" htmlFor="mn-ag" hint="بند في كل سطر، يُرقَّم تلقائياً">
          <textarea id="mn-ag" rows={3} value={(meta.agenda ?? []).join('\n')} onChange={(e) => set({ agenda: e.target.value.split('\n') })} className={inputCls} />
        </Field>
      </div>
      <div className="space-y-2">
        <p className="text-sm font-bold text-gold-700">القرارات والتوصيات :</p>
        {decisions.map((d, i) => (
          <div key={i} className="flex flex-wrap items-center gap-2">
            <span className="w-6 text-center font-bold text-navy">{i + 1}</span>
            <input aria-label={`القرار ${i + 1}`} placeholder="نص القرار أو التوصية" value={d.x} onChange={(e) => setDec(i, { x: e.target.value })} className={`${inputCls} min-w-64 flex-1`} />
            <input aria-label="المسؤول" placeholder="المسؤول (اختياري)" value={d.owner ?? ''} onChange={(e) => setDec(i, { owner: e.target.value })} className={`${inputCls} w-48`} />
            <input aria-label="الموعد" type="date" value={d.due ?? ''} onChange={(e) => setDec(i, { due: e.target.value })} className={`${inputCls} w-40`} />
            <button type="button" className={btnGhost} onClick={() => set({ decisions: decisions.filter((_, k) => k !== i) })}>إزالة</button>
          </div>
        ))}
        <button type="button" className={btnGhost} onClick={() => set({ decisions: [...decisions, { x: '', owner: '', due: '' }] })}>إضافة قرار</button>
      </div>
    </div>
  );
}

/** تنظيف حقول المحضر قبل الحفظ: بلا أسطر فارغة ولا قيم فارغة */
function cleanMeta(m: MinutesMeta): MinutesMeta {
  return {
    meeting_date: m.meeting_date || null, start_time: m.start_time || null, end_time: m.end_time || null, place: m.place?.trim() || null,
    attendees: (m.attendees ?? []).filter((a) => a.name.trim()),
    absentees: (m.absentees ?? []).map((a) => ({ name: a.name.trim() })).filter((a) => a.name),
    agenda: lines((m.agenda ?? []).join('\n')),
    decisions: (m.decisions ?? []).filter((d) => d.x.trim()).map((d) => ({ x: d.x.trim(), owner: d.owner?.trim() || null, due: d.due || null })),
  };
}

// ---------------------------------------------------------------- المحرّر
// محرّر النص المباشر (spec/86) يُحمَّل في المتصفح فقط وعند فتح المحرّر
const BodyEditor = dynamic(() => import('./BodyEditor').then((m) => m.BodyEditor), {
  ssr: false,
  loading: () => <div className="h-96 animate-pulse rounded-xl border border-line bg-navy-50" aria-label="جارٍ تحميل المحرّر" />,
});

// D161 ب-6، ب-7: من يكتب بالتسلسل هو المُصدِر (بلا «جهة إصدار»)، والتعميم لمن يملك circulars.send
function Editor({ letter, group, options, onDone, hierarchyOnly = false, canCircular = true, canWarn = false, targets }: { letter: LetterFull | null; group: LetterGroup; options: SignerOption[]; onDone: () => void; hierarchyOnly?: boolean; canCircular?: boolean; canWarn?: boolean; targets: TargetOption[] }) {
  const { busy, error, ready, run } = useAction();
  const minutes = group === 'minutes';
  const [kind, setKind] = useState<Kind>(letter?.kind ?? (minutes ? 'minutes' : canCircular ? 'circular' : 'letter'));
  const [title, setTitle] = useState(letter?.title ?? (minutes ? 'محضر اجتماع' : LETTER_DEFAULTS.title));
  const [subject, setSubject] = useState(letter?.subject ?? '');
  const [addressee, setAddressee] = useState(letter?.addressee ?? '');
  const [greeting, setGreeting] = useState(letter?.greeting ?? LETTER_DEFAULTS.greeting);
  const [blocks, setBlocks] = useState<LetterBlock[]>(letter?.body ?? []);
  const [closing, setClosing] = useState(letter?.closing ?? (minutes ? '' : LETTER_DEFAULTS.closing));
  const [issuer, setIssuer] = useState(letter?.issuer_line ?? LETTER_DEFAULTS.issuer_line);
  const [meta, setMeta] = useState<MinutesMeta>(letter?.meta && Object.keys(letter.meta).length ? letter.meta : { meeting_date: today(), attendees: [], absentees: [], agenda: [], decisions: [] });
  const [signers, setSigners] = useState<{ user_id: string; title: string; honorific: string }[]>(
    letter?.signers.map((s) => ({ user_id: s.user_id, title: s.title, honorific: s.honorific ?? '' })) ??
      (minutes ? [{ user_id: '', title: 'رئيس الاجتماع', honorific: '' }, { user_id: '', title: 'مقرّر الاجتماع', honorific: '' }] : [{ user_id: '', title: '', honorific: '' }]),
  );
  // D266: التنبيه ولفت النظر لموظف يُختار من قائمة من دون الكاتب
  const noticeKind = isNoticeKind(kind) ? kind : null;
  const [target, setTarget] = useState<{ user_id: string; center_id: string }>({ user_id: letter?.meta?.target_user_id ?? '', center_id: letter?.meta?.center_id ?? '' });
  // العنوان الافتراضي يتبع النوع ما لم يكتب المستخدم عنواناً غيره
  const changeKind = (k: Kind) => {
    const auto = [LETTER_DEFAULTS.title, ...Object.values(NOTICE_TITLE)];
    if (auto.includes(title)) setTitle(isNoticeKind(k) ? NOTICE_TITLE[k] : LETTER_DEFAULTS.title);
    setKind(k);
  };
  const setSigner = (i: number, p: Partial<{ user_id: string; title: string; honorific: string }>) => setSigners(signers.map((s, k) => (k === i ? { ...s, ...p } : s)));
  const ready2 =
    title.trim().length >= 2 && blocks.length > 0 && blocks.length <= LETTER_LIMITS.blocks && signers.some((s) => s.user_id) && signers.every((s) => !s.user_id || s.title.trim().length >= 2) && (!minutes || !!meta.meeting_date) && (!noticeKind || !!target.user_id);
  const noun = minutes ? 'المحضر' : 'الكتاب';
  return (
    <div className="space-y-3 rounded-2xl border border-gold bg-gold-soft p-4">
      <p className="font-extrabold text-navy">{letter ? `تعديل ${noun}` : minutes ? 'محضر اجتماع جديد' : noticeKind ? `${NOTICE_TITLE[noticeKind]} جديد` : 'كتاب جديد'}</p>
      <div className="grid gap-3 sm:grid-cols-3">
        {minutes ? null : (
          <Field label="النوع" htmlFor="lt-k">
            <select id="lt-k" value={kind} onChange={(e) => changeKind(e.target.value as Kind)} className={inputCls}>
              {/* مسودة التنبيه لا تتحول كتاباً (القاعدة ترفض) */}
              {letter && isNoticeKind(letter.kind) ? null : <>{canCircular || kind === 'circular' ? <option value="circular">تعميم</option> : null}<option value="letter">كتاب</option></>}
              {canWarn || noticeKind ? NOTICE_KINDS.map((k) => <option key={k} value={k}>{NOTICE_TITLE[k]}</option>) : null}
            </select>
          </Field>
        )}
        <Field label="العنوان" htmlFor="lt-t"><input id="lt-t" value={title} onChange={(e) => setTitle(e.target.value)} className={inputCls} /></Field>
        <Field label={minutes ? 'موضوع الاجتماع' : 'الموضوع'} htmlFor="lt-s" hint={minutes ? 'مثل: اجتماع إدارات مراكز الدرداء' : 'مثل: بشأن تثبيت أسماء العاملين'}>
          <input id="lt-s" value={subject} onChange={(e) => setSubject(e.target.value)} className={inputCls} />
        </Field>
        {minutes ? null : (
          <>
            <Field label="المخاطَب" htmlFor="lt-a" hint={noticeKind ? 'اتركه فارغاً ليُكتب «الأخ/ اسم الموظف»' : 'مثل: الإخوة والأخوات/ إدارات مراكز الدرداء'}><input id="lt-a" value={addressee} onChange={(e) => setAddressee(e.target.value)} className={inputCls} /></Field>
            <Field label="التحية" htmlFor="lt-g"><input id="lt-g" value={greeting} onChange={(e) => setGreeting(e.target.value)} className={inputCls} /></Field>
            {hierarchyOnly ? null : <Field label="جهة الإصدار" htmlFor="lt-i"><input id="lt-i" value={issuer} onChange={(e) => setIssuer(e.target.value)} className={inputCls} /></Field>}
          </>
        )}
      </div>
      {minutes ? <MinutesFields meta={meta} setMeta={setMeta} options={options} /> : null}
      {noticeKind ? <WarningTarget label={NOTICE_TITLE[noticeKind]} targets={targets} value={target} onChange={setTarget} savedName={letter?.meta?.target_name ?? null} /> : null}
      <BodyEditor
        value={blocks}
        onChange={setBlocks}
        letterId={letter?.id ?? null}
        minutes={minutes}
        label={minutes ? 'المناقشات' : `نص ${noun}`}
        hint="اكتب ونسّق مباشرة كما في Word: حدّد الكلمات ثم اضغط زر التنسيق أو Ctrl+B للعريض وCtrl+U للتسطير وCtrl+E للتوسيط. «استيراد من ملف» يضع محتوى ملف Word أو Excel أو PDF جاهز، واللصق من Word يُبقي الفقرات والقوائم والجداول."
      />
      <Field label="الختام" htmlFor="lt-c" hint={minutes ? 'مثل: وانتهى الاجتماع في تمام الساعة السادسة مساءً' : undefined}>
        <textarea id="lt-c" rows={2} value={closing} onChange={(e) => setClosing(e.target.value)} className={inputCls} />
      </Field>
      <div className="space-y-2">
        <p className="text-sm font-bold text-gold-700">الموقّعون (بالترتيب من اليمين) :</p>
        {signers.map((s, i) => (
          <div key={i} className="flex flex-wrap items-center gap-2">
            <select aria-label="الموقّع" value={s.user_id} className={`${inputCls} w-64`}
              onChange={(e) => { const o = options.find((x) => x.id === e.target.value); setSigner(i, { user_id: e.target.value, title: minutes && s.title ? s.title : o?.title || s.title, honorific: o?.honorific ?? '' }); }}>
              <option value="">اختر من الموقع</option>
              {options.map((o) => <option key={o.id} value={o.id}>{o.name}{o.has_signature ? ' ✎' : ''}</option>)}
            </select>
            <input aria-label="اللقب" placeholder="اللقب (د.، الشيخ…)" value={s.honorific} maxLength={30} onChange={(e) => setSigner(i, { honorific: e.target.value })} className={`${inputCls} w-36`} />
            <input aria-label="الصفة" placeholder="الصفة (مثل: مدير الأكاديمية)" value={s.title} onChange={(e) => setSigner(i, { title: e.target.value })} className={`${inputCls} w-64`} />
            <button type="button" className={btnGhost} onClick={() => setSigners(signers.filter((_, k) => k !== i))}>إزالة</button>
          </div>
        ))}
        {signers.length < 6 ? <button type="button" className={btnGhost} onClick={() => setSigners([...signers, { user_id: '', title: '', honorific: '' }])}>إضافة موقّع</button> : null}
        <p className="text-xs text-ink-muted">✎ له توقيع محفوظ: يظهر في {noun} إن اعتمد. تعديل {noun} بعد الحفظ يُسقط التوقيعات ليعتمدها أصحابها من جديد.</p>
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !ready2}
          onClick={() => run(() => rpc('save_letter', {
            p_id: letter?.id ?? null, p_kind: minutes ? 'minutes' : kind, p_title: title, p_subject: subject,
            p_addressee: minutes ? null : addressee, p_greeting: minutes ? null : greeting, p_body: blocks, p_closing: closing,
            p_issuer_line: minutes || hierarchyOnly ? null : issuer, p_signers: signers.filter((x) => x.user_id),
            p_meta: minutes ? cleanMeta(meta) : noticeKind ? { target_user_id: target.user_id, center_id: target.center_id || null } : {},
          }), { success: 'حُفظت المسودة وأُبلغ الموقّعون', onOk: onDone })}>
          حفظ المسودة
        </button>
        <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button>
        {minutes && !meta.meeting_date ? <span className="self-center text-xs text-bad-fg">حدّد تاريخ الاجتماع</span> : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

// ---------------------------------------------------------------- الإرسال
function SendBox({ letter, centers, groups, amirCenters, isManager, waAuto }: { letter: LetterLite; centers: CenterOpt[]; groups: GroupOpt[]; amirCenters: string[]; isManager: boolean; waAuto: boolean }) {
  const { busy, error, done, ready, run, setDone } = useAction();
  const [wa, setWa] = useState(waAuto); // واتساب آلي عبر SendWhats (D133، إجابة المالك 1-أ: مختار افتراضياً)
  const allowed = isManager ? centers : centers.filter((c) => amirCenters.includes(c.id));
  // من يكتب بالتسلسل (D155): مستلموه بأسمائهم فقط من قائمة لا تضم غير من يحق له مخاطبته
  const hierarchyOnly = !isManager && !amirCenters.length;
  const [sel, setSel] = useState<string[]>([]);
  const [mgmt, setMgmt] = useState(false);
  const [attendees, setAttendees] = useState<{ id: string; name: string }[] | null>(null);
  const [toAtt, setToAtt] = useState(letter.kind === 'minutes');
  useEffect(() => {
    if (letter.kind !== 'minutes') return;
    void loadFull(letter.id).then((f) => setAttendees((f?.meta?.attendees ?? []).filter((a) => a.user_id).map((a) => ({ id: a.user_id as string, name: a.name }))));
  }, [letter.id, letter.kind]);
  // أشخاص بأعينهم من قائمة الطاقم (D131)
  const [people, setPeople] = useState<{ id: string; name: string; honorific: string | null; title: string | null; centers: string | null }[] | null>(null);
  const [picked, setPicked] = useState<string[]>([]);
  const [pq, setPq] = useState('');
  const notice = isNoticeKind(letter.kind);
  useEffect(() => { if (!notice) void rpc<typeof people>('letter_recipient_options').then((r) => setPeople(r.ok ? r.data ?? [] : [])); }, [notice]);
  const users = [...new Set([...(toAtt ? (attendees ?? []).map((a) => a.id) : []), ...picked])];
  const shownPeople = (people ?? []).filter((p) => !picked.includes(p.id) && pq.trim() && (arabicIncludes(p.name, pq) || arabicIncludes(p.centers, pq) || arabicIncludes(p.title, pq))).slice(0, 12);
  const toggle = (id: string) => setSel(sel.includes(id) ? sel.filter((x) => x !== id) : [...sel, id]);
  return (
    <div className="space-y-2 rounded-xl border border-line bg-navy-50 p-3 text-sm">
      <p className="font-bold text-navy">إرسال إلى:</p>
      {notice ? <p className="text-navy"><b>{letter.target_name}</b>، ومدير مركزه إن ورد في الورقة سطر «بواسطة».</p> : (<>
      {letter.kind === 'minutes' ? (
        <label className="flex items-center gap-2 font-bold text-navy">
          <input type="checkbox" checked={toAtt} onChange={(e) => setToAtt(e.target.checked)} />
          الحاضرون من الطاقم {attendees === null ? '…' : `(${attendees.length})`}
          {attendees?.length ? <span className="font-normal text-ink-muted">: {attendees.map((a) => a.name).join('، ')}</span> : null}
        </label>
      ) : null}
      {hierarchyOnly ? <p className="text-xs text-ink-muted">المستلمون بالتسلسل الإداري: من يحق لك مخاطبته فقط.</p> : (<>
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
      <label className="flex items-center gap-2 font-bold text-navy"><input type="checkbox" checked={mgmt} onChange={(e) => setMgmt(e.target.checked)} /> الإدارة (مدير الأكاديمية، والمشرف العام، والسكرتير، ومدير النظام)</label>
      </>)}
      <div className="space-y-2 rounded-xl border border-line bg-white p-2">
        <p className="font-bold text-navy">أشخاص بأسمائهم {picked.length ? `(${picked.length})` : ''}</p>
        {picked.length ? (
          <div className="flex flex-wrap gap-1.5">
            {picked.map((id) => { const p = people?.find((x) => x.id === id); return (
              <span key={id} className="inline-flex items-center gap-1 rounded-full border border-gold bg-gold-soft px-2.5 py-0.5 text-navy">
                {p ? withHonorific(p.name, p.honorific) : id}
                <button type="button" aria-label="إزالة" className="font-bold text-ink-muted" onClick={() => setPicked(picked.filter((x) => x !== id))}>×</button>
              </span>
            ); })}
          </div>
        ) : null}
        <input value={pq} onChange={(e) => setPq(e.target.value)} placeholder={people === null ? 'جارٍ تحميل الأسماء…' : 'ابحث بالاسم أو المركز أو الصفة…'} aria-label="بحث عن مستلم" className={`${inputCls} w-full`} />
        {shownPeople.length ? (
          <ul className="max-h-56 divide-y divide-line overflow-auto rounded-lg border border-line">
            {shownPeople.map((p) => (
              <li key={p.id}><button type="button" className="w-full px-3 py-1.5 text-start hover:bg-navy-50" onClick={() => { setPicked([...picked, p.id]); setPq(''); }}>
                <b className="text-navy">{withHonorific(p.name, p.honorific)}</b>{p.title || p.centers ? <span className="text-xs text-ink-muted"> · {[p.title, p.centers].filter(Boolean).join(' · ')}</span> : null}
              </button></li>
            ))}
          </ul>
        ) : null}
      </div>
      </>)}
      {waAuto ? (
        <label className="flex items-center gap-2 font-bold text-navy">
          <input type="checkbox" checked={wa} onChange={(e) => setWa(e.target.checked)} /> وإرسال رسالة واتساب للمستلمين
          <span className="font-normal text-ink-muted">(من رقم الأكاديمية، برابط صفحة الاطلاع)</span>
        </label>
      ) : null}
      <button type="button" className={btnPrimary} disabled={busy || !ready || (!notice && !sel.length && !mgmt && !users.length)}
        onClick={() => run(async (): Promise<Result<{ sent: number; note?: string }>> => {
          const r = await rpc<{ sent: number }>('send_letter', { p_id: letter.id, p_centers: sel, p_management: mgmt, p_users: users });
          if (!r.ok || !(waAuto && wa)) return r;
          const w = await letterWhatsapp(letter.id, 'new');
          const note = w.ok ? `، وأُرسلت رسالة واتساب إلى ${w.data.queued}${w.data.rejected ? ` (رقم غير صالح: ${w.data.rejected})` : ''}` : w.code === 'invalid_state' && /10 دقائق/.test(w.message) ? '' : `؛ لكن الواتساب: ${w.message}`;
          return { ok: true, data: { ...r.data, note } };
        }, { onOk: (d) => setDone(`أُرسل${(d as { note?: string }).note ?? ''}`) })}>
        إرسال
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

// ---------------------------------------------------------------- بطاقة
interface Ctx { tab: LetterTab; centers: CenterOpt[]; groups: GroupOpt[]; amirCenters: string[]; isManager: boolean; waAuto: boolean; onEdit: (id: string) => void }

function Recipients({ id }: { id: string }) {
  const [list, setList] = useState<LetterFull['recipients'] | undefined>(undefined);
  useEffect(() => { void loadFull(id).then((f) => setList(f?.recipients ?? null)); }, [id]);
  if (list === undefined) return <p className="mt-1 text-ink-muted">جارٍ التحميل…</p>;
  if (!list?.length) return <p className="mt-1 text-ink-muted">لا مستلمين.</p>;
  return (
    <ul className="mt-1 grid gap-1 sm:grid-cols-2">
      {list.map((r) => <li key={r.name}>{r.read_at ? '✓' : '○'} {r.name} {r.read_at ? <span className="text-xs text-ink-muted">({r.read_at.slice(0, 10)})</span> : null}</li>)}
    </ul>
  );
}

function LetterCard({ l, ctx }: { l: LetterLite; ctx: Ctx }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [issuing, setIssuing] = useState(false);
  const [showSend, setShowSend] = useState(false);
  const [showRec, setShowRec] = useState(false);
  const st = STATUS[l.status];
  const manage = l.access === 'manage';
  const unread = l.status === 'issued' && l.to_me && l.my_read_at === null;
  const noun = l.kind === 'minutes' ? 'المحضر' : 'الكتاب';

  // D214: إشعار داخل الموقع + واتساب للموقّعين برابط التوقيع
  async function requestSigning() {
    if (!window.confirm(`إرسال «${l.title}» للتوقيع؟ يصل للموقّعين إشعار ورسالة واتساب برابط التوقيع. (يمكنك الطباعة والإصدار دون توقيع)`)) return;
    setIssuing(true);
    try {
      const res = await fetch(`/api/v1/letters/${l.id}/request-signing`, { method: 'POST' });
      const j = (await res.json().catch(() => ({}))) as { message_ar?: string; whatsapp?: { configured: boolean; sent: number; error?: string } };
      if (!res.ok) window.alert(j.message_ar ?? 'تعذّر الإرسال للتوقيع');
      else if (j.whatsapp?.error) window.alert(`أُرسل للتوقيع وأُشعر الموقّعون في الموقع، لكن الواتساب لم يُرسل: ${j.whatsapp.error}`);
      else if (j.whatsapp && !j.whatsapp.configured) window.alert('أُرسل للتوقيع وأُشعر الموقّعون في الموقع (الواتساب غير مُعدّ على الخادم)');
      router.refresh();
    } finally {
      setIssuing(false);
    }
  }

  async function issue() {
    if (!window.confirm(`إصدار «${l.title}» برقم وتاريخ اليوم؟ بعد الإصدار لا يُعدَّل، ويظهر توقيع من اعتمد فقط${l.signers.some((s) => !s.signed_at) ? ' (بعض الموقّعين لم يعتمدوا بعد)' : ''}.`)) return;
    setIssuing(true);
    try {
      const res = await fetch(`/api/v1/letters/${l.id}/issue`, { method: 'POST' });
      const j = (await res.json().catch(() => ({}))) as { message_ar?: string };
      if (!res.ok) window.alert(j.message_ar ?? 'تعذّر الإصدار');
      router.refresh();
    } finally {
      setIssuing(false);
    }
  }

  return (
    <article className={`space-y-2 rounded-2xl border bg-white p-4 shadow-card ${unread ? 'border-gold' : 'border-line'}`}>
      <div className="flex flex-wrap items-center gap-2">
        <Badge tone={st.tone}>{st.label}</Badge>
        {l.kind !== 'minutes' ? <span className="text-xs text-ink-muted">{KIND[l.kind]}</span> : null}
        {unread ? <Badge tone="gold">جديد</Badge> : null}
        <b className="text-navy">{l.title}</b>
        {l.target_name ? <span className="text-sm font-bold text-gold-700">إلى: {l.target_name}</span> : null}
        {l.subject ? <span className="text-sm text-ink-muted">— {l.subject}</span> : null}
        {l.ref_number && l.status !== 'issuing' ? <span className="ms-auto text-xs font-bold text-gold-700" dir="ltr">{l.ref_number}</span> : null}
      </div>
      <p className="text-xs text-ink-muted">
        {l.meeting_date ? `الاجتماع: ${dateAr(l.meeting_date)} · ` : ''}
        {l.issued_on ? `صدر ${dateAr(l.issued_on)}` : `أُنشئ ${dateAr(l.created_at)}`}
        {l.creator ? ` · ${l.creator}` : ''}
        {manage && l.recipients_total ? ` · اطّلع ${l.recipients_read} من ${l.recipients_total}` : ''}
      </p>
      {l.status === 'draft' || ctx.tab !== 'inbox' ? (
        <div className="flex flex-wrap gap-1.5 text-xs">
          {l.signers.map((s) => (
            <span key={s.user_id} className={`rounded-full border px-2 py-0.5 ${s.signed_at ? 'border-ok-bd bg-ok-bg text-ok-fg' : 'border-line text-ink-muted'}`}>
              {s.title}: {withHonorific(s.name, s.honorific)} {s.signed_at ? '✓' : l.status === 'draft' && !l.signing_requested_at ? '' : '· لم يعتمد'}
            </span>
          ))}
        </div>
      ) : null}
      {l.status === 'cancelled' ? <p className="text-sm text-bad-fg">سبب الإلغاء: {l.cancel_reason}</p> : null}
      <div className="flex flex-wrap gap-2">
        {l.my_signature_pending && l.status === 'draft' ? (
          <button type="button" className={btnPrimary} disabled={busy || !ready}
            onClick={() => window.confirm(`اعتماد «${l.title}» بتوقيعك؟`) && run(() => rpc('sign_letter', { p_id: l.id }), { success: `اعتمدت ${noun}` })}>
            اعتماد وتوقيع
          </button>
        ) : null}
        {l.status === 'draft' ? <a className={btnGhost} href={`/api/v1/letters/${l.id}/preview`} target="_blank" rel="noreferrer">معاينة PDF</a> : null}
        {manage && l.status === 'draft' ? (
          <>
            <button type="button" className={btnGhost} onClick={() => ctx.onEdit(l.id)}>تعديل</button>
            {!l.signing_requested_at && l.signers.length ? (
              <button type="button" className={btnPrimary} disabled={issuing} onClick={() => void requestSigning()}>
                {issuing ? 'جارٍ الإرسال…' : 'إرسال للتوقيع'}
              </button>
            ) : null}
            {l.signing_requested_at ? <Badge tone="gold">أُرسل للتوقيع</Badge> : null}
            <button type="button" className={btnGhost} disabled={issuing} onClick={() => void issue()}>{issuing ? 'جارٍ الإصدار…' : 'إصدار PDF مختوم'}</button>
            <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => window.confirm('حذف المسودة؟') && run(() => rpc('delete_letter', { p_id: l.id }), { success: 'حُذفت' })}>حذف</button>
          </>
        ) : null}
        {l.status === 'issued' || l.status === 'cancelled' ? (
          <>
            <a className={unread ? btnPrimary : btnGhost} href={`/correspondence/read/${l.id}`}>{manage ? 'عرض ومتابعة الاطلاع' : unread ? 'اطّلع الآن' : 'عرض'}</a>
            <a className={btnGhost} href={`/api/v1/letters/${l.id}/pdf`} target="_blank" rel="noreferrer">PDF</a>
            {l.verify_code ? <a className={btnGhost} href={`/verify/letter/${l.verify_code}`} target="_blank" rel="noreferrer">صفحة التحقق</a> : null}
          </>
        ) : null}
        {manage && l.status === 'issued' ? (
          <>
            <button type="button" className={btnGhost} onClick={() => setShowSend(!showSend)}>إرسال</button>
            {l.recipients_total ? <button type="button" className={btnGhost} onClick={() => setShowRec(!showRec)}>المستلمون ({l.recipients_total})</button> : null}
            <button type="button" className={btnDanger} disabled={busy || !ready}
              onClick={() => { const r = window.prompt(`سبب إلغاء ${noun} (يظهر في صفحة التحقق):`); if (r) void run(() => rpc('cancel_letter', { p_id: l.id, p_reason: r }), { success: 'أُلغي' }); }}>
              إلغاء
            </button>
          </>
        ) : null}
      </div>
      {showSend ? <SendBox letter={l} centers={ctx.centers} groups={ctx.groups} amirCenters={ctx.amirCenters} isManager={ctx.isManager} waAuto={ctx.waAuto} /> : null}
      {showRec ? <div className="rounded-xl border border-line bg-navy-50 p-3 text-sm"><Recipients id={l.id} /></div> : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </article>
  );
}

const EMPTY: Record<LetterTab, string> = {
  inbox: 'لا شيء وارد إليك بعد.', outbox: 'لا شيء صادر بعد.', issued: 'لا محاضر صادرة بعد.', drafts: 'لا مسودات ولا شيء ينتظر توقيعك.', cancelled: 'لا شيء ملغى.',
};

/** قائمة التبويب: الصفحة الأولى من الخادم، و«المزيد» يجلب التالية؛ والمحرّر في تبويب المسودات */
export function LettersList(props: {
  group: LetterGroup; tab: LetterTab; q: string; initial: PageData; openNew: boolean; canWrite: boolean; isManager: boolean; amirCenters: string[]; hierarchyOnly?: boolean; canCircular?: boolean; canWarn?: boolean; targets?: TargetOption[];
  options: SignerOption[]; centers: CenterOpt[]; groups: GroupOpt[]; newHref: string; waAuto?: boolean;
}) {
  const router = useRouter();
  const [more, setMore] = useState<LetterLite[]>([]);
  const [hasMore, setHasMore] = useState(props.initial.has_more);
  const [loading, setLoading] = useState(false);
  const [editing, setEditing] = useState<LetterFull | 'new' | null>(props.openNew && props.canWrite ? 'new' : null);
  const [editErr, setEditErr] = useState<string | null>(null);
  // بعد أي إجراء يُعاد رسم الصفحة الأولى من الخادم، فتُصفَّر الصفحات الإضافية
  useEffect(() => { setMore([]); setHasMore(props.initial.has_more); }, [props.initial]);
  const items = [...props.initial.items, ...more.filter((m) => !props.initial.items.some((x) => x.id === m.id))];

  async function loadMore() {
    setLoading(true);
    const r = await rpc<PageData>('letters_page', { p_group: props.group, p_tab: props.tab, p_q: props.q || null, p_limit: PAGE, p_offset: items.length });
    setLoading(false);
    if (r.ok) { setMore([...more, ...r.data.items]); setHasMore(r.data.has_more); }
  }
  async function edit(id: string) {
    setEditErr(null);
    const f = await loadFull(id);
    if (f) { setEditing(f); window.scrollTo({ top: 0, behavior: 'smooth' }); } else setEditErr('تعذّر فتح المسودة');
  }
  const done = () => { setEditing(null); if (props.openNew) router.replace(props.newHref.replace('&new=1', '')); };
  const ctx: Ctx = { tab: props.tab, centers: props.centers, groups: props.groups, amirCenters: props.amirCenters, isManager: props.isManager, waAuto: !!props.waAuto, onEdit: (id) => void edit(id) };
  const toSign = props.tab === 'drafts' ? items.filter((l) => l.my_signature_pending) : [];
  const rest = props.tab === 'drafts' ? items.filter((l) => !l.my_signature_pending) : items;
  return (
    <div className="space-y-3">
      {editing ? <Editor key={editing === 'new' ? 'new' : editing.id} letter={editing === 'new' ? null : editing} group={props.group} options={props.options} onDone={done} hierarchyOnly={!!props.hierarchyOnly} canCircular={props.canCircular !== false} canWarn={!!props.canWarn} targets={props.targets ?? []} /> : null}
      {editErr ? <Notice kind="error">{editErr}</Notice> : null}
      {toSign.length ? (
        <div className="space-y-2">
          <p className="text-sm font-bold text-gold-700">بانتظار توقيعك ({toSign.length})</p>
          {toSign.map((l) => <LetterCard key={l.id} l={l} ctx={ctx} />)}
        </div>
      ) : null}
      {toSign.length && rest.length ? <p className="pt-2 text-sm font-bold text-gold-700">المسودات</p> : null}
      {rest.map((l) => <LetterCard key={l.id} l={l} ctx={ctx} />)}
      {!items.length && !editing ? <Empty>{props.q ? 'لا نتائج لهذا البحث.' : EMPTY[props.tab]}</Empty> : null}
      {hasMore ? (
        <div className="text-center">
          <button type="button" className={btnGhost} disabled={loading} onClick={() => void loadMore()}>{loading ? 'جارٍ التحميل…' : 'المزيد'}</button>
        </div>
      ) : null}
    </div>
  );
}
