'use client';

// قائمة «برامج التحفيظ» (D128) للواجهات: تُجلب مرة وتُحفظ للصفحة، وإلى أن تصل تُعرض الأسماء الثابتة.
import { useEffect, useState } from 'react';
import { STUDENT_PROGRAM_SHORT } from '@/lib/labels';
import { createSupabaseBrowser } from '@/lib/supabase/client';

export interface HifzProgramRow { code: string; name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null; active: boolean; has_exam: boolean; exam_pass_mark: number; exam_template_id: string | null }

let cache: HifzProgramRow[] | null = null;
let pending: Promise<HifzProgramRow[]> | null = null;

function load(): Promise<HifzProgramRow[]> {
  if (cache) return Promise.resolve(cache);
  pending ??= Promise.resolve(createSupabaseBrowser().from('hifz_programs').select('code, name, measure, book_title, book_pages, active, has_exam, exam_pass_mark, exam_template_id').is('course_program_id', null).order('position'))
    .then(({ data }) => (cache = (data as HifzProgramRow[] | null) ?? []))
    .catch(() => []);
  return pending;
}

export function useHifzPrograms() {
  const [rows, setRows] = useState<HifzProgramRow[] | null>(cache);
  useEffect(() => { if (!cache) void load().then(setRows); }, []);
  const name = (code: string | null | undefined) => (code ? rows?.find((r) => r.code === code)?.name ?? STUDENT_PROGRAM_SHORT[code] ?? code : '');
  return { rows: rows ?? [], name };
}
