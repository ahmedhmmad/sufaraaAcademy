'use client';

import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, Card, inputCls, Notice } from '@/components/ui';
import { createSupabaseBrowser } from '@/lib/supabase/client';

export interface Candidate {
  student_id: string;
  full_name: string;
  birth_date: string | null;
  center_name: string;
  same_center: boolean;
  circle: string | null;
  match: 'id' | 'exact' | 'spacing' | 'first_last';
}
export interface ReviewItem {
  id: string;
  row_no: number;
  category: 'other_center' | 'similar' | 'ambiguous' | 'id_taken' | 'no_id' | 'account_failed' | 'held';
  reason: string | null;
  display: {
    full_name: string;
    birth_date: string | null;
    gender: 'm' | 'f' | null;
    center_name: string;
    id_last4: string | null;
    whatsapp_last4: string | null;
    program: string | null;
    teacher: string | null;
    joined_at: string | null;
    warnings: string[];
  };
  candidates: Candidate[];
}

const CATEGORY: Record<ReviewItem['category'], { label: string; tone: 'gold' | 'red' | 'info' | 'gray'; hint: string }> = {
  other_center: { label: 'موجود في مركز آخر', tone: 'gold', hint: 'الأرجح أنه الطالب نفسه المسجَّل في مركز آخر. اربطه به ليُحدَّث دون نقله من مركزه، أو أنشئ طالباً جديداً إن كان شخصاً آخر.' },
  similar: { label: 'يشبه طالباً قائماً', tone: 'gold', hint: 'اسم قريب من طالب قائم (إملاء أو اسم أقصر أو ميلاد ناقص أو بخطأ). قارن البطاقتين: إن كان الشخص نفسه فاربطه (يُملأ الميلاد الناقص من الملف)، وإلا أنشئ طالباً جديداً.' },
  ambiguous: { label: 'يطابق أكثر من طالب', tone: 'red', hint: 'الاسم يطابق أكثر من طالب في المركز ولا ميلاد يحسم. اختر الطالب الصحيح، وصحّح الميلاد في الصندوق إن لزم.' },
  id_taken: { label: 'الهوية لطالب آخر', tone: 'red', hint: 'رقم الهوية مسجَّل لطالب آخر. إن كان هو نفسه فاربطه، وإلا صحّح الرقم في الصندوق (قد يكون خطأ إدخال).' },
  no_id: { label: 'بلا هوية صالحة', tone: 'red', hint: 'لا يمكن إنشاء حساب بلا هوية لأنها اسم الدخول. اكتب الرقم (9 أو 14 خانة) ثم أنشئ الحساب، أو اربطه بطالب قائم.' },
  account_failed: { label: 'تعذّر إنشاء الحساب', tone: 'red', hint: 'غالباً رقم الهوية مسجَّل اسم دخول لحساب آخر (كمعلم). صحّح الرقم في الصندوق، أو اربطه بطالب قائم.' },
  held: { label: 'محجوز للمراجعة', tone: 'gold', hint: 'حُجز بقرار المشغّل لشبهه بطالب قائم. قارن واحسم.' },
};
const MATCH_LABEL: Record<Candidate['match'], string> = { id: 'الهوية نفسها', exact: 'الاسم نفسه', spacing: 'الاسم نفسه بفرق مسافات', first_last: 'الاسم الأول والأخير' };

async function post(body: Record<string, unknown>): Promise<{ ok: boolean; status: number; json: Record<string, unknown> }> {
  const { data } = await createSupabaseBrowser().auth.getSession();
  const token = data.session?.access_token;
  if (!token) return { ok: false, status: 401, json: { message: 'انتهت الجلسة: أعد الدخول' } };
  const res = await fetch('/api/v1/import/review', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` }, body: JSON.stringify(body) });
  return { ok: res.ok, status: res.status, json: (await res.json().catch(() => ({}))) as Record<string, unknown> };
}

function ReviewCard({ item, onDone }: { item: ReviewItem; onDone: () => void }) {
  const cat = CATEGORY[item.category];
  const d = item.display;
  const [target, setTarget] = useState<string>(item.candidates.length === 1 ? item.candidates[0]!.student_id : '');
  const [birth, setBirth] = useState(d.birth_date ?? '');
  const [gender, setGender] = useState<string>(d.gender ?? '');
  const [nid, setNid] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<{ text: string; password?: string; username?: string } | null>(null);
  const [confirmCreate, setConfirmCreate] = useState(false);

  async function act(action: 'link' | 'create' | 'skip') {
    setBusy(true);
    setError(null);
    const r = await post({
      review_id: item.id,
      action,
      ...(action === 'link' ? { target } : {}),
      ...(action !== 'skip' && birth && birth !== (d.birth_date ?? '') ? { birth_date: birth } : {}),
      ...(action !== 'skip' && gender && gender !== (d.gender ?? '') ? { gender } : {}),
      ...(action !== 'skip' && nid.trim() ? { national_id: nid.trim() } : {}),
    });
    setBusy(false);
    if (!r.ok) return setError(typeof r.json.message === 'string' ? r.json.message : `تعذّر التنفيذ (${r.status})`);
    if (action === 'skip') setDone({ text: 'تُخطّي' });
    else if (action === 'link') setDone({ text: 'رُبط بالطالب القائم وحُدِّثت بياناته' });
    else setDone({ text: 'أُنشئ حساب الطالب وحُدِّثت بياناته', password: String(r.json.temporary_password ?? ''), username: String(r.json.username ?? '') });
    onDone();
  }

  if (done) {
    return (
      <Card title={`${d.full_name} — ${done.text}`} accent>
        {done.password ? (
          <Notice kind="success">
            اسم الدخول: <b dir="ltr">{done.username}</b> — كلمة المرور المؤقتة (الافتراضية، تُلزَم بتغييرها عند أول دخول): <b dir="ltr">{done.password}</b>. لا تُعرض مرة أخرى.
          </Notice>
        ) : (
          <p className="text-sm text-ink-muted">تمّ الحسم وسُجّل في التدقيق.</p>
        )}
      </Card>
    );
  }

  return (
    <Card title={`${d.full_name}`}>
      <div className="mb-3 flex flex-wrap items-center gap-2 text-sm">
        <Badge tone={cat.tone}>{cat.label}</Badge>
        <Badge tone="gray">{d.center_name}</Badge>
        <Badge tone="gray">الصف {item.row_no} في الملف</Badge>
      </div>
      <Notice>{cat.hint}</Notice>
      {item.reason ? <p className="mt-2 text-xs text-ink-muted">سبب الحجز: {item.reason}</p> : null}

      <div className="mt-4 grid gap-4 lg:grid-cols-2">
        <div>
          <h4 className="mb-2 text-sm font-bold text-navy">ما في الملف</h4>
          <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-sm">
            {[
              ['الميلاد', d.birth_date],
              ['الجنس', d.gender === 'm' ? 'ذكر' : d.gender === 'f' ? 'أنثى' : null],
              ['الهوية', d.id_last4 ? `…${d.id_last4}` : null],
              ['الواتساب', d.whatsapp_last4 ? `…${d.whatsapp_last4}` : null],
              ['البرنامج', d.program],
              ['المحفظ', d.teacher],
              ['الالتحاق', d.joined_at],
            ].map(([k, v]) => (
              <div key={k as string} className="contents">
                <dt className="font-bold text-gold-700">{k}:</dt>
                <dd className="text-navy">{(v as string | null) || '—'}</dd>
              </div>
            ))}
          </dl>
          {d.warnings?.length ? <p className="mt-2 text-xs text-ink-muted">{d.warnings.join(' • ')}</p> : null}
        </div>

        <div>
          <h4 className="mb-2 text-sm font-bold text-navy">طلاب قائمون مشابهون ({item.candidates.length})</h4>
          {item.candidates.length ? (
            <div className="space-y-2">
              {item.candidates.map((c) => (
                <label key={c.student_id} className={`flex cursor-pointer items-start gap-3 rounded-xl border p-3 text-sm ${target === c.student_id ? 'border-gold bg-gold-soft' : 'border-line bg-white'}`}>
                  <input type="radio" name={`t-${item.id}`} className="mt-1" checked={target === c.student_id} onChange={() => setTarget(c.student_id)} />
                  <span>
                    <b className="text-navy">{c.full_name}</b>
                    <span className="block text-xs text-ink-muted">
                      الميلاد: {c.birth_date ?? '—'} • {c.center_name}
                      {c.circle ? ` • ${c.circle}` : ''}
                    </span>
                    <span className="mt-1 inline-block">
                      <Badge tone={c.match === 'id' || c.match === 'exact' ? 'green' : 'gray'}>{MATCH_LABEL[c.match]}</Badge>
                    </span>
                  </span>
                </label>
              ))}
            </div>
          ) : (
            <p className="text-sm text-ink-muted">لا طالب قائماً يشبهه: غالباً طالب جديد فعلاً.</p>
          )}
        </div>
      </div>

      <div className="mt-4 rounded-xl border border-line bg-paper p-3">
        <h4 className="mb-2 text-sm font-bold text-navy">تصحيح البيانات قبل الحسم (اختياري)</h4>
        <div className="grid gap-3 sm:grid-cols-3">
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">تاريخ الميلاد</span>
            <input type="date" className={inputCls} value={birth} onChange={(e) => setBirth(e.target.value)} />
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">الجنس</span>
            <select className={inputCls} value={gender} onChange={(e) => setGender(e.target.value)}>
              <option value="">—</option>
              <option value="m">ذكر</option>
              <option value="f">أنثى</option>
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block font-bold text-gold-700">رقم الهوية (9 أو 14 خانة)</span>
            <input className={inputCls} dir="ltr" inputMode="numeric" value={nid} onChange={(e) => setNid(e.target.value)} placeholder={d.id_last4 ? `في الملف …${d.id_last4}` : 'اكتب الرقم'} />
          </label>
        </div>
      </div>

      {error ? (
        <div className="mt-3">
          <Notice kind="error">{error}</Notice>
        </div>
      ) : null}

      <div className="mt-4 flex flex-wrap items-center gap-3">
        <button type="button" className={btnPrimary} disabled={busy || !target} onClick={() => act('link')}>
          ربط بالطالب المختار وتحديثه
        </button>
        {confirmCreate ? (
          <>
            <button type="button" className={btnGhost} disabled={busy} onClick={() => act('create')}>
              تأكيد: إنشاء طالب جديد (كلمة افتراضية)
            </button>
            <span className="text-xs text-bad-fg">قد يُنشئ تكراراً إن كان الشخص نفسه موجوداً.</span>
          </>
        ) : (
          <button type="button" className={btnGhost} disabled={busy} onClick={() => setConfirmCreate(true)}>
            إنشاء طالب جديد
          </button>
        )}
        <button type="button" className={btnGhost} disabled={busy} onClick={() => act('skip')}>
          تخطٍّ
        </button>
      </div>
    </Card>
  );
}

export function ReviewClient({ items }: { items: ReviewItem[] }) {
  const [resolved, setResolved] = useState(0);
  return (
    <div className="space-y-4">
      <p className="text-sm text-ink-muted">
        المحسوم في هذه الجلسة: <b className="text-navy">{resolved}</b> من {items.length}. كل حسم يُسجَّل في التدقيق وسجل الاستيراد.
      </p>
      {items.map((it) => (
        <ReviewCard
          key={it.id}
          item={it}
          onDone={() => setResolved((n) => n + 1)}
        />
      ))}
    </div>
  );
}
