// D197 (spec/84): «سجل التعديلات»: كل إضافة وتعديل وحذف على بيانات الموقع بقيمها قبل وبعد، والأحداث المسمّاة، والدخول والخروج.
// لمن يملك audit.read (تفرضه القاعدة في audit_log_page). السجل للإضافة فقط بسلسلة هاش؛ والقيم في جدول مرافق يُحجب عند حذف الحساب.
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Empty, Notice } from '@/components/ui';
import { DataTable, FilterBar, ListHeader, cell, field, primaryLink } from '@/components/ListKit';
import { ACTION_FILTERS, AUDIT_TABLES, actionLabel, actionTone, entityHref, fieldLabel, formatValue, tableLabel, valueLines } from '@/lib/audit-labels';
import { auditQuery, auditRpcArgs, formatAt, parseAuditFilters, type AuditRow } from '@/lib/audit-filters';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

const PAGE = 50;
const TONE = { green: 'green', gold: 'amber', red: 'red', info: 'info', gray: 'gray' } as const;

function Details({ r }: { r: AuditRow }) {
  if (r.old || r.new) {
    const lines = valueLines(r.action, r.old, r.new);
    if (!lines.length) return <span className="text-ink-muted">—</span>;
    const body = (
      <ul className="space-y-0.5">
        {lines.map((l, i) => (
          <li key={i} className="leading-6">
            <span className="font-bold text-gold-700">{l.field} : </span>
            {l.before !== undefined && l.after !== undefined ? (
              <>
                <span className="text-bad-fg line-through decoration-1">{l.before}</span>
                <span className="mx-1 text-ink-muted">←</span>
                <span className="font-bold text-navy">{l.after}</span>
              </>
            ) : (
              <span className={l.after !== undefined ? 'text-navy' : 'text-bad-fg'}>{l.after ?? l.before}</span>
            )}
          </li>
        ))}
      </ul>
    );
    return (
      <>
        {r.redacted_at ? <p className="mb-1 text-xs text-ink-muted">القيم محجوبة (حذف حساب أو طلب إخفاء)</p> : null}
        {lines.length > 4 ? (
          <details>
            <summary className="cursor-pointer text-sm font-bold text-navy">{lines.length} حقلاً</summary>
            <div className="mt-1">{body}</div>
          </details>
        ) : (
          body
        )}
      </>
    );
  }
  const meta = Object.entries(r.meta ?? {}).filter(([k]) => k !== 'table');
  const fields = r.changed_fields ?? [];
  if (!meta.length && !fields.length) return <span className="text-ink-muted">—</span>;
  return (
    <ul className="space-y-0.5">
      {fields.length ? (
        <li>
          <span className="font-bold text-gold-700">الحقول : </span>
          <span className="text-navy">{fields.map(fieldLabel).join('، ')}</span>
        </li>
      ) : null}
      {meta.slice(0, 6).map(([k, v]) => (
        <li key={k}>
          <span className="font-bold text-gold-700">{fieldLabel(k)} : </span>
          <span className="text-navy" dir="auto">{formatValue(v)}</span>
        </li>
      ))}
    </ul>
  );
}

export default async function AuditLogPage({ searchParams }: { searchParams: Promise<Record<string, string | undefined>> }) {
  const { supabase, me } = await requireSession();
  if (!can(me, 'audit.read')) notFound();
  const f = parseAuditFilters(await searchParams);
  const [{ data, error }, { data: actors }, { data: centers }] = await Promise.all([
    supabase.rpc('audit_log_page', auditRpcArgs(f, PAGE + 1)),
    supabase.rpc('audit_log_actors'),
    supabase.from('centers').select('id, name').order('name'),
  ]);
  if (error) throw new Error(error.message);
  const all = (data ?? []) as AuditRow[];
  const rows = all.slice(0, PAGE);
  const more = all.length > PAGE;
  const last = rows[rows.length - 1];
  const filtered = Object.values({ ...f, before: null }).some(Boolean);

  return (
    <div className="space-y-5">
      <ListHeader
        title="سجل التعديلات"
        subtitle="كل إضافة وتعديل وحذف على بيانات الموقع بمنفّذها ووقتها وقيمها قبل وبعد، والعمليات الحساسة، والدخول والخروج. السجل لا يُعدَّل ولا يُحذف."
        action={
          <a href={`/api/v1/audit-log/export${auditQuery(f)}`} className={primaryLink}>
            تصدير Excel
          </a>
        }
      />

      <FilterBar action="/audit-log" clearHref={filtered ? '/audit-log' : undefined}>
        <label className="flex flex-col gap-1 text-xs font-bold text-gold-700">
          من
          <input type="date" name="from" defaultValue={f.from ?? ''} className={field} />
        </label>
        <label className="flex flex-col gap-1 text-xs font-bold text-gold-700">
          إلى
          <input type="date" name="to" defaultValue={f.to ?? ''} className={field} />
        </label>
        <label className="flex flex-col gap-1 text-xs font-bold text-gold-700">
          نوع الحركة
          <select name="action" defaultValue={f.action ?? ''} className={field}>
            <option value="">الكل</option>
            {ACTION_FILTERS.map(([k, l]) => (
              <option key={k} value={k}>{l}</option>
            ))}
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs font-bold text-gold-700">
          البيانات
          <select name="type" defaultValue={f.type ?? ''} className={field}>
            <option value="">الكل</option>
            {Object.entries(AUDIT_TABLES)
              .sort((a, b) => a[1].localeCompare(b[1], 'ar'))
              .map(([k, l]) => (
                <option key={k} value={k}>{l}</option>
              ))}
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs font-bold text-gold-700">
          المنفّذ
          <select name="actor" defaultValue={f.actor ?? ''} className={field}>
            <option value="">الكل</option>
            {((actors ?? []) as { id: string; name: string }[]).map((a) => (
              <option key={a.id} value={a.id}>{a.name}</option>
            ))}
          </select>
        </label>
        <label className="flex flex-col gap-1 text-xs font-bold text-gold-700">
          المركز
          <select name="center" defaultValue={f.center ?? ''} className={field}>
            <option value="">الكل</option>
            {((centers ?? []) as { id: string; name: string }[]).map((c) => (
              <option key={c.id} value={c.id}>{c.name}</option>
            ))}
          </select>
        </label>
        {f.subject ? <input type="hidden" name="subject" value={f.subject} /> : null}
      </FilterBar>

      {f.subject ? (
        <Notice kind="info">
          تعرض حركات عنصر واحد وما يتعلق به (حضوره وأعماله وتسجيلاته). <Link href={`/audit-log${auditQuery({ ...f, subject: null })}`} className="font-bold underline">عرض الكل</Link>
        </Notice>
      ) : null}

      {rows.length === 0 ? (
        <Empty>لا حركات تطابق التصفية.</Empty>
      ) : (
        <DataTable head={['الوقت', 'المنفّذ', 'الحركة', 'البيانات', 'المركز', 'التفاصيل']} minWidth="64rem">
          {rows.map((r, i) => {
            const href = entityHref(r.entity_type, r.entity_id);
            const tone = actionTone(r.action);
            return (
              <tr key={r.id} className={i % 2 ? 'bg-navy-50/50' : ''}>
                <td className={`${cell} whitespace-nowrap tabular-nums text-ink-muted`} dir="ltr">{formatAt(r.at)}</td>
                <td className={cell}>
                  {r.actor_id ? (
                    <Link href={`/audit-log${auditQuery({ ...f, actor: r.actor_id, before: null })}`} className="font-bold text-navy hover:underline">
                      {r.actor_name ?? `#${r.actor_id.slice(0, 8)}`}
                    </Link>
                  ) : (
                    <span className="text-ink-muted">{r.entity_type === 'auth' ? 'زائر' : 'النظام'}</span>
                  )}
                </td>
                <td className={cell}>
                  <Badge tone={TONE[tone]}>{actionLabel(r.action)}</Badge>
                </td>
                <td className={cell}>
                  <div className="font-bold text-navy">{tableLabel(r.entity_type)}</div>
                  {r.entity_name || r.entity_id ? (
                    <div className="text-xs">
                      {href ? (
                        <Link href={href} className="text-gold-700 hover:underline">{r.entity_name ?? `#${r.entity_id!.slice(0, 8)}`}</Link>
                      ) : (
                        <span className="text-ink-muted">{r.entity_name ?? (r.old || r.new ? 'محذوف أو بلا صفحة' : '')}</span>
                      )}
                      {r.entity_id ? (
                        <Link href={`/audit-log${auditQuery({ ...f, subject: r.entity_id, before: null })}`} className="ms-2 text-ink-muted hover:text-navy" title="كل حركات هذا العنصر">
                          السجل
                        </Link>
                      ) : null}
                    </div>
                  ) : null}
                </td>
                <td className={`${cell} text-ink-muted`}>{r.center_name ?? '—'}</td>
                <td className={`${cell} max-w-md text-sm`}>
                  <Details r={r} />
                </td>
              </tr>
            );
          })}
        </DataTable>
      )}

      <nav aria-label="صفحات السجل" className="flex flex-wrap items-center justify-between gap-3">
        <p className="text-sm text-ink-muted">الأحدث أولاً، {PAGE} حركة في الصفحة.</p>
        <div className="flex gap-2">
          {f.before ? (
            <Link href={`/audit-log${auditQuery(f)}`} className="inline-flex h-10 items-center rounded-xl border border-line bg-white px-4 text-sm font-bold text-navy hover:border-gold">
              الأحدث
            </Link>
          ) : null}
          {more && last ? (
            <Link href={`/audit-log${auditQuery(f, { before: `${last.at}|${last.id}` })}`} className="inline-flex h-10 items-center rounded-xl border border-line bg-white px-4 text-sm font-bold text-navy hover:border-gold">
              الأقدم
            </Link>
          ) : null}
        </div>
      </nav>
    </div>
  );
}
