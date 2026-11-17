// تصدير «كشف الدورات القائمة» إلى Excel (D112): الدورات النشطة التي يراها المستخدم (RLS)، بمركزها ومعلمها
// وتاريخي البداية والنهاية المتوقعة وعدد طلابها النشطين ونظامها.   GET /reports/courses-list/excel
import { NextResponse } from 'next/server';
import { buildCoursesListWorkbook, type CourseListRow } from '@/lib/reports/courses-list-xlsx';
import { createSupabaseServer } from '@/lib/supabase/server';

export async function GET() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });

  const [circles, teachers, enrolled] = await Promise.all([
    supabase.from('circles').select('id, name, start_date, delivery_mode, centers(name), courses(start_date, end_date)').eq('type', 'course').eq('active', true),
    supabase.from('circle_teachers').select('circle_id, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    supabase.from('enrollments').select('circle_id').eq('status', 'active'),
  ]);
  const err = circles.error ?? teachers.error ?? enrolled.error;
  if (err) return NextResponse.json({ code: err.message }, { status: 500 });

  const teacherOf = new Map<string, string>();
  for (const t of teachers.data ?? []) teacherOf.set(t.circle_id, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '');
  const count = new Map<string, number>();
  for (const e of enrolled.data ?? []) count.set(e.circle_id, (count.get(e.circle_id) ?? 0) + 1);

  const rows: CourseListRow[] = (circles.data ?? []).map((c) => {
    const course = (c.courses as unknown as { start_date: string | null; end_date: string | null }[] | { start_date: string | null; end_date: string | null } | null) ?? null;
    const k = Array.isArray(course) ? course[0] : course;
    return {
      center: (c.centers as unknown as { name: string } | null)?.name ?? '',
      course: c.name,
      teacher: teacherOf.get(c.id) || null,
      start_date: k?.start_date ?? c.start_date ?? null,
      end_date: k?.end_date ?? null,
      students: count.get(c.id) ?? 0,
      delivery_mode: c.delivery_mode ?? null,
    };
  });
  const today = new Date().toISOString().slice(0, 10);
  const buffer = await buildCoursesListWorkbook(rows, today).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`كشف-الدورات-القائمة-${today}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
