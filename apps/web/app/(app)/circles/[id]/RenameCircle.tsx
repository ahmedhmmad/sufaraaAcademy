'use client';

import { useState, type FormEvent } from 'react';
import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** تعديل اسم الحلقة أو الدورة بزر ظاهر في ترويسة صفحتها (لمن يملك `circles.manage`: الإدارة ومشرف المركز لمركزه). */
export function RenameCircle({ circleId, name, version, label }: { circleId: string; name: string; version: number; label: string }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const next = String(new FormData(e.currentTarget).get('name') ?? '').trim();
    if (next === name) return setOpen(false);
    const ok = await run(() => rpc('upsert_circle', { p_id: circleId, p_name: next, p_expected_version: version }));
    if (ok !== null) setOpen(false);
  }

  if (!open) {
    return (
      <button
        type="button"
        disabled={!ready}
        onClick={() => setOpen(true)}
        className="inline-flex h-11 items-center rounded-xl border border-white/30 bg-white/10 px-4 text-sm font-bold text-white transition hover:bg-white/20 disabled:opacity-60"
      >
        {label}
      </button>
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="flex flex-wrap items-center gap-2 rounded-xl bg-white p-2 text-ink">
      <input
        name="name"
        defaultValue={name}
        required
        minLength={2}
        maxLength={120}
        autoFocus
        aria-label="الاسم الجديد"
        className="h-9 min-w-56 rounded-lg border border-line px-3 text-sm text-ink focus:border-gold focus:outline-none"
      />
      <button type="submit" disabled={busy || !ready} className="h-9 rounded-lg bg-navy px-4 text-sm font-bold text-white disabled:opacity-60">
        {busy ? 'جارٍ الحفظ…' : 'حفظ الاسم'}
      </button>
      <button type="button" disabled={busy} onClick={() => setOpen(false)} className="h-9 rounded-lg border border-line px-3 text-sm font-bold text-navy">
        إلغاء
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}
