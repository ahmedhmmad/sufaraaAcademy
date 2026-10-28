import Link from 'next/link';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader } from '@/components/ui';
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

/** عرض وثائق الأرشيف بحسب النوع: بحث وتصفية بالسنة والحالة، وبطاقات واضحة، ورفع وأرشفة للمخوَّلين. */
export async function DocumentsView({
  basePath,
  title,
  subtitle,
  categories,
  sp,
}: {
  basePath: string;
  title: string;
  subtitle: string;
  categories: { value: string; label: string }[];
  sp: { s?: string; y?: string; q?: string; t?: string };
}) {
  const { supabase } = await requireSession();
  const status = sp.s === 'archived' ? 'archived' : 'active';
  const cats = categories.map((c) => c.value);
  const catFilter = sp.t && cats.includes(sp.t) ? [sp.t] : cats;

  let query = supabase.from('archive_documents').select('*').in('category', catFilter).eq('status', status).order('doc_date', { ascending: false }).order('seq', { ascending: false });
  if (sp.y && /^\d{4}$/.test(sp.y)) query = query.eq('doc_year', Number(sp.y));
  const term = (sp.q ?? '').trim().replace(/[%,()]/g, ' ');
  if (term) query = query.or(`title.ilike.%${term}%,summary.ilike.%${term}%,ref_number.ilike.%${term}%`);
  const [{ data: docs, error }, { data: centers }, { data: canRaw }, { data: years }] = await Promise.all([
    query,
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.rpc('can_manage_documents', { p_category: cats[0] }),
    supabase.from('archive_documents').select('doc_year').in('category', cats),
  ]);
  if (error) throw new Error(error.message);
  const canManage = canRaw === true;
  const list = (docs ?? []) as Doc[];
  const centerName = new Map((centers ?? []).map((c) => [c.id as string, c.name as string]));
  const yearOptions = [...new Set((years ?? []).map((y) => y.doc_year as number))].sort((a, b) => b - a);
  const href = (patch: Record<string, string>) => {
    const p = new URLSearchParams({ ...(sp.s ? { s: sp.s } : {}), ...(sp.y ? { y: sp.y } : {}), ...(sp.q ? { q: sp.q } : {}), ...(sp.t ? { t: sp.t } : {}), ...patch });
    for (const [k, v] of [...p.entries()]) if (!v) p.delete(k);
    return `${basePath}${p.size ? `?${p}` : ''}`;
  };

  return (
    <>
      <PageHeader title={title} subtitle={subtitle} />
      {canManage ? (
        <div className="mb-5">
          <UploadForm categories={categories} centers={centers ?? []} />
        </div>
      ) : null}

      <Card>
        <form method="get" className="flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">بحث</span>
            <input name="q" defaultValue={sp.q ?? ''} placeholder="العنوان أو الرقم…" className={`${inputCls} min-w-52`} />
          </label>
          {categories.length > 1 ? (
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">النوع</span>
              <select name="t" defaultValue={sp.t ?? ''} className={`${inputCls} min-w-32`}>
                <option value="">الكل</option>
                {categories.map((c) => (
                  <option key={c.value} value={c.value}>
                    {c.label}
                  </option>
                ))}
              </select>
            </label>
          ) : null}
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">السنة</span>
            <select name="y" defaultValue={sp.y ?? ''} className={`${inputCls} min-w-28`}>
              <option value="">كل السنوات</option>
              {yearOptions.map((y) => (
                <option key={y} value={y}>
                  {y}
                </option>
              ))}
            </select>
          </label>
          <input type="hidden" name="s" value={status === 'archived' ? 'archived' : ''} />
          <button type="submit" className={btnGhost}>
            تصفية
          </button>
        </form>
      </Card>

      <nav className="mt-5 flex gap-1 rounded-xl bg-navy-50 p-1 text-sm font-bold" aria-label="حالة الوثائق">
        <Link href={href({ s: '' })} className={`rounded-lg px-4 py-1.5 ${status === 'active' ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
          الوثائق الحالية
        </Link>
        <Link href={href({ s: 'archived' })} className={`rounded-lg px-4 py-1.5 ${status === 'archived' ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
          الأرشيف
        </Link>
      </nav>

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
      ) : (
        <div className="mt-5">
          <Empty>{status === 'archived' ? 'لا وثائق مؤرشفة.' : 'لا وثائق بعد.'}</Empty>
        </div>
      )}
    </>
  );
}
