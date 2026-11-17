// تصدير كشف الحلقات أو الدورات القائمة إلى Excel (D112).   GET /reports/circles-list/excel?type=course|hifz
import { NextResponse } from 'next/server';
import { buildCoursesListWorkbook, LIST_TEXT, type ListKind } from '@/lib/reports/courses-list-xlsx';
import { loadCirclesList } from '@/lib/server/circles-list';
import { createSupabaseServer } from '@/lib/supabase/server';

export async function GET(request: Request) {
  const t = new URL(request.url).searchParams.get('type');
  const kind: ListKind = t === 'hifz' ? 'hifz' : 'course';
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const rows = await loadCirclesList(supabase, kind);
  const today = new Date().toISOString().slice(0, 10);
  const buffer = await buildCoursesListWorkbook(rows, today, kind).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${LIST_TEXT[kind].file}-${today}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
