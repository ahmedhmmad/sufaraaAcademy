// Excel للتقرير الإداري الشهري والسنوي (spec/128).   GET /reports/weekly/<id>/excel   الصلاحية من القاعدة (weekly_report.manage)
import { NextResponse } from 'next/server';
import { buildAdminReportWorkbook } from '@/lib/reports/admin-report-xlsx';
import { reportFileBase, type WeeklyReport } from '@/lib/reports/weekly-admin';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const printed = await supabase.rpc('record_weekly_admin_print', { p_report: id });
  const { data, error: readError } = await supabase.rpc('get_weekly_admin_report', { p_report: id });
  const error = readError ?? printed.error;
  if (error) {
    const status = error.message === 'forbidden' ? 403 : error.message === 'not_found' ? 404 : 500;
    return NextResponse.json({ code: status === 500 ? 'internal' : error.message }, { status });
  }
  const r = data as WeeklyReport;
  const buffer = await buildAdminReportWorkbook(r).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${reportFileBase(r)}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
