'use client';

// «إضافة طالب» للمعلم (D147 + D186): طالب جديد بنموذجه، أو طالب مسجَّل سابقاً في مركزه بلا حلقة (بالهوية).
import { useState } from 'react';
import { ExistingStudentEnroll } from './ExistingStudentEnroll';
import { TeacherStudentForm, type TeacherFormCircle } from './TeacherStudentForm';

const tab = 'rounded-lg px-4 py-2 text-sm font-bold';

export function TeacherAddStudent(props: {
  circles: TeacherFormCircle[];
  hifzPrograms: { code: string; name: string; measure?: string }[];
  coursePrograms: { id: string; name: string }[];
}) {
  const [mode, setMode] = useState<'new' | 'existing'>('new');
  return (
    <div className="space-y-5">
      <div role="tablist" className="inline-flex gap-1 rounded-xl border border-line bg-white p-1">
        {(
          [
            ['new', 'طالب جديد'],
            ['existing', props.circles.some((c) => c.type === 'course') ? 'طالب من المركز أو مركز آخر' : 'طالب مسجَّل سابقاً'],
          ] as const
        ).map(([k, label]) => (
          <button key={k} type="button" role="tab" aria-selected={mode === k} onClick={() => setMode(k)}
            className={`${tab} ${mode === k ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}>
            {label}
          </button>
        ))}
      </div>
      {mode === 'new' ? <TeacherStudentForm {...props} /> : <ExistingStudentEnroll circles={props.circles} hifzPrograms={props.hifzPrograms} />}
    </div>
  );
}
