'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { useHydrated } from '@/components/useHydrated';
import { resolveLoginIdentifier } from '@/lib/identity';
import { ACADEMY_DOMAIN, createSupabaseBrowser } from '@/lib/supabase/client';

// رسالة واحدة للاسم الخاطئ وكلمة المرور الخاطئة والحساب غير الموجود (لا تعداد للحسابات)
const GENERIC_ERROR = 'بيانات الدخول غير صحيحة';

export function LoginForm() {
  const router = useRouter();
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const hydrated = useHydrated();

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    const credentials = resolveLoginIdentifier(identifier, ACADEMY_DOMAIN);
    if (!credentials || !password) {
      setError(GENERIC_ERROR);
      return;
    }
    setBusy(true);
    const { error: signInError } = await createSupabaseBrowser().auth.signInWithPassword({ ...credentials, password });
    setBusy(false);
    if (signInError) {
      const status = signInError.status ?? 0;
      if (status === 429) setError('محاولات كثيرة، أعد المحاولة لاحقاً');
      else if (status === 0 || status >= 500) setError('تعذر الاتصال بالخادم، أعد المحاولة بعد قليل');
      else setError(GENERIC_ERROR);
      return;
    }
    router.replace('/');
    router.refresh();
  }

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-4" noValidate>
      <div>
        <label htmlFor="identifier" className="mb-1 block text-sm font-medium text-slate-700">
          اسم المستخدم أو الجوال أو البريد
        </label>
        <input
          id="identifier"
          name="identifier"
          dir="ltr"
          autoComplete="username"
          autoCapitalize="none"
          spellCheck={false}
          className={`${inputClass} text-left`}
          value={identifier}
          onChange={(e) => setIdentifier(e.target.value)}
          placeholder="ahmad.k23  أو  +20…"
        />
      </div>
      <div>
        <label htmlFor="password" className="mb-1 block text-sm font-medium text-slate-700">
          كلمة المرور
        </label>
        <input
          id="password"
          name="password"
          type="password"
          dir="ltr"
          autoComplete="current-password"
          className={`${inputClass} text-left`}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
      </div>
      {error ? (
        <p role="alert" className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
          {error}
        </p>
      ) : null}
      <button type="submit" className={buttonClass} disabled={busy || !hydrated}>
        {busy ? 'جارٍ الدخول…' : 'دخول'}
      </button>
      <p className="text-center text-xs text-slate-500">نسيت كلمة المرور؟ تواصل مع مشرف مركزك أو إدارة الأكاديمية.</p>
    </form>
  );
}
