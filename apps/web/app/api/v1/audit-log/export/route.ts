// D197 (spec/84): تصدير «سجل التعديلات» بالمرشحات نفسها إلى Excel بهوية الأكاديمية (حتى 1000 حركة، الأحدث أولاً).
// الصلاحية audit.read تفرضها القاعدة؛ والتصدير نفسه يُسجَّل في السجل.
import { NextResponse } from 'next/server';
import { actionLabel, formatValue, fieldLabel, tableLabel, valueLines } from '@/lib/audit-labels';
import { auditRpcArgs, formatAt, parseAuditFilters, type AuditRow } from '@/lib/audit-filters';
import { buildTableWorkbook, slashDate } from '@/lib/reports/table-report';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
const MAX = 1000;

function details(r: AuditRow): string {
  const parts = r.old || r.new
    ? valueLines(r.action, r.old, r.new).map((l) => (l.before !== undefined && l.after !== undefined ? `${l.field}: ${l.before} ← ${l.after}` : `${l.field}: ${l.after ?? l.before}`))
    : [
        ...(r.changed_fields?.length ? [`الحقول: ${r.changed_fields.map(fieldLabel).join('، ')}`] : []),
        ...Object.entries(r.meta ?? {}).filter(([k]) => k !== 'table').map(([k, v]) => `${fieldLabel(k)}: ${formatValue(v)}`),
      ];
  const s = parts.join('؛ ');
  return s.length > 400 ? `${s.slice(0, 400)}…` : s || '—';
}

export async function GET(request: Request) {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const f = parseAuditFilters(Object.fromEntries(new URL(request.url).searchParams));
  const { data, error } = await supabase.rpc('audit_log_page', auditRpcArgs({ ...f, before: null }, MAX));
  if (error) return NextResponse.json({ code: error.message }, { status: error.message === 'forbidden' ? 403 : 400 });
  const rows = (data ?? []) as AuditRow[];
  await supabase.rpc('audit_log_exported', { p_filters: { ...f, before: undefined, rows: rows.length } });

  const period = f.from || f.to ? `من ${slashDate(f.from)} إلى ${slashDate(f.to)}` : 'كل المدة';
  const wb = buildTableWorkbook({
    title: 'سجل التعديلات',
    file: 'سجل-التعديلات',
    meta: [
      ['الفترة', period],
      ['عدد الحركات', String(rows.length)],
    ],
    note: rows.length === MAX ? `أول ${MAX} حركة (الأحدث)؛ ضيّق التصفية لعرض الباقي` : undefined,
    landscape: true,
    sections: [
      {
        headers: ['الوقت', 'المنفّذ', 'الحركة', 'البيانات', 'العنصر', 'المركز', 'التفاصيل'],
        rows: rows.map((r) => [
          formatAt(r.at),
          r.actor_name ?? (r.actor_id ? `#${r.actor_id.slice(0, 8)}` : r.entity_type === 'auth' ? 'زائر' : 'النظام'),
          actionLabel(r.action),
          tableLabel(r.entity_type),
          r.entity_name ?? (r.entity_id ? `#${r.entity_id.slice(0, 8)}` : '—'),
          r.center_name ?? '—',
          details(r),
        ]),
        textCols: [1, 4, 6],
        empty: 'لا حركات تطابق التصفية',
      },
    ],
  });
  const buffer = await wb.xlsx.writeBuffer();
  return new NextResponse(buffer as ArrayBuffer, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent('سجل-التعديلات.xlsx')}`,
      'cache-control': 'private, no-store',
    },
  });
}
