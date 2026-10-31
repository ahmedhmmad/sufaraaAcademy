'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useState, type FormEvent } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { useHydrated } from '@/components/useHydrated';
import { createSupabaseBrowser } from '@/lib/supabase/client';

// إدخال رمز التحقق بخطوتين لمن فعّله لحسابه (D77: اختياري). التفعيل والتعطيل من صفحة «أمان الحساب».
export function MfaForm() {
  const router = useRouter();
  const [factorId, setFactorId] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const hydrated = useHydrated();
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      const { data, error: listError } = await createSupabaseBrowser().auth.mfa.listFactors();
      if (cancelled) return;
      if (listError) {
        setError('تعذر تحميل بيانات التحقق، أعد تحميل الصفحة');
        setLoading(false);
        return;
      }
      const verified = data.totp.find((f) => f.status === 'verified');
      if (!verified) {
        // لم يفعّل التحقق بخطوتين: لا شيء يُطلب منه
        router.replace('/');
        return;
      }
      setFactorId(verified.id);
      setLoading(false);
    })();
    return () => {
      cancelled = true;
    };
  }, [router]);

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
      <p className="text-sm text-slate-700">أدخل الرمز الظاهر في تطبيق المصادقة.</p>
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
      <p className="text-center text-xs text-slate-500">فقدت جهاز المصادقة؟ تواصل مع مدير النظام لإعادة تعيين التحقق بخطوتين.</p>
    </form>
  );
}
