'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { useHydrated } from '@/components/useHydrated';
import { createSupabaseBrowser } from '@/lib/supabase/client';

const MIN_LENGTH = 8;

export function ChangePasswordForm() {
  const router = useRouter();
  const [current, setCurrent] = useState('');
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const hydrated = useHydrated();

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (!current) return setError('أدخل كلمة المرور الحالية (أو المؤقتة)');
    if (password.length < MIN_LENGTH) return setError(`كلمة المرور ${MIN_LENGTH} أحرف على الأقل`);
    if (password !== confirm) return setError('كلمتا المرور غير متطابقتين');

    setBusy(true);
    const supabase = createSupabaseBrowser();
    const { data } = await supabase.auth.getSession();
    const token = data.session?.access_token;
    const email = data.session?.user.email;
    if (!token || !email) {
      setBusy(false);
      router.replace('/login');
      return;
    }
    const res = await fetch('/api/v1/me/password', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
      body: JSON.stringify({ current_password: current, new_password: password }),
    });
    setBusy(false);
    if (!res.ok) {
      const body = (await res.json().catch(() => null)) as { code?: string; details?: { reason?: string } } | null;
      const reason = body?.details?.reason;
      setError(
        reason === 'wrong_current_password'
          ? 'كلمة المرور الحالية غير صحيحة'
          : reason === 'same_password'
            ? 'اختر كلمة مرور مختلفة عن الحالية'
            : reason === 'default_password'
              ? 'هذه كلمة المرور الافتراضية؛ اختر كلمة خاصة بك'
            : body?.code === 'mfa_required'
              ? 'أدخل رمز التحقق بخطوتين أولاً (من صفحة التحقق) ثم أعد المحاولة'
              : body?.code === 'rate_limited'
                ? 'محاولات كثيرة، أعد المحاولة لاحقاً'
                : body?.code === 'validation_failed'
                  ? 'كلمة المرور غير مقبولة، اختر كلمة أقوى أو غير شائعة'
                  : 'تعذر تغيير كلمة المرور، أعد المحاولة',
      );
      return;
    }
    // تغيير الكلمة من الخادم يُبطل رموز التحديث القائمة (وجلستنا منها)، فندخل من جديد بالكلمة الجديدة
    const { error: reError } = await supabase.auth.signInWithPassword({ email, password });
    if (reError) {
      router.replace('/login');
      return;
    }
    router.replace('/');
    router.refresh();
  }

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-4" noValidate>
      <div>
        <label htmlFor="current-password" className="mb-1 block text-sm font-medium text-ink">
          كلمة المرور الحالية (أو المؤقتة)
        </label>
        <input
          id="current-password"
          type="password"
          dir="ltr"
          autoComplete="current-password"
          className={`${inputClass} text-left`}
          value={current}
          onChange={(e) => setCurrent(e.target.value)}
        />
      </div>
      <div>
        <label htmlFor="new-password" className="mb-1 block text-sm font-medium text-ink">
          كلمة المرور الجديدة
        </label>
        <input
          id="new-password"
          type="password"
          dir="ltr"
          autoComplete="new-password"
          className={`${inputClass} text-left`}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
      </div>
      <div>
        <label htmlFor="confirm-password" className="mb-1 block text-sm font-medium text-ink">
          تأكيد كلمة المرور
        </label>
        <input
          id="confirm-password"
          type="password"
          dir="ltr"
          autoComplete="new-password"
          className={`${inputClass} text-left`}
          value={confirm}
          onChange={(e) => setConfirm(e.target.value)}
        />
      </div>
      {error ? (
        <p role="alert" className="rounded-lg bg-bad-bg px-3 py-2 text-sm text-bad-fg">
          {error}
        </p>
      ) : null}
      <button type="submit" className={buttonClass} disabled={busy || !hydrated}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ ومتابعة'}
      </button>
    </form>
  );
}
