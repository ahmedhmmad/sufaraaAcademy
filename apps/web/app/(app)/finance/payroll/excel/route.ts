// تصدير كشف الرواتب الشهري إلى Excel، ورقة لكل مركز (D119).   GET /finance/payroll/excel?run=…&center=…
import { NextResponse } from 'next/server';
import { buildPaySheetWorkbook, loadPaySheet } from '@/lib/reports/payroll-sheet';
import { createSupabaseServer } from '@/lib/supabase/server';

export async function GET(request: Request) {
  const sp = new URL(request.url).searchParams;
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const sheet = await loadPaySheet(supabase, sp.get('run') ?? '', sp.get('center'));
  if (!sheet) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const buffer = await buildPaySheetWorkbook(sheet).xlsx.writeBuffer();
  const name = `كشف-رواتب-${sheet.period.replace('/', '-')}${sheet.groups.length === 1 ? `-${sheet.groups[0]!.center}` : ''}.xlsx`;
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(name)}`,
      'cache-control': 'private, no-store',
    },
  });
}
