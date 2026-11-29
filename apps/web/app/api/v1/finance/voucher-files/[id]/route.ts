import { NextResponse } from 'next/server';
import { readArchiveFile } from '@/lib/server/archive-files';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) return new NextResponse(null, { status: 404 });
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return new NextResponse(null, { status: 401 });
  const { data, error } = await supabase.rpc('finance_voucher_file', { p_id: id });
  if (error || !data) return new NextResponse(null, { status: 404 });
  const file = data as { key: string; name: string; mime: string };
  const bytes = await readArchiveFile(file.key).catch(() => null);
  if (!bytes) return new NextResponse(null, { status: 404 });
  return new NextResponse(new Uint8Array(bytes), { headers: {
    'content-type': file.mime,
    'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(file.name)}`,
    'x-content-type-options': 'nosniff',
    'cache-control': 'private, no-store',
  } });
}
