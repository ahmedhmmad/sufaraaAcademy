'use client';

// طلب طالب من مركز آخر: إلى دورة ضمٌّ ويبقى في مركزه وحلقته (D296)، وإلى حلقة تحفيظ نقلٌ إلى المركز (D300). يوافق مشرف مركزه ثم مشرف المركز.
import { useState } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { defaultProgramOf } from '@/lib/default-program';
import type { OtherCenterStudent } from '@/lib/student-find';
import { useAction } from '@/lib/use-action';
import { offeredPrograms, ProgramField } from './HifzEnrollCard';
import type { TeacherFormCircle } from './TeacherStudentForm';

export function JoinRequest({ circle, student, hifzPrograms }: { circle: TeacherFormCircle; student: OtherCenterStudent; hifzPrograms: { code: string; name: string }[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [reason, setReason] = useState('');
  const course = circle.type === 'course';
  const offered = offeredPrograms(circle, hifzPrograms);
  const [program, setProgram] = useState(defaultProgramOf(offered.map((p) => p.code), circle.default_program));
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
      <div className="text-lg font-bold text-navy">{student.full_name}</div>
      <p className="text-sm text-ink">
        طالب في {student.center}. يوافق مشرف مركزه ثم مشرف مركزك، {course ? 'فينضم إلى الدورة ويبقى في حلقته ومركزه.' : 'فينتقل إلى مركزك وحلقتك بسجله كاملاً، وتبقى دوراته كما هي.'}
      </p>
      {done ? (
        <Notice kind="success">{done}</Notice>
      ) : (
        <>
          <ProgramField value={program} onChange={setProgram} offered={offered} />
          <textarea aria-label={course ? 'سبب الضم' : 'سبب النقل'} rows={2} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} placeholder={`${course ? 'سبب الضم' : 'سبب النقل'} (يراه المشرفان)`} className={inputCls} />
          <button type="button" className={btnPrimary} disabled={busy || !ready || reason.trim().length < 3}
            onClick={() => run(() => course
              ? rpc('request_course_join', { p_circle: circle.id, p_student: student.id, p_reason: reason })
              : rpc('request_hifz_transfer_in', { p_circle: circle.id, p_student: student.id, p_program: program || null, p_reason: reason }),
              { success: `أُرسل طلب ${course ? 'الضم' : 'النقل'}، ومتابعته في «الطلاب»`, refresh: false })}>
            {busy ? 'جارٍ الإرسال…' : course ? `طلب ضمه إلى «${circle.name}»` : `طلب نقله إلى «${circle.name}»`}
          </button>
        </>
      )}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
