'use client';

// «إضافة طلاب» لحلقة تحفيظ أو دورة محددة مسبقاً (D297، D300): من طلاب المركز، أو طالب جديد، أو من مركز آخر؛ بلا قائمة حلقات أو دورات.
import { useState } from 'react';
import { CourseStudentPicker } from './CourseStudentPicker';
import { ExistingStudentEnroll } from './ExistingStudentEnroll';
import { HifzStudentPicker } from './HifzStudentPicker';
import { TeacherStudentForm, type TeacherFormCircle } from './TeacherStudentForm';

const WAYS = [
  ['center', 'من طلاب المركز'],
  ['new', 'طالب جديد'],
  ['other', 'من مركز آخر'],
] as const;

export function CircleStudents({ circle, hifzPrograms, coursePrograms }: {
  circle: TeacherFormCircle;
  hifzPrograms: { code: string; name: string; measure?: string }[];
  coursePrograms: { id: string; name: string }[];
}) {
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
        <TeacherStudentForm circles={[circle]} hifzPrograms={hifzPrograms} coursePrograms={coursePrograms} />
      ) : (
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          {way === 'other' ? (
            <ExistingStudentEnroll circle={circle} hifzPrograms={hifzPrograms} />
          ) : circle.type === 'course' ? (
            <CourseStudentPicker circleId={circle.id} circleName={circle.name} />
          ) : (
            <HifzStudentPicker circle={circle} hifzPrograms={hifzPrograms} />
          )}
        </div>
      )}
    </section>
  );
}
