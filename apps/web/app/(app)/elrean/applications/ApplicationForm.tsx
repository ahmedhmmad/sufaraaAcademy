'use client';

import { useActionState, type ReactNode } from 'react';
import { btnGhost } from '@/components/ui';
import { changeApplication } from './actions';

export function ApplicationForm({ id, operation, label, children, buttonClass = btnGhost }: {
  id: string; operation: 'cancel' | 'approve' | 'reject' | 'activate'; label: string; children?: ReactNode; buttonClass?: string;
}) {
  const [state, submit, pending] = useActionState(changeApplication.bind(null, id), { ok: false, message: '' });
  return (
    <form action={submit} className="space-y-2">
      <input type="hidden" name="action" value={operation} />
      {children}
      <button type="submit" className={buttonClass} disabled={pending}>{pending ? 'جارٍ الحفظ…' : label}</button>
      {state.message && <p role="status" className={state.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{state.message}</p>}
    </form>
  );
}
