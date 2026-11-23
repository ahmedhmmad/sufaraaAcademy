// تصدير تقرير الحلقة/الدورة الشهري إلى Excel (D80). الصلاحية reports.export تُفحص في القاعدة (get_circle_month_export).
//   GET /reports/export/<circle>/excel?m=2026-10
import { NextResponse } from 'next/server';
import { exportFileBase, monthParam, type CircleExport } from '@/lib/reports/circle-export';
import { buildCircleWorkbook } from '@/lib/reports/excel';
import { requestSession } from '@/lib/server/request-session';
import { withMonthActivities } from '@/lib/server/month-activities';
import { UUID_RE } from '@/lib/uuid';

export async function GET(request: Request, context: { params: Promise<{ circle: string }> }) {
  const { circle } = await context.params;
  const period = monthParam(new URL(request.url).searchParams.get('m'));
  if (!UUID_RE.test(circle) || !period) return NextResponse.json({ code: 'validation_failed' }, { status: 400 });
  // كوكي الويب أو توكن التطبيق (D162: التقرير الشهري في التطبيق عبر /api/v1/monthly-excel)
  const { supabase, user } = await requestSession(request);
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const { data, error } = await supabase.rpc('get_circle_month_export', { p_circle: circle, p_period: period });
  if (error || !data) {
    const code = error?.message === 'forbidden' ? 403 : 404;
    return NextResponse.json({ code: error?.message ?? 'not_found' }, { status: code });
  }
  const report = await withMonthActivities(supabase, data as CircleExport);
  const buffer = await buildCircleWorkbook(report).xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${exportFileBase(report)}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
