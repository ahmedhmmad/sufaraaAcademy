'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { useHydrated } from '@/components/useHydrated';
import { createSupabaseBrowser } from '@/lib/supabase/client';

const MIN_LENGTH = 8;

export function ChangePasswordForm() {
  const router = useRouter();
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const hydrated = useHydrated();

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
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
      body: JSON.stringify({ new_password: password }),
    });
    setBusy(false);
    if (!res.ok) {
      const body = (await res.json().catch(() => null)) as { code?: string } | null;
      setError(
        body?.code === 'validation_failed'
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
        <label htmlFor="new-password" className="mb-1 block text-sm font-medium text-slate-700">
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
        <label htmlFor="confirm-password" className="mb-1 block text-sm font-medium text-slate-700">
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
        <p role="alert" className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
          {error}
        </p>
      ) : null}
      <button type="submit" className={buttonClass} disabled={busy || !hydrated}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ ومتابعة'}
      </button>
    </form>
  );
}
