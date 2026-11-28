// D197 (spec/84): مرشحات «سجل التعديلات» من رابط الصفحة إلى وسائط audit_log_page (للصفحة والتصدير معاً).
import { ACTION_FILTERS, AUDIT_TABLES } from './audit-labels';

export const AUDIT_TZ = 'Asia/Gaza';
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export interface AuditFilters {
  from: string | null;
  to: string | null;
  actor: string | null;
  center: string | null;
  type: string | null;
  action: string | null;
  subject: string | null;
  before: { at: string; id: number } | null;
}

const pick = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim() : null);

export function parseAuditFilters(sp: Record<string, unknown>): AuditFilters {
  const from = pick(sp.from);
  const to = pick(sp.to);
  const actor = pick(sp.actor);
  const center = pick(sp.center);
  const type = pick(sp.type);
  const action = pick(sp.action);
  const subject = pick(sp.subject);
  const before = pick(sp.before);
  const m = before?.match(/^(.+)\|(\d+)$/);
  return {
    from: from && DATE.test(from) ? from : null,
    to: to && DATE.test(to) ? to : null,
    actor: actor && UUID.test(actor) ? actor : null,
    center: center && UUID.test(center) ? center : null,
    type: type && AUDIT_TABLES[type] ? type : null,
    action: action && ACTION_FILTERS.some(([k]) => k === action) ? action : null,
    subject: subject && subject.length <= 120 ? subject : null,
    before: m && !Number.isNaN(Date.parse(m[1]!)) ? { at: m[1]!, id: Number(m[2]) } : null,
  };
}

/** اليوم التالي لتاريخ (نهاية المدة حصرية) */
function nextDay(d: string): string {
  const t = new Date(`${d}T12:00:00Z`);
  t.setUTCDate(t.getUTCDate() + 1);
  return t.toISOString().slice(0, 10);
}

/** وسائط RPC؛ حدود الأيام بتوقيت الأكاديمية (Postgres يقبل اسم المنطقة في القيمة) */
export function auditRpcArgs(f: AuditFilters, limit: number) {
  return {
    p_from: f.from ? `${f.from} 00:00:00 ${AUDIT_TZ}` : null,
    p_to: f.to ? `${nextDay(f.to)} 00:00:00 ${AUDIT_TZ}` : null,
    p_actor: f.actor,
    p_center: f.center,
    p_entity_type: f.type,
    p_action: f.action,
    p_subject: f.subject,
    p_before_at: f.before?.at ?? null,
    p_before_id: f.before?.id ?? null,
    p_limit: limit,
  };
}

/** رابط بالمرشحات نفسها (بلا مؤشر إلا إن مُرِّر) */
export function auditQuery(f: AuditFilters, extra: Record<string, string> = {}): string {
  const q = new URLSearchParams();
  for (const k of ['from', 'to', 'actor', 'center', 'type', 'action', 'subject'] as const) {
    const v = f[k];
    if (v) q.set(k, v);
  }
  for (const [k, v] of Object.entries(extra)) q.set(k, v);
  const s = q.toString();
  return s ? `?${s}` : '';
}

/** الوقت بتوقيت الأكاديمية «2026/11/28 17:05» (لا ينقلب في سطر عربي) */
export function formatAt(at: string): string {
  const p = Object.fromEntries(
    new Intl.DateTimeFormat('en-GB', { timeZone: AUDIT_TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
      .formatToParts(new Date(at))
      .map((x) => [x.type, x.value]),
  );
  return `${p.year}/${p.month}/${p.day} ${p.hour}:${p.minute}`;
}

export interface AuditRow {
  id: number;
  at: string;
  actor_id: string | null;
  actor_name: string | null;
  actor_username: string | null;
  action: string;
  entity_type: string;
  entity_id: string | null;
  center_id: string | null;
  center_name: string | null;
  changed_fields: string[] | null;
  meta: Record<string, unknown>;
  old: Record<string, unknown> | null;
  new: Record<string, unknown> | null;
  redacted_at: string | null;
  entity_name: string | null;
}
