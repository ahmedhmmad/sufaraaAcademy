'use client';

// D300 (spec/132): تأكيد تسجيل طالب من المركز في حلقة التحفيظ. من كان في حلقة أخرى بالمركز ينتقل فوراً بلا موافقة، وتبقى دوراته.
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { defaultProgramOf } from '@/lib/default-program';
import { useAction } from '@/lib/use-action';
import type { TeacherFormCircle } from './TeacherStudentForm';

export interface CenterStudent { id: string; full_name: string; current_circle: string | null }

export const offeredPrograms = (circle: TeacherFormCircle, all: { code: string; name: string }[]) =>
  circle.type === 'hifz' ? all.filter((p) => circle.programs.includes(p.code)) : [];

export function ProgramField({ value, onChange, offered }: { value: string; onChange: (v: string) => void; offered: { code: string; name: string }[] }) {
  if (!offered.length) return null;
  return (
    <Field label="البرنامج" htmlFor="he-program">
      <select id="he-program" value={value} onChange={(e) => onChange(e.target.value)} className={inputCls}>
        {offered.map((p) => <option key={p.code} value={p.code}>{p.name}</option>)}
      </select>
    </Field>
  );
}

export function HifzEnrollCard({ circle, student, hifzPrograms, onDone }: { circle: TeacherFormCircle; student: CenterStudent; hifzPrograms: { code: string; name: string }[]; onDone: (message: string) => void }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const offered = offeredPrograms(circle, hifzPrograms);
  const [program, setProgram] = useState(defaultProgramOf(offered.map((p) => p.code), circle.default_program));
  const moving = !!student.current_circle;
  return (
    <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
      <div className="text-lg font-bold text-navy">{student.full_name}</div>
      <p className="text-sm text-ink">
        {moving
          ? <>هو الآن في حلقة «<b>{student.current_circle}</b>». ينتقل إلى حلقتك فوراً بلا موافقة، ويبقى سجله ودوراته كما هي.</>
          : 'ليس في حلقة تحفيظ الآن. وإن كان في دورة فيبقى فيها.'}
      </p>
      <div className="flex flex-wrap items-end gap-3">
        <ProgramField value={program} onChange={setProgram} offered={offered} />
        <button type="button" className={btnPrimary} disabled={busy || !ready}
          onClick={() => run(() => rpc('enroll_student', { p_student: student.id, p_circle: circle.id, p_client_op_id: crypto.randomUUID(), p_program: program || null }), {
            refresh: false,
            onOk: () => {
              onDone(moving ? `نُقل ${student.full_name} إلى «${circle.name}»` : `سُجِّل ${student.full_name} في «${circle.name}»`);
              router.refresh();
            },
          })}>
          {busy ? 'جارٍ التسجيل…' : moving ? `نقله إلى «${circle.name}»` : `تسجيله في «${circle.name}»`}
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
