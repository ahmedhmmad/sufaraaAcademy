'use client';

import Link from 'next/link';
import { btnGhost, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function TemplateActions({ id, active }: { id: string; active: boolean }) {
  const { busy, error, ready, run } = useAction();
  return (
    <span className="flex flex-wrap items-center gap-1.5">
      <Link href={`/evaluation-templates?from=${id}`} className={btnGhost}>
        إصدار جديد منه
      </Link>
      <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('set_evaluation_template_active', { p_id: id, p_active: !active }))}>
        {active ? 'تعطيل' : 'تفعيل'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </span>
  );
}
