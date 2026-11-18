'use client';

import { useState } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/**
 * إضافة موظف قائم إلى مركز معلماً أو موظفاً (D123): لمن أُنشئ بلا مركز، أو لمن يعمل في مركز آخر أيضاً.
 * مشرف المركز يُعيَّن من صفحة المركز (D101: مشرف واحد يحل محل السابق).
 */
export function AddToCenter({ userId, centers }: { userId: string; centers: { id: string; name: string }[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [center, setCenter] = useState('');
  const [role, setRole] = useState<'teacher' | 'staff'>('teacher');
  return (
    <div className="space-y-2">
      <select aria-label="المركز" value={center} onChange={(e) => setCenter(e.target.value)} className={inputCls}>
        <option value="">اختر المركز</option>
        {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
      </select>
      <select aria-label="الدور في المركز" value={role} onChange={(e) => setRole(e.target.value as 'teacher' | 'staff')} className={inputCls}>
        <option value="teacher">معلم</option>
        <option value="staff">موظف</option>
      </select>
      <button type="button" className={btnPrimary} disabled={busy || !ready || !center}
        onClick={() => run(() => rpc('set_center_membership', { p_user: userId, p_center: center, p_role: role, p_active: true, p_valid_from: null, p_valid_to: null }), { success: 'أُضيف إلى المركز', onOk: () => setCenter('') })}>
        إضافة إلى المركز
      </button>
      <p className="text-xs text-ink-muted">مشرف المركز يُعيَّن من صفحة المركز.</p>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
