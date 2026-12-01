// اقتراح قراءة خلايا تقرير المعلم (D225 م-3، spec/91 §4): نص الخلية ونوع عمودها وسببها وخلايا صفها، بلا اسم ولا بيانات شخصية.
// الصلاحية والحد الشهري في القاعدة بجلسة المستخدم (teacher_sheet_ai_consume)، والمفتاح يُقرأ بـ service_role ويُفك هنا ولا يغادر الخادم.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { decryptAiKey } from '@/lib/server/ai-settings';
import { chatOpenRouter } from '@/lib/server/openrouter';
import { suggestCells, type AiCell } from '@/lib/server/sheet-ai';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
const NO_STORE = { 'cache-control': 'private, no-store' };
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status, headers: NO_STORE });
const REASON: Record<string, string> = {
  ai_disabled: 'الذكاء الاصطناعي غير مفعَّل في الإعدادات',
  ai_limit_reached: 'بلغت طلبات الذكاء الاصطناعي حدها الشهري (من الإعدادات)',
};

const str = (v: unknown, max: number) => (typeof v === 'string' ? v.slice(0, max) : undefined);
/** سياق الصف: أربعة نصوص قصيرة فقط (لا اسم الطالب ولا غيره) */
function ctxOf(v: unknown): AiCell['context'] {
  if (!v || typeof v !== 'object') return undefined;
  const o = v as Record<string, unknown>;
  return { program: str(o.program, 80) ?? '', from: str(o.from, 80) ?? '', to: str(o.to, 80) ?? '', pages: str(o.pages, 80) ?? '' };
}

export async function POST(request: Request) {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const body = (await request.json().catch(() => null)) as { circle_id?: unknown; cells?: unknown } | null;
  const circle = typeof body?.circle_id === 'string' && UUID_RE.test(body.circle_id) ? body.circle_id : null;
  const cells = Array.isArray(body?.cells)
    ? (body!.cells as unknown[])
        .filter((c): c is AiCell => {
          const x = c as AiCell;
          return typeof x?.id === 'string' && x.id.length <= 20 && (x.column === 'range' || x.column === 'program') && typeof x.text === 'string' && x.text.trim().length > 0 && x.text.length <= 80;
        })
        .map((c) => ({ id: c.id, column: c.column, text: c.text.trim(), reason: str(c.reason, 160), context: ctxOf(c.context) }))
    : [];
  if (!circle || !cells.length || cells.length > 50) return fail(400, 'validation_failed', 'لا خلايا صالحة للاقتراح');

  const { data, error } = await createAdminClient().rpc('admin_ai_runtime');
  if (error) return fail(500, 'internal', 'تعذّرت قراءة إعداد الذكاء الاصطناعي');
  const rt = data as { enabled: boolean; key_enc: string | null; model: string; fallback_model: string | null };
  if (!rt.enabled || !rt.key_enc) return fail(400, 'invalid_state', REASON.ai_disabled!);
  let key: string;
  try {
    key = decryptAiKey(rt.key_enc);
  } catch {
    return fail(500, 'internal', 'تعذّر فك مفتاح OpenRouter المحفوظ: احفظه من جديد في الإعدادات');
  }
  const out = await suggestCells(cells, {
    model: rt.model,
    fallback: rt.fallback_model,
    chat: (model, system, userText) => chatOpenRouter(key, model, system, userText),
    consume: async () => {
      const r = await supabase.rpc('teacher_sheet_ai_consume', { p_circle: circle, p_n: cells.length });
      if (!r.error) return null;
      let reason = '';
      try {
        reason = (JSON.parse(r.error.details ?? '{}') as { reason?: string }).reason ?? '';
      } catch {
        reason = '';
      }
      return r.error.message === 'forbidden' ? 'لا تملك صلاحية رفع تقرير هذه الحلقة' : REASON[reason] ?? 'تعذّر احتساب الطلب';
    },
  });
  return NextResponse.json(out, { headers: NO_STORE });
}
