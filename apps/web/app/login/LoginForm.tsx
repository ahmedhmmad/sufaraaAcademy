'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useState, type FormEvent } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { useHydrated } from '@/components/useHydrated';
import { resolveLoginIdentifier } from '@/lib/identity';
import { ACADEMY_DOMAIN, createSupabaseBrowser } from '@/lib/supabase/client';
import type { loginDestination } from '@/lib/login-destination';

// رسالة واحدة للاسم الخاطئ وكلمة المرور الخاطئة والحساب غير الموجود (لا تعداد للحسابات)
const GENERIC_ERROR = 'بيانات الدخول غير صحيحة';

// مراحل الدخول الظاهرة (بطلب المالك 2026-11-19): يرى المستخدم أن العملية جارية حتى تُفتح لوحته، لا زرّاً ساكناً ثم انتقالاً مفاجئاً
type Stage = 'idle' | 'checking' | 'opening';
const STAGES: { key: Exclude<Stage, 'idle'>; label: string }[] = [
  { key: 'checking', label: 'التحقق من بيانات الدخول' },
  { key: 'opening', label: 'تجهيز لوحتك وصلاحياتك' },
];

function Spinner() {
  return <span aria-hidden="true" className="inline-block h-4 w-4 animate-spin rounded-full border-2 border-gold border-t-transparent" />;
}

function Progress({ stage, slow }: { stage: Exclude<Stage, 'idle'>; slow: boolean }) {
  const at = STAGES.findIndex((x) => x.key === stage);
  return (
    <div role="status" aria-live="polite" className="space-y-2 rounded-xl border border-gold/40 bg-gold-soft p-3">
      <div className="h-1.5 overflow-hidden rounded-full bg-white">
        <div className="h-full rounded-full bg-gold-gradient transition-all duration-700" style={{ width: stage === 'checking' ? '45%' : '90%' }} />
      </div>
      <ul className="space-y-1 text-sm">
        {STAGES.map((x, i) => (
          <li key={x.key} className={`flex items-center gap-2 ${i <= at ? 'font-bold text-navy' : 'text-ink-muted'}`}>
            {i < at ? <span aria-hidden="true" className="text-ok-fg">✓</span> : i === at ? <Spinner /> : <span aria-hidden="true" className="inline-block h-4 w-4 rounded-full border-2 border-line" />}
            {x.label}{i === at ? '…' : ''}
          </li>
        ))}
      </ul>
      {slow ? <p className="text-xs text-ink-muted">يستغرق وقتاً أطول من المعتاد، لا تُغلق الصفحة…</p> : null}
    </div>
  );
}

export function LoginForm({ target }: { target: ReturnType<typeof loginDestination> }) {
  const router = useRouter();
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [stage, setStage] = useState<Stage>('idle');
  const [slow, setSlow] = useState(false);
  const busy = stage !== 'idle';
  // إن طال الانتظار يُطمأن المستخدم بدل الصمت
  useEffect(() => {
    if (!busy) return setSlow(false);
    const t = setTimeout(() => setSlow(true), 8000);
    return () => clearTimeout(t);
  }, [busy, stage]);
  const hydrated = useHydrated();

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    const credentials = resolveLoginIdentifier(identifier, ACADEMY_DOMAIN);
    if (!credentials || !password) {
      setError(GENERIC_ERROR);
      return;
    }
    setStage('checking');
    const { error: signInError } = await createSupabaseBrowser().auth.signInWithPassword({ ...credentials, password });
    if (signInError) {
      setStage('idle');
      const status = signInError.status ?? 0;
      // D197: محاولة فاشلة إلى «سجل التعديلات» (بلا انتظار ولا أثر على النموذج)
      if (status >= 400 && status < 500) {
        void fetch('/api/v1/auth/login-failed', {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ identifier: identifier.trim(), reason: status === 429 ? 'rate_limited' : 'invalid' }),
          keepalive: true,
        }).catch(() => undefined);
      }
      if (status === 429) setError('محاولات كثيرة، أعد المحاولة لاحقاً');
      else if (status === 0 || status >= 500) setError('تعذر الاتصال بالخادم، أعد المحاولة بعد قليل');
      else setError(GENERIC_ERROR);
      return;
    }
    // يبقى المؤشر ظاهراً حتى تُفتح الصفحة (الصفحة تُستبدل عند وصولها)
    setStage('opening');
    router.replace(target);
    router.refresh();
  }

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3" noValidate>
      <div>
        <label htmlFor="identifier" className="mb-1 block text-sm font-medium text-ink">
          رقم الهوية أو اسم المستخدم أو الجوال أو البريد
        </label>
        <input
          id="identifier"
          name="identifier"
          dir="ltr"
          autoComplete="username"
          autoCapitalize="none"
          spellCheck={false}
          className={`${inputClass} text-left`}
          disabled={busy}
          value={identifier}
          onChange={(e) => setIdentifier(e.target.value)}
          placeholder="ahmad.k23  أو  +20…"
        />
      </div>
      <div>
        <label htmlFor="password" className="mb-1 block text-sm font-medium text-ink">
          كلمة المرور
        </label>
        <input
          id="password"
          name="password"
          type="password"
          dir="ltr"
          autoComplete="current-password"
          className={`${inputClass} text-left`}
          disabled={busy}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
      </div>
      {error ? (
        <p role="alert" className="rounded-lg bg-bad-bg px-3 py-2 text-sm text-bad-fg">
          {error}
        </p>
      ) : null}
      <button type="submit" className={`${buttonClass} inline-flex items-center justify-center gap-2`} disabled={busy || !hydrated} aria-busy={busy}>
        {busy ? <><Spinner /> {stage === 'checking' ? 'جارٍ التحقق…' : 'جارٍ فتح لوحتك…'}</> : 'دخول'}
      </button>
      {busy ? <Progress stage={stage as Exclude<Stage, 'idle'>} slow={slow} /> : null}
      <p className="text-center text-xs text-ink-muted">نسيت كلمة المرور؟ تواصل مع مشرف مركزك أو إدارة الأكاديمية.</p>
    </form>
  );
}
