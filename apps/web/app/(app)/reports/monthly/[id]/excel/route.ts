import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';
import type { ReportData } from '../ReportEditor';

/** تصدير التقرير الشهري إلى Excel (من الدالة نفسها، فالصلاحيات كما في الصفحة). */
export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const { data, error } = await supabase.rpc('get_monthly_report', { p_report: id });
  if (error || !data) return NextResponse.json({ code: error?.message ?? 'not_found' }, { status: error?.message === 'forbidden' ? 403 : 404 });
  const report = data as ReportData;

  const ExcelJS = (await import('exceljs')).default;
  const wb = new ExcelJS.Workbook();
  wb.created = new Date();
  const ws = wb.addWorksheet('التقرير الشهري', { views: [{ rightToLeft: true }] });
  const month = new Date(`${report.report.period}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  ws.addRow([`تقرير ${report.circle.name}`]).font = { bold: true, size: 14 };
  ws.addRow([`المركز: ${report.center?.name ?? '—'}`, `المعلم: ${report.teacher ?? '—'}`, `الشهر: ${month}`]);
  ws.addRow([]);
  const head = ws.addRow(['الطالب', 'الحفظ الجديد (صفحات)', 'المراجعة (صفحات)', 'أيام الحضور', 'أتم القرآن', 'ملاحظات المعلم']);
  head.font = { bold: true };
  for (const r of report.rows) {
    ws.addRow([r.name, r.new_quarters / 4, r.review_quarters / 4, r.attendance_days, r.completed_quran ? 'نعم' : 'لا', r.teacher_notes ?? '']);
  }
  ws.columns = [{ width: 28 }, { width: 22 }, { width: 22 }, { width: 14 }, { width: 12 }, { width: 46 }];
  const buffer = await wb.xlsx.writeBuffer();
  const name = encodeURIComponent(`تقرير-${report.circle.name}-${report.report.period.slice(0, 7)}.xlsx`);
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${name}`,
    },
  });
}
