'use client';

// تغيير اسم المستخدم لعضو (طاقم أو طالب) عبر Admin API (`users.change_username`). الصلاحية والنطاق يفرضهما الخادم.
import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Notice } from '@/components/ui';
import { adminApi } from '@/lib/client-api';
import { isValidUsername, normalizeUsername } from '@/lib/identity';
import { useAction } from '@/lib/use-action';

export function ChangeUsername({ userId, username }: { userId: string; username: string | null }) {
  const { busy, error, done, ready, run, setError } = useAction();
  const [open, setOpen] = useState(false);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const next = normalizeUsername(String(new FormData(e.currentTarget).get('username') ?? ''));
    if (!isValidUsername(next)) {
      return setError('اسم المستخدم: حروف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية، من 4 إلى 30، ولا يبدأ بـ tel.');
    }
    if (next === username) return setOpen(false);
    const res = await run(() => adminApi(`/users/${userId}/username`, { username: next }), { success: 'غُيِّر اسم المستخدم' });
    if (res !== null) setOpen(false);
  }

  if (!open) {
    return (
      <div className="space-y-2">
        <button type="button" className={btnGhost} disabled={!ready} onClick={() => setOpen(true)}>
          {username ? 'تغيير اسم المستخدم' : 'تعيين اسم مستخدم'}
        </button>
        {done ? <Notice kind="success">{done}. يدخل بالاسم الجديد من الآن، ولا يصلح الاسم القديم للدخول.</Notice> : null}
      </div>
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-2" noValidate>
      <label className="block text-sm font-bold text-navy" htmlFor={`un-${userId}`}>
        اسم المستخدم الجديد
      </label>
      <input
        id={`un-${userId}`}
        name="username"
        defaultValue={username ?? ''}
        dir="ltr"
        autoFocus
        autoCapitalize="none"
        className="w-full rounded-lg border border-line px-3 py-2 text-left text-sm focus:border-gold focus:outline-none"
      />
      <p className="text-xs text-ink-muted">به يدخل صاحب الحساب. لا يؤثر على كلمة مروره ولا على بياناته، وتبقى جلساته الحالية قائمة حتى تنتهي.</p>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ الاسم'}
        </button>
        <button type="button" className={btnGhost} disabled={busy} onClick={() => setOpen(false)}>
          إلغاء
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}
