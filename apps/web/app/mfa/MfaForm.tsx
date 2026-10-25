'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useState, type FormEvent } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { useHydrated } from '@/components/useHydrated';
import { createSupabaseBrowser } from '@/lib/supabase/client';

interface Enrollment {
  factorId: string;
  qr: string;
  secret: string;
}

// تسجيل عامل TOTP أول مرة (مع رمز QR)، أو إدخال الرمز لمن سجّله سابقاً
export function MfaForm() {
  const router = useRouter();
  const [factorId, setFactorId] = useState<string | null>(null);
  const [enrollment, setEnrollment] = useState<Enrollment | null>(null);
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const hydrated = useHydrated();
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      const supabase = createSupabaseBrowser();
      const { data, error: listError } = await supabase.auth.mfa.listFactors();
      if (cancelled) return;
      if (listError) {
        setError('تعذر تحميل بيانات التحقق، أعد تحميل الصفحة');
        setLoading(false);
        return;
      }
      const verified = data.totp.find((f) => f.status === 'verified');
      if (verified) {
        setFactorId(verified.id);
        setLoading(false);
        return;
      }
      // عوامل لم يكتمل تسجيلها: نحذفها قبل تسجيل جديد
      for (const f of data.all.filter((f) => f.factor_type === 'totp' && f.status !== 'verified')) {
        await supabase.auth.mfa.unenroll({ factorId: f.id });
      }
      const { data: enrolled, error: enrollError } = await supabase.auth.mfa.enroll({
        factorType: 'totp',
        friendlyName: 'أكاديمية سفراء القرآن',
      });
      if (cancelled) return;
      if (enrollError || !enrolled) {
        setError('تعذر بدء التسجيل، أعد المحاولة');
      } else {
        setFactorId(enrolled.id);
        setEnrollment({ factorId: enrolled.id, qr: enrolled.totp.qr_code, secret: enrolled.totp.secret });
      }
      setLoading(false);
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (!factorId || !/^\d{6}$/.test(code)) return setError('أدخل الرمز المكوّن من 6 أرقام');
    setBusy(true);
    const { error: verifyError } = await createSupabaseBrowser().auth.mfa.challengeAndVerify({ factorId, code });
    setBusy(false);
    if (verifyError) return setError('الرمز غير صحيح أو منتهٍ، جرّب رمزاً جديداً');
    router.replace('/');
    router.refresh();
  }

  if (loading) return <p className="text-center text-slate-600">جارٍ التحميل…</p>;

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-4" noValidate>
      {enrollment ? (
        <div className="space-y-3 text-center">
          <p className="text-sm text-slate-700">
            امسح الرمز بتطبيق المصادقة (Google Authenticator أو Microsoft Authenticator أو ما يماثلهما) ثم أدخل الرمز الظاهر.
          </p>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={enrollment.qr} alt="رمز QR لتسجيل التحقق بخطوتين" width={192} height={192} className="mx-auto h-48 w-48" />
          <p className="text-xs text-slate-500">
            أو أدخل المفتاح يدوياً:{' '}
            <code dir="ltr" className="select-all rounded bg-slate-100 px-1.5 py-0.5">
              {enrollment.secret}
            </code>
          </p>
        </div>
      ) : (
        <p className="text-sm text-slate-700">أدخل الرمز الظاهر في تطبيق المصادقة.</p>
      )}
      <div>
        <label htmlFor="code" className="mb-1 block text-sm font-medium text-slate-700">
          رمز التحقق
        </label>
        <input
          id="code"
          inputMode="numeric"
          autoComplete="one-time-code"
          maxLength={6}
          dir="ltr"
          className={`${inputClass} text-center tracking-[0.4em]`}
          value={code}
          onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))}
        />
      </div>
      {error ? (
        <p role="alert" className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
          {error}
        </p>
      ) : null}
      <button type="submit" className={buttonClass} disabled={busy || !factorId || !hydrated}>
        {busy ? 'جارٍ التحقق…' : 'تحقق'}
      </button>
    </form>
  );
}
