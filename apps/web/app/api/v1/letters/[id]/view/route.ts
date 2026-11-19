// عرض الكتاب داخل الموقع (D131): الصفحة نفسها التي تُطبع PDF، لتُتابَع قراءة المستلم (المدة والوصول إلى الآخر).
// لمن له حق الاطلاع فقط (المستلمون والموقّعون والإدارة والمنشئ).
import { NextResponse } from 'next/server';
import type { AcademyContacts } from '@/lib/contacts';
import { createAdminClient } from '@/lib/server/admin-client';
import { letterHtml, type LetterRenderData } from '@/lib/server/letter-render';
import { letterVerifyUrl, loadLetterFont } from '@/lib/server/letters';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return new NextResponse('not found', { status: 404 });
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return new NextResponse('unauthenticated', { status: 401 });
  const { data: mine } = await supabase.rpc('get_letter', { p_id: id });
  const l = mine as { status: string } | null;
  if (!l || (l.status !== 'issued' && l.status !== 'cancelled')) return new NextResponse('not found', { status: 404 });
  const { data } = await createAdminClient().rpc('admin_letter_render_data', { p_id: id });
  if (!data) return new NextResponse('not found', { status: 404 });
  const d = data as LetterRenderData;
  const { data: contacts } = await supabase.rpc('get_academy_contacts');
  let html = await letterHtml(d, letterVerifyUrl(d.verify_code), (contacts as AcademyContacts | null) ?? null, await loadLetterFont());
  // على الشاشة: صفحة بعرض A4 في وسط الإطار
  html = html.replace('</head>', '<style>@media screen { html { background: #fff; } body { margin: 0 auto; max-width: 210mm; } }</style></head>');
  return new NextResponse(html, { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'private, no-store', 'x-frame-options': 'SAMEORIGIN' } });
}
