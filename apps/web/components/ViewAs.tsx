'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { Icon } from '@/components/icons';
import { adminApi } from '@/lib/client-api';
import { shortName } from '@/lib/honorific';
import { VIEW_AS_EXIT } from '@/lib/view-as';

/** «عرض ك» (spec/118): مدير النظام يكتب رقم هوية موظف فتتحول الواجهة إلى معاينة صفحته */
export function ViewAsForm() {
  const [value, setValue] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    const id = value.trim();
    if (!id || busy) return;
    setBusy(true);
    setError('');
    const r = await adminApi('/view-as', { national_id: id });
    // تحميل كامل: ذاكرة التنقل في المتصفح تحمل صفحات المدير
    if (r.ok) return window.location.assign('/');
    setError(r.message);
    setBusy(false);
  }

  return (
    <form onSubmit={onSubmit} className="relative flex min-w-0 flex-1 items-center gap-2">
      <label htmlFor="view-as-id" className="hidden shrink-0 text-sm font-bold text-gold-700 sm:block">عرض ك</label>
      <input
        id="view-as-id"
        value={value}
        onChange={(e) => { setValue(e.target.value); setError(''); }}
        inputMode="numeric"
        autoComplete="off"
        placeholder="رقم هوية الموظف…"
        aria-label="عرض ك: رقم هوية الموظف"
        aria-invalid={!!error}
        aria-describedby={error ? 'view-as-error' : undefined}
        className="h-10 w-full min-w-0 rounded-xl border-[1.5px] border-line bg-white px-4 text-sm text-ink placeholder:text-ink-muted focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20"
      />
      <button type="submit" disabled={busy || !value.trim()} className="h-10 shrink-0 rounded-xl border-[1.5px] border-gold bg-gold-50 px-3 text-sm font-bold text-navy hover:bg-gold-soft disabled:opacity-60">
        {busy ? 'جارٍ…' : 'معاينة'}
      </button>
      {error ? (
        <p id="view-as-error" role="alert" className="absolute start-0 top-12 z-40 rounded-xl border border-line bg-white px-3 py-2 text-sm font-bold text-bad-fg shadow-lift">{error}</p>
      ) : null}
    </form>
  );
}

/** شريط المعاينة: من يُعرض، والرجوع إلى صفحة المدير */
export function ViewAsBar({ name, roles, note }: { name: string; roles: string; note?: string | null }) {
  return (
    <div role="status" className="flex min-w-0 flex-1 items-center justify-between gap-2 rounded-xl border-[1.5px] border-gold bg-gold-soft px-3 py-1 text-navy">
      <span className="min-w-0 leading-tight">
        <span className="block truncate text-sm font-extrabold" title={name}>
          <span className="text-gold-700">تعرض ك: </span>{shortName(name)}
        </span>
        <span className="hidden truncate text-[11px] font-bold sm:block">للمشاهدة فقط{note ? ` · ${note}` : ''} · {roles}</span>
      </span>
      {/* رابط عادي لا Link: لا جلب مسبق يُنهي المعاينة، وتحميل كامل يمسح ذاكرة التنقل */}
      {/* eslint-disable-next-line @next/next/no-html-link-for-pages */}
      <a href={VIEW_AS_EXIT} className="inline-flex h-8 shrink-0 items-center gap-1 rounded-lg bg-navy px-3 text-xs font-bold text-white hover:bg-navy-900">
        {Icon.close('h-3.5 w-3.5')}
        <span className="sm:hidden">الرجوع</span><span className="hidden sm:inline">الرجوع إلى صفحتي</span>
      </a>
    </div>
  );
}

const CHANNEL = 'sufraa-view-as';

/**
 * يُبقي التبويبات المفتوحة على حال واحدة: الكوكي مشترك بينها، فبدء المعاينة أو إنهاؤها في تبويب يعيد تحميل البقية،
 * فلا تبقى صفحة تعرض موظفاً وطلباتها بحساب المدير.
 */
export function ViewAsSync({ session }: { session: string | null }) {
  useEffect(() => {
    const channel = new BroadcastChannel(CHANNEL);
    channel.onmessage = (e: MessageEvent<string>) => {
      if (e.data !== (session ?? '')) window.location.reload();
    };
    channel.postMessage(session ?? '');
    // صفحة مستعادة من ذاكرة الرجوع قد تسبق آخر بدء أو إنهاء
    const onShow = (e: PageTransitionEvent) => { if (e.persisted) window.location.reload(); };
    window.addEventListener('pageshow', onShow);
    return () => { channel.close(); window.removeEventListener('pageshow', onShow); };
  }, [session]);
  return null;
}
