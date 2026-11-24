// تصدير نتائج الدورة إلى Excel (4C). الصلاحية في القاعدة (get_course_evaluation لطاقم الدورة).
import { NextResponse } from 'next/server';
import { buildCourseResultsWorkbook } from '@/lib/reports/course-results-xlsx';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';
import type { CourseSheet } from '@/lib/reports/course-sheet';
import { loadCourseSheet } from '../load';

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'validation_failed' }, { status: 400 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const d: CourseSheet | null = await loadCourseSheet(supabase, id);
  if (!d) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  const buffer = await buildCourseResultsWorkbook(d).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`كشف ${d.course.title}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
