'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { buildProgramExamCandidates } from '@/lib/program-exam';
import { useHifzPrograms } from '@/lib/use-hifz-programs';
import { createSupabaseBrowser } from '@/lib/supabase/client';
import { useAction } from '@/lib/use-action';

interface Props {
  /** حلقات التحفيظ التي يحق للمستخدم إنشاء اختبار فيها */
  circles: { id: string; name: string; center_id: string; programs: string[]; default_program: string | null }[];
  /** معلمو المراكز (أعضاء اللجنة المحتملون) */
  teachers: { user_id: string; name: string; center_id: string }[];
  myId: string;
  today: string;
}

interface Enrolled {
  student_id: string;
  name: string;
  program: string;
  next: string;
}

/** اختبار برنامج بلجنة (spec/107): المعلم يختار طلاب الحلقة وبرنامج كل منهم التالي وأعضاء اللجنة، فيبدأ الرصد فوراً بلا اعتماد. */
export function ProgramExamForm({ circles, teachers, myId, today }: Props) {
  const router = useRouter();
  const { busy, error, ready, run, setError } = useAction();
  const { name: programName } = useHifzPrograms();
  const [open, setOpen] = useState(false);
  const [circleId, setCircleId] = useState('');
  const [rows, setRows] = useState<Enrolled[]>([]);
  const [loading, setLoading] = useState(false);
  const [picked, setPicked] = useState<string[]>([]);
  const [members, setMembers] = useState<string[]>([]);

  const circle = circles.find((c) => c.id === circleId);
  const centerTeachers = useMemo(() => {
    const seen = new Set<string>();
    return teachers.filter((t) => t.center_id === circle?.center_id && !seen.has(t.user_id) && !!seen.add(t.user_id));
  }, [teachers, circle?.center_id]);

  useEffect(() => {
    setRows([]);
    setPicked([]);
    setMembers(circle && centerTeachers.some((t) => t.user_id === myId) ? [myId] : []);
    if (!circle) return;
    let alive = true;
    setLoading(true);
    void Promise.resolve(
      createSupabaseBrowser()
        .from('enrollments')
        .select('student_id, program, students(profiles!students_profile_id_fkey(full_name))')
        .eq('circle_id', circle.id)
        .eq('status', 'active')
        .limit(500),
    ).then(({ data }) => {
      if (!alive) return;
      const list = (data ?? []).map((x) => {
        const prog = (x.program as string | null) ?? '';
        const def = circle.default_program && circle.default_program !== prog ? circle.default_program : '';
        return {
          student_id: x.student_id as string,
          name: (x.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? '—',
          program: prog,
          next: def,
        };
      });
      list.sort((a, b) => a.name.localeCompare(b.name, 'ar'));
      setRows(list);
      setLoading(false);
    });
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [circleId]);

  const setNext = (sid: string, next: string) => setRows((rs) => rs.map((r) => (r.student_id === sid ? { ...r, next } : r)));

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const title = String(f.get('title') ?? '').trim();
    if (title.length < 2) return setError('أكمل: عنوان الاختبار');
    if (!circle) return setError('أكمل: الحلقة');
    const built = buildProgramExamCandidates(rows, picked);
    if ('error' in built) return setError(built.error);
    if (!members.length) return setError('اختر عضواً واحداً على الأقل في لجنة الاختبار');
    const res = await run(
      () =>
        rpc<{ id: string }>('create_program_exam', {
          p_circle: circle.id,
          p_title: title,
          p_candidates: built.candidates,
          p_committee: members,
          p_exam_date: String(f.get('exam_date') || today),
          p_client_op_id: crypto.randomUUID(),
        }),
      { refresh: false },
    );
    if (res) router.push(`/exams/${res.id}`);
  }

  if (!open) {
    return (
      <div>
        <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
          اختبار برنامج بلجنة
        </button>
      </div>
    );
  }

  return (
    <Card title="اختبار برنامج بلجنة">
      <form method="post" onSubmit={onSubmit} className="space-y-4" noValidate>
        <div className="grid gap-3 sm:grid-cols-3">
          <Field label="عنوان الاختبار" htmlFor="pe-title">
            <input id="pe-title" name="title" required minLength={2} maxLength={160} className={inputCls} />
          </Field>
          <Field label="الحلقة" htmlFor="pe-circle">
            <select id="pe-circle" value={circleId} onChange={(e) => setCircleId(e.target.value)} className={inputCls}>
              <option value="" disabled>
                اختر الحلقة
              </option>
              {circles.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </Field>
          <Field label="تاريخ الاختبار" htmlFor="pe-date" hint="تنتهي به فترة البرنامج الحالي ويبدأ التالي">
            <input id="pe-date" name="exam_date" type="date" max={today} defaultValue={today} className={inputCls} />
          </Field>
        </div>

        {circle ? (
          <fieldset className="space-y-2">
            <legend className="text-sm font-medium text-ink">المختبَرون وبرنامج كل منهم التالي (كلهم في برنامج واحد)</legend>
            {loading ? (
              <p className="text-sm text-ink-muted">جارٍ تحميل طلاب الحلقة…</p>
            ) : rows.length ? (
              <div className="max-h-72 divide-y divide-line overflow-y-auto rounded-lg border border-line text-sm">
                {rows.map((r) => (
                  <div key={r.student_id} className="flex flex-wrap items-center gap-3 px-3 py-2">
                    <label className="flex min-w-48 flex-1 items-center gap-2">
                      <input
                        type="checkbox"
                        checked={picked.includes(r.student_id)}
                        onChange={(e) => setPicked(e.target.checked ? [...picked, r.student_id] : picked.filter((x) => x !== r.student_id))}
                      />
                      <span className="font-medium text-navy">{r.name}</span>
                      <span className="text-xs text-ink-muted">{programName(r.program) || 'بلا برنامج'}</span>
                    </label>
                    <select
                      aria-label={`البرنامج التالي — ${r.name}`}
                      value={r.next}
                      onChange={(e) => setNext(r.student_id, e.target.value)}
                      className={`${inputCls} w-48`}
                    >
                      <option value="">البرنامج التالي…</option>
                      {circle.programs
                        .filter((p) => p !== r.program)
                        .map((p) => (
                          <option key={p} value={p}>
                            {programName(p)}
                          </option>
                        ))}
                    </select>
                  </div>
                ))}
              </div>
            ) : (
              <p className="text-sm text-ink-muted">لا طلاب مسجَّلون في هذه الحلقة.</p>
            )}
          </fieldset>
        ) : null}

        {circle ? (
          <fieldset className="space-y-2">
            <legend className="text-sm font-medium text-ink">لجنة الاختبار (معلمو المركز)</legend>
            <div className="grid max-h-48 gap-1 overflow-y-auto rounded-lg border border-line p-2 text-sm sm:grid-cols-2">
              {centerTeachers.map((t) => (
                <label key={t.user_id} className="flex items-center gap-2 py-0.5">
                  <input
                    type="checkbox"
                    checked={members.includes(t.user_id)}
                    onChange={(e) => setMembers(e.target.checked ? [...members, t.user_id] : members.filter((x) => x !== t.user_id))}
                  />
                  {t.name}
                </label>
              ))}
            </div>
            <p className="text-xs text-ink-muted">يرصد الدرجات أي عضو في اللجنة، ويُرسل الكشف إلى مشرف المركز بلا اعتماد مسبق للإنشاء.</p>
          </fieldset>
        ) : null}

        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء الاختبار'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إغلاق
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
