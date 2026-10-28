// عرض/تنزيل ملف وثيقة: الصلاحية من RLS على جدول الأرشيف (لا يُقدَّم ملف لمن لا يرى سجله).
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { INLINE_TYPES, readArchiveFile } from '@/lib/server/archive-files';
import { UUID_RE } from '@/lib/uuid';

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return new NextResponse('not found', { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return new NextResponse('unauthenticated', { status: 401 });
  const { data: doc } = await supabase.from('archive_documents').select('file_key, file_name, file_mime').eq('id', id).maybeSingle();
  if (!doc) return new NextResponse('not found', { status: 404 });
  let bytes: Buffer;
  try {
    bytes = await readArchiveFile(doc.file_key);
  } catch {
    return new NextResponse('file missing', { status: 404 });
  }
  const download = new URL(request.url).searchParams.get('download') === '1';
  const inline = !download && INLINE_TYPES.has(doc.file_mime);
  return new NextResponse(new Uint8Array(bytes), {
    headers: {
      'content-type': doc.file_mime,
      'content-length': String(bytes.length),
      'content-disposition': `${inline ? 'inline' : 'attachment'}; filename*=UTF-8''${encodeURIComponent(doc.file_name)}`,
      'x-content-type-options': 'nosniff',
      'cache-control': 'private, no-store',
    },
  });
}
