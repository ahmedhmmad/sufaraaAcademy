// عرض صورة فعالية (الصلاحية من RLS: من يرى الفعالية يرى صورها) وحذفها (معلم الحلقة أو مشرف المركز). D141.
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { readArchiveFile, removeArchiveFile } from '@/lib/server/archive-files';
import { UUID_RE } from '@/lib/uuid';

async function session() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return { supabase, user };
}

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return new NextResponse('not found', { status: 404 });
  const { supabase, user } = await session();
  if (!user) return new NextResponse('unauthenticated', { status: 401 });
  const { data: f } = await supabase.from('activity_photos').select('file_key, file_mime').eq('id', id).maybeSingle();
  if (!f) return new NextResponse('not found', { status: 404 });
  let bytes: Buffer;
  try {
    bytes = await readArchiveFile(f.file_key);
  } catch {
    return new NextResponse('file missing', { status: 404 });
  }
  return new NextResponse(new Uint8Array(bytes), {
    headers: { 'content-type': f.file_mime, 'cache-control': 'private, max-age=300', 'x-content-type-options': 'nosniff' },
  });
}

export async function DELETE(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const { supabase, user } = await session();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const { data: key, error } = await supabase.rpc('delete_activity_photo', { p_photo: id });
  if (error || typeof key !== 'string') {
    const status = error?.message === 'forbidden' ? 403 : 404;
    return NextResponse.json({ code: error?.message ?? 'not_found' }, { status });
  }
  await removeArchiveFile(key);
  return NextResponse.json({ deleted: true });
}
