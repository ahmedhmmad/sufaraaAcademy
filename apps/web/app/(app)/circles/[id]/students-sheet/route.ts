// ملف بيانات طلاب الحلقة (D173، spec/71 م-2): Excel للتنزيل، أو JSON (?format=json) لما في النظام عند الرفع والمقارنة.
// الصلاحية في القاعدة: لا يدخل الملف إلا من يعدّله المستخدم (students.edit)، والحفظ لاحقاً بالدالتين الموحَّدتين.
import ExcelJS from 'exceljs';
import { NextResponse } from 'next/server';
import { buildStudentsWorkbook } from '@/lib/import/students-sheet';
import { polishWorkbook } from '@/lib/reports/xlsx-polish';
import { loadStudentsSheet } from '@/lib/server/students-sheet-load';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'validation_failed' }, { status: 400 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const d = await loadStudentsSheet(supabase, id);
  if (!d) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  if (!d.rows.length) return NextResponse.json({ code: 'forbidden', message: 'لا طلاب في هذه الحلقة تملك تعديلهم' }, { status: 403 });

  if (new URL(request.url).searchParams.get('format') === 'json') {
    return NextResponse.json({ meta: d.meta, rows: d.rows }, { headers: { 'cache-control': 'private, no-store' } });
  }
  const wb = buildStudentsWorkbook(ExcelJS, d.meta, d.rows, d.infer);
  // الرؤوس والخط والعرض كبقية تقارير الأكاديمية (D134، D136)، على ورقة البيانات وحدها
  polishWorkbook(wb);
  const buffer = await wb.xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`بيانات طلاب ${d.meta.circle.name}.xlsx`)}`,
      'cache-control': 'private, no-store',
    },
  });
}
