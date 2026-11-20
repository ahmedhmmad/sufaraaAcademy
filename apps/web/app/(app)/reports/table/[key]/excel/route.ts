// تصدير شاشات التقارير الجدولية إلى Excel (D137).   GET /reports/table/<key>/excel?<فلاتر الشاشة>
import { NextResponse } from 'next/server';
import type { MeFull } from '@/lib/me';
import { buildTableWorkbook } from '@/lib/reports/table-report';
import { REPORT_TABLES } from '@/lib/server/report-tables';
import { createSupabaseServer } from '@/lib/supabase/server';

export async function GET(request: Request, { params }: { params: Promise<{ key: string }> }) {
  const { key } = await params;
  const load = REPORT_TABLES[key];
  if (!load) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const { data: me } = await supabase.rpc('me');
  if (!me) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  const sp = Object.fromEntries(new URL(request.url).searchParams);
  const report = await load(supabase, me as MeFull, sp);
  if (!report) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  const buffer = await buildTableWorkbook(report).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${report.file}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
