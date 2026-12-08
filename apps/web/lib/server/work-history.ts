// السجل السابق لكل طالب (آخر أعمال مسجَّلة قبل اليوم) للوحة التسجيل الكاملة: في «اليوم» للمعلم وفي «أعمال اليوم» بصفحة الحلقة.
// فصل التقدم بين البرامج (spec/106): لكل طالب أعمال برنامجه الحالي فقط (null = تحفيظ)، والمرشح في الاستعلام نفسه
// ولكل طالب حده، فلا تُزيح أعمالُ برنامج آخر أو طلابٍ آخرين آخرَ حفظ له. ويُضمن آخر حفظ جديد ولو كثرت المراجعات بعده.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { HistoryItem } from '@/app/(app)/today/TeacherBoard';

const CAP = 12;
const COLS = 'student_id, work_date, kind, quarters, note, start_idx, end_idx, program';
type Row = { student_id: string; work_date: string; kind: HistoryItem['kind']; quarters: number; note: string | null; start_idx: number | null; end_idx: number | null; program: string | null };

function base(supabase: SupabaseClient, studentId: string, program: string | null, date: string) {
  const p = program ?? 'hifz';
  const q = supabase.from('student_work').select(COLS).eq('student_id', studentId).is('voided_at', null).lt('work_date', date);
  return p === 'hifz' ? q.or('program.eq.hifz,program.is.null') : q.eq('program', p);
}

export async function loadWorkHistory(supabase: SupabaseClient, students: { student_id: string; program: string | null }[], date: string): Promise<Record<string, HistoryItem[]>> {
  const history: Record<string, HistoryItem[]> = {};
  await Promise.all(
    students.map(async (s) => {
      const [recent, lastNew] = await Promise.all([
        base(supabase, s.student_id, s.program, date).order('work_date', { ascending: false }).limit(CAP),
        base(supabase, s.student_id, s.program, date).eq('kind', 'new_memorization').not('end_idx', 'is', null).order('work_date', { ascending: false }).limit(1),
      ]);
      if (recent.error) throw new Error(recent.error.message);
      if (lastNew.error) throw new Error(lastNew.error.message);
      const rows = (recent.data ?? []) as Row[];
      const ln = ((lastNew.data ?? []) as Row[])[0];
      if (ln && !rows.some((r) => r.kind === 'new_memorization' && r.end_idx != null)) rows.push(ln);
      if (rows.length) history[s.student_id] = rows.map((r) => ({ date: r.work_date, kind: r.kind, quarters: r.quarters, note: r.note, start: r.start_idx, end: r.end_idx, program: r.program }));
    }),
  );
  return history;
}
