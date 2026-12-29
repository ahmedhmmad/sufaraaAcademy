'use client';

// «طلاب الدورة» (D297): شاشة واحدة لدورة محددة مسبقاً، بثلاث طرق للإضافة وبلا أي قائمة دورات.
import { useState } from 'react';
import { CourseStudentPicker } from './CourseStudentPicker';
import { ExistingStudentEnroll } from './ExistingStudentEnroll';
import { TeacherStudentForm, type TeacherFormCircle } from './TeacherStudentForm';

const WAYS = [
  ['center', 'من طلاب المركز'],
  ['new', 'طالب جديد'],
  ['other', 'من مركز آخر'],
] as const;

export function CourseStudents({ circle }: { circle: TeacherFormCircle }) {
  const [way, setWay] = useState<(typeof WAYS)[number][0]>('center');
  return (
    <section className="space-y-4">
      <h2 className="text-lg font-extrabold text-navy">إضافة طلاب</h2>
      <div role="tablist" aria-label="طريقة الإضافة" className="inline-flex flex-wrap gap-1 rounded-xl border border-line bg-white p-1">
        {WAYS.map(([k, label]) => (
          <button key={k} type="button" role="tab" aria-selected={way === k} onClick={() => setWay(k)}
            className={`rounded-lg px-4 py-2 text-sm font-bold ${way === k ? 'bg-navy text-white' : 'text-navy hover:bg-navy-50'}`}>
            {label}
          </button>
        ))}
      </div>
      {way === 'new' ? (
        <TeacherStudentForm circles={[circle]} hifzPrograms={[]} coursePrograms={[]} />
      ) : (
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          {way === 'center' ? (
            <CourseStudentPicker circleId={circle.id} circleName={circle.name} />
          ) : (
            <ExistingStudentEnroll circles={[circle]} hifzPrograms={[]} />
          )}
        </div>
      )}
    </section>
  );
}
