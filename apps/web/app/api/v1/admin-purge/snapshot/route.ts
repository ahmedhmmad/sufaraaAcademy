// D196 (spec/83): نسخة Excel مما سيُحذف، تُحفظ على الخادم وتُنزَّل. لمدير النظام وحده (تفرضه القاعدة في admin_purge_rows).
// ترجع مفتاح النسخة وبصمة المجموعة في الترويسات؛ والتنفيذ يرفض بلا نسخة محفوظة أو ببصمة تغيّرت.
import { NextResponse } from 'next/server';
import { parsePurgeParams, purgeParamsError, purgeRpcArgs } from '@/lib/purge';
import { buildPurgeWorkbook, type PurgeRows } from '@/lib/reports/purge-xlsx';
import { savePurgeSnapshot } from '@/lib/server/purge-files';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
const fail = (status: number, code: string, message_ar: string) =>
  NextResponse.json({ code, message_ar }, { status, headers: { 'cache-control': 'no-store' } });

export async function POST(request: Request) {
  if (request.headers.get('sec-fetch-site') === 'cross-site') return fail(403, 'forbidden', 'طلب من موقع آخر');
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const params = parsePurgeParams(((await request.json().catch(() => ({}))) ?? {}) as Record<string, unknown>);
  const bad = purgeParamsError(params);
  if (bad) return fail(400, 'validation_failed', bad);

  const { data, error } = await supabase.rpc('admin_purge_rows', purgeRpcArgs(params));
  if (error) {
    if (error.message === 'forbidden') return fail(403, 'forbidden', 'هذه العملية لمدير النظام وحده');
    return fail(400, error.message, 'تعذّر إعداد النسخة، راجع المدة والبنود');
  }
  const rows = data as PurgeRows;
  const [{ data: center }, { data: circle }] = await Promise.all([
    params.center ? supabase.from('centers').select('name').eq('id', params.center).maybeSingle() : Promise.resolve({ data: null }),
    params.circle ? supabase.from('circles').select('name').eq('id', params.circle).maybeSingle() : Promise.resolve({ data: null }),
  ]);
  const at = new Date().toISOString();
  const wb = buildPurgeWorkbook(params, rows, { center: (center as { name: string } | null)?.name ?? null, circle: (circle as { name: string } | null)?.name ?? null, at });
  const bytes = new Uint8Array(await wb.xlsx.writeBuffer());
  const key = await savePurgeSnapshot(bytes);
  const file = `نسخة-قبل-الحذف-${params.from}-${params.to}.xlsx`;
  return new NextResponse(bytes, {
    headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename="purge-snapshot.xlsx"; filename*=UTF-8''${encodeURIComponent(file)}`,
      'cache-control': 'private, no-store',
      'x-purge-snapshot': key,
      'x-purge-token': String(rows.token ?? ''),
    },
  });
}
