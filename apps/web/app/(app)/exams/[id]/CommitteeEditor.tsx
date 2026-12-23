'use client';

import { useState } from 'react';
import { btnGhost, btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { parseExternal, type CommitteeStaff } from '@/lib/course-committee';
import { useAction } from '@/lib/use-action';
import { CommitteePicker } from '../CommitteePicker';

/** تعديل لجنة اختبار الدورة قبل بدء الرصد (spec/119) */
export function CommitteeEditor({ examId, version, staff, selected, external }: { examId: string; version: number; staff: CommitteeStaff[]; selected: string[]; external: string[] }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [members, setMembers] = useState(selected);
  const [ext, setExt] = useState(external.join('\n'));
  if (!open) return <button type="button" className={btnGhost} disabled={!ready} onClick={() => setOpen(true)}>تعديل اللجنة</button>;
  return (
    <div className="space-y-3">
      <CommitteePicker staff={staff} members={members} onMembers={setMembers} external={ext} onExternal={setExt} />
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready || !(members.length || parseExternal(ext).length)}
          onClick={() => run(() => rpc('set_course_exam_committee', { p_exam: examId, p_committee: members, p_external: parseExternal(ext), p_expected_version: version }), { onOk: () => setOpen(false) })}
        >
          حفظ اللجنة
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>إغلاق</button>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </div>
  );
}
