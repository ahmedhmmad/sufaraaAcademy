'use client';

import { useState } from 'react';
import { MoveStatus, ReturningCircles, useStaffMove } from '@/components/StaffCircles';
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
  // D303: حلقاته السابقة في المركز تُعرض لاسترجاعها
  const move = useStaffMove(userId, null, role === 'teacher' && center ? center : null);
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
      <MoveStatus move={move} />
      <ReturningCircles move={move} />
      <button type="button" className={btnPrimary} disabled={busy || !ready || !center || move.loading}
        onClick={() => run(() => rpc('add_staff_to_center', { p_user: userId, p_center: center, p_role: role, p_restore: role === 'teacher' ? move.restore : null }), { success: 'أُضيف إلى المركز', onOk: () => setCenter('') })}>
        إضافة إلى المركز
      </button>
      <p className="text-xs text-ink-muted">مشرف المركز يُعيَّن من صفحة المركز.</p>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
