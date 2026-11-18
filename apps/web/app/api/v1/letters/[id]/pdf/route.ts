// ملف الكتاب الصادر (D124): لمن له حق الاطلاع (الإدارة والمنشئ والموقّعون والمستلمون)، ويُسجَّل اطلاع المستلم.
import { NextResponse } from 'next/server';
import { readArchiveFile } from '@/lib/server/archive-files';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated' }, { status: 401 });
  const { data } = await supabase.rpc('letter_file', { p_id: id });
  const f = data as { file_key: string; file_name: string } | null;
  if (!f) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  await supabase.rpc('mark_letter_read', { p_id: id });
  const bytes = await readArchiveFile(f.file_key);
  return new NextResponse(new Uint8Array(bytes), {
    headers: {
      'content-type': 'application/pdf',
      'content-disposition': `inline; filename*=UTF-8''${encodeURIComponent(f.file_name)}`,
      'cache-control': 'private, no-store',
    },
  });
}
