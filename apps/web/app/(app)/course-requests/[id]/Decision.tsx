'use client';

import Link from 'next/link';
import { useState } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function Decision({ requestId, workflow, canEdit, canCancel }: {
  requestId: string;
  workflow: { id: string; step: number; version: number } | null;
  canEdit: boolean;
  canCancel: boolean;
}) {
  const { busy, error, ready, run, setError } = useAction();
  const [comment, setComment] = useState('');

  function act(action: 'approve' | 'return' | 'reject') {
    if (action !== 'approve' && comment.trim().length < 3) {
      setError('اكتب السبب (ثلاثة أحرف على الأقل)');
      return;
    }
    void run(() =>
      rpc('act_on_approval', { p_instance: workflow!.id, p_step_no: workflow!.step, p_expected_version: workflow!.version, p_action: action, p_comment: comment.trim() || null }),
    );
  }

  if (!workflow && !canEdit && !canCancel) return null;
  return (
    <Card title={workflow ? 'قرارك' : undefined}>
      <div className="space-y-3">
        {workflow ? (
          <>
            <Field label="السبب أو الملاحظة" htmlFor="cr-comment" hint="إلزامي للإعادة والرفض">
              <textarea id="cr-comment" value={comment} onChange={(e) => setComment(e.target.value)} maxLength={2000} rows={2} className={inputCls} />
            </Field>
            <div className="flex flex-wrap gap-2">
              <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => act('approve')}>اعتماد</button>
              <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => act('return')}>إعادة للتعديل</button>
              <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => act('reject')}>رفض</button>
            </div>
          </>
        ) : null}
        <div className="flex flex-wrap gap-2">
          {canEdit ? <Link href={`/course-requests/new?edit=${requestId}`} className={btnPrimary}>تعديل وإعادة الإرسال</Link> : null}
          {canCancel ? (
            <button type="button" className={btnGhost} disabled={busy || !ready}
              onClick={() => { if (window.confirm('إلغاء هذا الطلب؟')) void run(() => rpc('cancel_course_request', { p_id: requestId })); }}>
              إلغاء الطلب
            </button>
          ) : null}
        </div>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </Card>
  );
}
