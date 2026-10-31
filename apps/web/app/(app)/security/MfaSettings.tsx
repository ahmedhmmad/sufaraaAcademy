'use client';

// D77: التحقق بخطوتين اختياري لكل مستخدم. التفعيل: تسجيل تطبيق مصادقة ثم إثبات أول رمز.
// التعطيل: يتطلب رمزاً صحيحاً من التطبيق نفسه (ترفع الجلسة إلى aal2، وSupabase Auth لا يحذف عاملاً موثَّقاً بدونها)،
// فلا يعطّله من حصل على كلمة المرور وحدها.
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { Badge, btnDanger, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';
import { createSupabaseBrowser } from '@/lib/supabase/client';

interface Enrollment {
  factorId: string;
  qr: string;
  secret: string;
}

type Mode = 'idle' | 'enrolling' | 'disabling';

function CodeInput({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  return (
    <Field label="رمز التحقق من التطبيق" htmlFor="mfa-code" hint="6 أرقام">
      <input
        id="mfa-code"
        inputMode="numeric"
        autoComplete="one-time-code"
        maxLength={6}
        dir="ltr"
        className={`${inputCls} text-center tracking-[0.4em]`}
        value={value}
        onChange={(e) => onChange(e.target.value.replace(/\D/g, ''))}
      />
    </Field>
  );
}

export function MfaSettings() {
  const router = useRouter();
  const hydrated = useHydrated();
  const [loading, setLoading] = useState(true);
  const [verifiedId, setVerifiedId] = useState<string | null>(null);
  const [mode, setMode] = useState<Mode>('idle');
  const [enrollment, setEnrollment] = useState<Enrollment | null>(null);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);

  const load = useCallback(async () => {
    const { data, error: e } = await createSupabaseBrowser().auth.mfa.listFactors();
    if (e) {
      setError('تعذر تحميل حالة التحقق بخطوتين');
    } else {
      setVerifiedId(data.totp.find((f) => f.status === 'verified')?.id ?? null);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function startEnroll() {
    setError(null);
    setDone(null);
    setBusy(true);
    const supabase = createSupabaseBrowser();
    const { data: list } = await supabase.auth.mfa.listFactors();
    // عوامل لم يكتمل تسجيلها: تُحذف قبل تسجيل جديد
    for (const f of list?.all.filter((x) => x.factor_type === 'totp' && x.status !== 'verified') ?? []) {
      await supabase.auth.mfa.unenroll({ factorId: f.id });
    }
    const { data, error: e } = await supabase.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'أكاديمية سفراء القرآن' });
    setBusy(false);
    if (e || !data) return setError('تعذر بدء التفعيل، أعد المحاولة');
    setEnrollment({ factorId: data.id, qr: data.totp.qr_code, secret: data.totp.secret });
    setCode('');
    setMode('enrolling');
  }

  async function confirmEnroll(e: FormEvent) {
    e.preventDefault();
    if (!enrollment || !/^\d{6}$/.test(code)) return setError('أدخل الرمز المكوّن من 6 أرقام');
    setBusy(true);
    setError(null);
    const { error: v } = await createSupabaseBrowser().auth.mfa.challengeAndVerify({ factorId: enrollment.factorId, code });
    setBusy(false);
    if (v) return setError('الرمز غير صحيح أو منتهٍ، جرّب رمزاً جديداً');
    setEnrollment(null);
    setMode('idle');
    setDone('فُعِّل التحقق بخطوتين لحسابك. سيُطلب الرمز عند كل دخول جديد.');
    await load();
    router.refresh();
  }

  async function confirmDisable(e: FormEvent) {
    e.preventDefault();
    if (!verifiedId || !/^\d{6}$/.test(code)) return setError('أدخل الرمز المكوّن من 6 أرقام');
    setBusy(true);
    setError(null);
    const supabase = createSupabaseBrowser();
    // إثبات الحيازة أولاً (aal2)، ثم الحذف
    const { error: v } = await supabase.auth.mfa.challengeAndVerify({ factorId: verifiedId, code });
    if (v) {
      setBusy(false);
      return setError('الرمز غير صحيح أو منتهٍ، جرّب رمزاً جديداً');
    }
    const { error: u } = await supabase.auth.mfa.unenroll({ factorId: verifiedId });
    if (!u) await supabase.auth.refreshSession();
    setBusy(false);
    if (u) return setError('تعذر التعطيل، أعد المحاولة');
    setMode('idle');
    setDone('عُطِّل التحقق بخطوتين لحسابك.');
    await load();
    router.refresh();
  }

  if (loading) return <p className="text-sm text-ink-muted">جارٍ التحميل…</p>;

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <span className="text-sm font-bold text-primary-container">الحالة:</span>
        <Badge tone={verifiedId ? 'green' : 'gray'}>{verifiedId ? 'مفعّل' : 'غير مفعّل'}</Badge>
      </div>

      {mode === 'idle' && !verifiedId ? (
        <button type="button" className={btnPrimary} onClick={startEnroll} disabled={busy || !hydrated}>
          {busy ? 'جارٍ التحضير…' : 'تفعيل التحقق بخطوتين'}
        </button>
      ) : null}

      {mode === 'idle' && verifiedId ? (
        <button
          type="button"
          className={btnDanger}
          onClick={() => {
            setError(null);
            setDone(null);
            setCode('');
            setMode('disabling');
          }}
          disabled={!hydrated}
        >
          تعطيل التحقق بخطوتين
        </button>
      ) : null}

      {mode === 'enrolling' && enrollment ? (
        <form onSubmit={confirmEnroll} className="space-y-3" noValidate>
          <p className="text-sm leading-7 text-ink-muted">
            امسح الرمز بتطبيق المصادقة (Google Authenticator أو Microsoft Authenticator أو ما يماثلهما) ثم أدخل الرمز الظاهر لإتمام التفعيل.
          </p>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={enrollment.qr} alt="رمز QR لتسجيل التحقق بخطوتين" width={192} height={192} className="h-48 w-48" />
          <p className="text-xs text-ink-muted">
            أو أدخل المفتاح يدوياً:{' '}
            <code dir="ltr" className="select-all rounded bg-slate-100 px-1.5 py-0.5">
              {enrollment.secret}
            </code>
          </p>
          <CodeInput value={code} onChange={setCode} />
          <div className="flex gap-2">
            <button type="submit" className={btnPrimary} disabled={busy}>
              {busy ? 'جارٍ التحقق…' : 'إتمام التفعيل'}
            </button>
            <button type="button" className="text-sm text-ink-muted underline" onClick={() => setMode('idle')}>
              إلغاء
            </button>
          </div>
        </form>
      ) : null}

      {mode === 'disabling' ? (
        <form onSubmit={confirmDisable} className="space-y-3" noValidate>
          <p className="text-sm leading-7 text-ink-muted">للتعطيل أدخل رمزاً صحيحاً من تطبيق المصادقة (يثبت أن الجهاز معك).</p>
          <CodeInput value={code} onChange={setCode} />
          <div className="flex gap-2">
            <button type="submit" className={btnDanger} disabled={busy}>
              {busy ? 'جارٍ التعطيل…' : 'تأكيد التعطيل'}
            </button>
            <button type="button" className="text-sm text-ink-muted underline" onClick={() => setMode('idle')}>
              إلغاء
            </button>
          </div>
        </form>
      ) : null}

      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
