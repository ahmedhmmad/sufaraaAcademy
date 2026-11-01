// تنزيل ملف الشهادة: لمن يقرؤها (الطاقم بنطاقه، والطالب وولي الأمر للصادرة)، والملف نفسه الذي خُتمت بصمته.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { readCertFile } from '@/lib/server/cert-files';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return new NextResponse('not found', { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return new NextResponse('unauthenticated', { status: 401 });
  const { data: detail } = await supabase.rpc('certificate_detail', { p_cert: id });
  if (!detail) return new NextResponse('not found', { status: 404 });
  const { data: f } = await createAdminClient().rpc('admin_certificate_file', { p_cert: id });
  const file = f as { pdf_key: string | null; serial: string } | null;
  if (!file?.pdf_key) return new NextResponse('not issued', { status: 404 });
  let bytes: Buffer;
  try {
    bytes = await readCertFile('pdf', file.pdf_key);
  } catch {
    return new NextResponse('file missing', { status: 404 });
  }
  return new NextResponse(new Uint8Array(bytes), {
    headers: {
      'content-type': 'application/pdf',
      'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${file.serial}.pdf`)}`,
      'x-content-type-options': 'nosniff',
      'cache-control': 'private, no-store',
    },
  });
}
