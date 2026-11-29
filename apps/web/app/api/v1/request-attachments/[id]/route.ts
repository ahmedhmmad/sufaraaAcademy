// عرض مرفق طلبية (الصلاحية من RLS: من يرى الطلبية يرى مرفقها) وحذفه (صاحب المسودة أو المُعادة).
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { INLINE_TYPES, readArchiveFile, removeArchiveFile } from '@/lib/server/archive-files';
import { UUID_RE } from '@/lib/uuid';

async function session() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return { supabase, user };
}

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return new NextResponse('not found', { status: 404 });
  const { supabase, user } = await session();
  if (!user) return new NextResponse('unauthenticated', { status: 401 });
  const { data: a } = await supabase.from('request_attachments').select('file_key, file_name, file_mime').eq('id', id).maybeSingle();
  if (!a) return new NextResponse('not found', { status: 404 });
  let bytes: Buffer;
  try {
    bytes = await readArchiveFile(a.file_key);
  } catch {
    return new NextResponse('file missing', { status: 404 });
  }
  await supabase.rpc('finance_log_invoice_view', { p_id: id });
  const inline = new URL(request.url).searchParams.get('download') !== '1' && INLINE_TYPES.has(a.file_mime);
  return new NextResponse(new Uint8Array(bytes), {
    headers: {
      'content-type': a.file_mime,
      'content-length': String(bytes.length),
      'content-disposition': `${inline ? 'inline' : 'attachment'}; filename*=UTF-8''${encodeURIComponent(a.file_name)}`,
      'x-content-type-options': 'nosniff',
      'cache-control': 'private, no-store',
    },
  });
}

export async function DELETE(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found', message_ar: 'المرفق غير موجود' }, { status: 404 });
  const { supabase, user } = await session();
  if (!user) return NextResponse.json({ code: 'unauthenticated', message_ar: 'سجّل الدخول أولاً' }, { status: 401 });
  const { data: key, error } = await supabase.rpc('delete_request_attachment', { p_attachment: id });
  if (error) {
    const status = error.message === 'forbidden' ? 403 : error.message === 'not_found' ? 404 : 500;
    return NextResponse.json({ code: error.message, message_ar: status === 403 ? 'لا يُحذف المرفق بعد إرسال الطلبية' : 'تعذّر حذف المرفق' }, { status });
  }
  await removeArchiveFile(String(key));
  return NextResponse.json({ deleted: true });
}
