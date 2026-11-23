// وصف تقرير جدولي (D137) بصيغة JSON لتطبيق المعلم (D158 م-د): الجدول نفسه الذي يصدّره الويب Excel وPDF، من المحمِّل نفسه وبصلاحية المستخدم.
//   GET /api/v1/report-table/<key>?<فلاتر الشاشة>[&format=xlsx]   (توكن التطبيق أو كوكي الويب)
// وformat=xlsx يرجع ملف Excel نفسه الذي يصدّره الويب (/reports/table/<key>/excel)، لأن مسارات الصفحات يحوّلها الوسيط إلى الدخول بلا كوكي.
import { NextResponse } from 'next/server';
import type { MeFull } from '@/lib/me';
import { buildTableWorkbook, fridayCols } from '@/lib/reports/table-report';
import { REPORT_TABLES } from '@/lib/server/report-tables';
import { requestSession } from '@/lib/server/request-session';

export async function GET(request: Request, { params }: { params: Promise<{ key: string }> }) {
  const { key } = await params;
  const load = REPORT_TABLES[key];
  if (!load) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const { supabase, user } = await requestSession(request);
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const { data: me } = await supabase.rpc('me');
  if (!me) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  const { format, ...sp } = Object.fromEntries(new URL(request.url).searchParams);
  const report = await load(supabase, me as MeFull, sp);
  if (!report) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  if (format === 'xlsx') {
    const buffer = await buildTableWorkbook(report).xlsx.writeBuffer();
    return new NextResponse(buffer as ArrayBuffer, {
      headers: {
        'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${report.file}.xlsx`)}`,
        'cache-control': 'private, no-store',
      },
    });
  }
  // أعمدة الجمعة للتظليل كما في الكشفين (D153)
  return NextResponse.json(
    { ...report, sections: report.sections.map((s) => ({ ...s, fridays: fridayCols(s) })) },
    { headers: { 'cache-control': 'private, no-store' } },
  );
}
