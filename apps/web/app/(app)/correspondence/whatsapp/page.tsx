// رسائل الواتساب (spec/131): رسالة جديدة، والأرشيف، والقوالب. الصلاحية whatsapp.send تفرضها القاعدة في كل دالة.
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ListHeader } from '@/components/ListKit';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { SOURCE_LABEL, STATUS_FILTER, type ArchivePage, type Source, type StatusFilter, type Unrecorded, type WaTemplate } from '@/lib/wa-messages';
import { Archive } from './Archive';
import { NewMessage } from './NewMessage';
import { Templates } from './Templates';

const TABS = [{ key: 'new', label: 'رسالة جديدة' }, { key: 'archive', label: 'الأرشيف' }, { key: 'templates', label: 'القوالب' }] as const;
const PAGE = 50;

export default async function WhatsappPage({ searchParams }: { searchParams: Promise<{ tab?: string; days?: string; status?: string; source?: string; q?: string; p?: string }> }) {
  const sp = await searchParams;
  const { supabase, me, viewAs } = await requireSession();
  if (!can(me, 'whatsapp.send')) notFound();
  const tab = TABS.find((t) => t.key === sp.tab)?.key ?? 'new';
  const canEdit = me.effective_permissions.some((p) => p.permission === 'whatsapp.send' && p.center_id === null);

  let body: React.ReactNode;
  if (tab === 'archive') {
    const days = ['7', '30', '366'].includes(sp.days ?? '') ? Number(sp.days) : 30;
    const status = sp.status && sp.status in STATUS_FILTER ? (sp.status as StatusFilter) : null;
    const source = sp.source && sp.source in SOURCE_LABEL ? (sp.source as Source) : null;
    const q = (sp.q ?? '').trim().slice(0, 100);
    const page = Math.max(1, Math.min(10_000, Number.parseInt(sp.p ?? '1', 10) || 1));
    const { data, error } = await supabase.rpc('wa_archive', { p_days: days, p_status: status, p_source: source, p_q: q || null, p_limit: PAGE, p_offset: (page - 1) * PAGE });
    if (error) throw new Error(error.message);
    body = <Archive data={data as ArchivePage} days={days} status={status} source={source} q={q} page={page} pageSize={PAGE} />;
  } else {
    const [{ data: templates, error }, { data: missed, error: missedErr }] = await Promise.all([
      supabase.rpc('wa_templates_list'),
      tab === 'new' ? supabase.rpc('wa_unrecorded', { p_days: 7 }) : Promise.resolve({ data: null, error: null }),
    ]);
    if (error ?? missedErr) throw new Error((error ?? missedErr)!.message);
    body = tab === 'new'
      ? <NewMessage templates={templates as WaTemplate[]} initial={missed as Unrecorded} />
      : <Templates list={templates as WaTemplate[]} canEdit={canEdit && !viewAs} />;
  }

  return (
    <div className="space-y-4">
      <ListHeader title="رسائل الواتساب" subtitle="أرسل للمعلمين والعاملين وأولياء الأمور من رقم الأكاديمية، وتابع ما وصل" />
      <nav className="flex flex-wrap gap-1 rounded-2xl border border-line bg-white p-1.5 shadow-card" aria-label="التبويبات">
        {TABS.map((t) => (
          <Link key={t.key} href={`/correspondence/whatsapp?tab=${t.key}`} aria-current={t.key === tab ? 'page' : undefined}
            className={`inline-flex items-center rounded-xl px-4 py-2 text-sm font-bold ${t.key === tab ? 'bg-gold-gradient text-navy-900 shadow' : 'text-navy hover:bg-navy-50'}`}>
            {t.label}
          </Link>
        ))}
      </nav>
      {body}
    </div>
  );
}
