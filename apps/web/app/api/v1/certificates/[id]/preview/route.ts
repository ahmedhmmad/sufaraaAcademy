// معاينة الشهادة بالتوقيعات المختارة قبل الموافقة (D93): لا تُحفظ ولا تُختم.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { certificateHtml, htmlToPdf, type RenderData } from '@/lib/server/cert-render';
import { verifyUrl } from '@/lib/server/certificates';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const supabase = await createSupabaseServer();
  const { data } = await supabase.rpc('certificate_detail', { p_cert: id });
  if (!(data as { can_preview?: boolean } | null)?.can_preview) return NextResponse.json({ code: 'forbidden', message_ar: 'المعاينة لمن يعتمد الشهادة أو يوافق عليها' }, { status: 403 });
  const q = new URL(request.url).searchParams;
  const signatories = (q.get('signatories') ?? '').split(',').filter((x) => UUID_RE.test(x));
  const { data: render, error } = await createAdminClient().rpc('admin_certificate_preview_data', {
    p_cert: id,
    p_signatories: signatories,
    p_supervisor: q.get('supervisor') === '1',
    p_teacher: q.get('teacher') === '1',
    p_committee: (q.get('committee') ?? '').split(',').filter((x) => UUID_RE.test(x)),
  });
  if (error || !render) return NextResponse.json({ code: 'not_found' }, { status: 404 });
  const d = render as RenderData;
  const pdf = await htmlToPdf(await certificateHtml(d, new Date(), verifyUrl(d.verify_code)));
  return new NextResponse(new Uint8Array(pdf), { headers: { 'content-type': 'application/pdf', 'content-disposition': 'inline', 'cache-control': 'no-store' } });
}
