import Link from 'next/link';
import { Badge, Empty } from '@/components/ui';
import { field, FilterBar, ListHeader } from '@/components/ListKit';
import { DOC_AUDIENCE, DOC_CATEGORY } from '@/lib/labels';
import { requireSession } from '@/lib/server/session';
import { DocActions, UploadForm } from './DocumentForms';

interface Doc {
  id: string;
  category: string;
  ref_number: string;
  title: string;
  doc_date: string;
  summary: string | null;
  tags: string[];
  audience: string;
  center_id: string | null;
  status: string;
  file_name: string;
  file_size: number;
  file_mime: string;
  created_at: string;
}

const kb = (n: number) => (n >= 1_048_576 ? `${(n / 1_048_576).toFixed(1)} م.ب` : `${Math.max(1, Math.round(n / 1024))} ك.ب`);

function FileTile({ mime }: { mime: string }) {
  const [label, cls] = mime === 'application/pdf' ? ['PDF', 'bg-bad-bg text-bad-fg'] : mime.includes('word') ? ['DOC', 'bg-info-bg text-info-fg'] : mime.includes('sheet') || mime.includes('excel') ? ['XLS', 'bg-ok-bg text-ok-fg'] : ['IMG', 'bg-warn-bg text-warn-fg'];
  return <span className={`flex h-14 w-12 shrink-0 items-center justify-center rounded-xl text-xs font-extrabold ${cls}`}>{label}</span>;
}

const PAGE = 20;

/** عرض وثائق الأرشيف بحسب النوع: بحث وتصفية بالسنة والحالة، وبطاقات واضحة، ورفع وأرشفة للمخوَّلين.
 *  بصفحات من 20 (spec/43)، و`tab` يُبقي تبويب الصفحة الموحّدة في الروابط، و`embedded` بلا عنوان الصفحة. */
export async function DocumentsView({
  basePath,
  title,
  subtitle = '',
  categories,
  sp,
  tab,
  embedded = false,
}: {
  basePath: string;
  title: string;
  subtitle?: string;
  categories: { value: string; label: string }[];
  sp: { s?: string; y?: string; q?: string; t?: string; p?: string };
  tab?: string;
  embedded?: boolean;
}) {
  const { supabase } = await requireSession();
  const status = sp.s === 'archived' ? 'archived' : 'active';
  const cats = categories.map((c) => c.value);
  const catFilter = sp.t && cats.includes(sp.t) ? [sp.t] : cats;

  const pageNo = Math.max(1, Math.min(500, Number(sp.p) || 1));
  let query = supabase.from('archive_documents').select('*').in('category', catFilter).eq('status', status).order('doc_date', { ascending: false }).order('seq', { ascending: false });
  if (sp.y && /^\d{4}$/.test(sp.y)) query = query.eq('doc_year', Number(sp.y));
  const term = (sp.q ?? '').trim().replace(/[%,()]/g, ' ');
  if (term) query = query.or(`title.ilike.%${term}%,summary.ilike.%${term}%,ref_number.ilike.%${term}%`);
  const [{ data: docs, error }, { data: centers }, { data: canRaw }, { data: years }] = await Promise.all([
    query.range((pageNo - 1) * PAGE, pageNo * PAGE),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.rpc('can_manage_documents', { p_category: cats[0] }),
    supabase.rpc('archive_doc_years', { p_categories: cats }),
  ]);
  if (error) throw new Error(error.message);
  const canManage = canRaw === true;
  const hasNext = (docs ?? []).length > PAGE;
  const list = ((docs ?? []) as Doc[]).slice(0, PAGE);
  const centerName = new Map((centers ?? []).map((c) => [c.id as string, c.name as string]));
  const yearOptions = (years as number[] | null) ?? [];
  const href = (patch: Record<string, string>) => {
    const p = new URLSearchParams({ ...(tab ? { tab } : {}), ...(sp.s ? { s: sp.s } : {}), ...(sp.y ? { y: sp.y } : {}), ...(sp.q ? { q: sp.q } : {}), ...(sp.t ? { t: sp.t } : {}), ...patch });
    for (const [k, v] of [...p.entries()]) if (!v) p.delete(k);
    return `${basePath}${p.size ? `?${p}` : ''}`;
  };

  return (
    <>
      <div className="space-y-5">
        {embedded ? null : <ListHeader title={title} subtitle={subtitle} />}
        {canManage ? <UploadForm categories={categories} centers={centers ?? []} /> : null}

        <FilterBar action={basePath} clearHref={tab ? `${basePath}?tab=${tab}` : basePath}>
          {tab ? <input type="hidden" name="tab" value={tab} /> : null}
          <input name="q" defaultValue={sp.q ?? ''} placeholder="بحث بالعنوان أو الرقم" className={`${field} min-w-52`} />
          {categories.length > 1 ? (
            <select name="t" defaultValue={sp.t ?? ''} className={`${field} min-w-32`}>
              <option value="">كل الأنواع</option>
              {categories.map((c) => (
                <option key={c.value} value={c.value}>{c.label}</option>
              ))}
            </select>
          ) : null}
          <select name="y" defaultValue={sp.y ?? ''} className={`${field} min-w-28`}>
            <option value="">كل السنوات</option>
            {yearOptions.map((y) => (
              <option key={y} value={y}>{y}</option>
            ))}
          </select>
          <input type="hidden" name="s" value={status === 'archived' ? 'archived' : ''} />
        </FilterBar>

        <nav className="flex gap-1 rounded-2xl border border-line bg-white p-1.5 shadow-card" aria-label="حالة الوثائق">
          {(
            [
              ['', 'الوثائق الحالية', status === 'active'],
              ['archived', 'المؤرشفة', status === 'archived'],
            ] as const
          ).map(([s, label, on]) => (
            <Link key={label} href={href({ s })} aria-current={on ? 'page' : undefined} className={`rounded-xl px-4 py-2 text-sm font-bold ${on ? 'bg-gold-gradient text-navy-900 shadow' : 'text-navy hover:bg-navy-50'}`}>
              {label}
            </Link>
          ))}
        </nav>
      </div>

      {list.length ? (
        <div className="mt-5 grid gap-4 xl:grid-cols-2">
          {list.map((d) => (
            <article key={d.id} className="ui-card rounded-2xl border border-line bg-white p-5 shadow-card">
              <div className="flex items-start gap-4">
                <FileTile mime={d.file_mime} />
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <Badge tone="gray">{d.ref_number}</Badge>
                    <Badge tone={d.category === 'minutes' ? 'navy' : d.category === 'plan' ? 'green' : 'gold'}>{DOC_CATEGORY[d.category]}</Badge>
                    {d.status === 'archived' ? <Badge>مؤرشفة</Badge> : null}
                  </div>
                  <h2 className="mt-1.5 text-lg font-extrabold leading-snug text-primary-container">{d.title}</h2>
                  <p className="mt-0.5 text-xs text-ink-muted tabular-nums">
                    {new Date(`${d.doc_date}T00:00:00Z`).toLocaleDateString('ar-EG', { year: 'numeric', month: 'long', day: 'numeric', timeZone: 'UTC' })} · {kb(d.file_size)} · {d.file_name}
                  </p>
                </div>
              </div>
              {d.summary ? <p className="mt-3 text-sm leading-7 text-ink">{d.summary}</p> : null}
              <div className="mt-3 flex flex-wrap items-center gap-1.5 text-xs">
                <span className="rounded-full bg-navy-50 px-2.5 py-1 font-bold text-primary-container">{DOC_AUDIENCE[d.audience]}</span>
                <span className="rounded-full bg-navy-50 px-2.5 py-1 text-ink-muted">{d.center_id ? (centerName.get(d.center_id) ?? 'مركز') : 'كل الأكاديمية'}</span>
                {d.tags.map((t) => (
                  <span key={t} className="rounded-full bg-gold-50 px-2.5 py-1 text-gold-700">
                    #{t}
                  </span>
                ))}
              </div>
              <div className="mt-4 border-t border-line-soft pt-3">
                <DocActions id={d.id} status={d.status} mime={d.file_mime} canManage={canManage} />
              </div>
            </article>
          ))}
        </div>
      ) : null}
      {list.length && (pageNo > 1 || hasNext) ? (
        <div className="mt-4 flex items-center justify-center gap-3 text-sm">
          {pageNo > 1 ? <Link href={href({ p: pageNo > 2 ? String(pageNo - 1) : '' })} className="rounded-xl border border-line bg-white px-4 py-2 font-bold text-navy hover:bg-navy-50">السابق</Link> : null}
          <span className="text-ink-muted">صفحة {pageNo}</span>
          {hasNext ? <Link href={href({ p: String(pageNo + 1) })} className="rounded-xl border border-line bg-white px-4 py-2 font-bold text-navy hover:bg-navy-50">التالي</Link> : null}
        </div>
      ) : null}
      {list.length ? null : (
        <div className="mt-5">
          <Empty>{status === 'archived' ? 'لا وثائق مؤرشفة.' : 'لا وثائق بعد.'}</Empty>
        </div>
      )}
    </>
  );
}
