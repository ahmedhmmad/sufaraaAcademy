// صفحتا «التعاميم والكتب» و«محاضر الاجتماعات» بتبويبات (spec/43): لا يُحمَّل إلا التبويب المفتوح (20 عنصراً)،
// وأعداد التبويبات من استعلام واحد خفيف (letters_counts)، والتبويب في العنوان (?tab=) ليفتحه «رجوع» والإشعارات.
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ListHeader, primaryLink } from '@/components/ListKit';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { DocumentsView } from './Documents';
import { LettersList, type GroupOpt, type LetterGroup, type LetterTab, type PageData, type SignerOption } from './Letters';
import { sendWhatsConfig } from '@/lib/server/sendwhats';
import type { TargetOption } from './WarningTarget';

type Tab = LetterTab | 'archive';
interface Counts { inbox_unread: number; to_sign: number; can_write: boolean; is_manager: boolean; amir_centers: string[] | null; hierarchy_only?: boolean; can_circular?: boolean; can_warn?: boolean }
export interface CorrSp { tab?: string; q?: string; new?: string; s?: string; y?: string; t?: string; p?: string }

export async function CorrespondenceTabs({ group, basePath, title, subtitle, archive, sp }: {
  group: LetterGroup; basePath: string; title: string; subtitle: string;
  archive: { title: string; categories: { value: string; label: string }[] }; sp: CorrSp;
}) {
  const { supabase, me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  const { data: cRaw } = await supabase.rpc('letters_counts', { p_group: group });
  const c = (cRaw ?? { inbox_unread: 0, to_sign: 0, can_write: false, is_manager: false, amir_centers: [] }) as Counts;
  const minutes = group === 'minutes';

  const tabs: { key: Tab; label: string; badge?: number }[] = minutes
    ? [
        { key: 'issued', label: 'المحاضر', badge: c.inbox_unread },
        ...(c.can_write || c.to_sign ? [{ key: 'drafts' as Tab, label: 'المسودات والتوقيع', badge: c.to_sign }] : []),
        { key: 'cancelled', label: 'الملغاة' },
        { key: 'archive', label: 'الأرشيف' },
      ]
    : [
        { key: 'inbox', label: 'الواردة', badge: c.inbox_unread },
        ...(c.can_write ? [{ key: 'outbox' as Tab, label: 'الصادرة' }] : []),
        ...(c.can_write || c.to_sign ? [{ key: 'drafts' as Tab, label: 'المسودات والتوقيع', badge: c.to_sign }] : []),
        { key: 'cancelled', label: 'الملغاة' },
        { key: 'archive', label: 'الأرشيف' },
      ];
  const fallback: Tab = c.to_sign ? 'drafts' : minutes ? 'issued' : c.inbox_unread || !c.can_write ? 'inbox' : 'outbox';
  const tab: Tab = tabs.some((t) => t.key === sp.tab) ? (sp.tab as Tab) : fallback;
  const q = (sp.q ?? '').trim().slice(0, 100);
  const tabHref = (t: Tab) => `${basePath}?tab=${t}`;
  const newHref = `${basePath}?tab=drafts&new=1`;

  let body: React.ReactNode;
  if (tab === 'archive') {
    body = <DocumentsView basePath={basePath} tab="archive" title={archive.title} categories={archive.categories} sp={sp} embedded />;
  } else {
    // الطلبات الإضافية حسب التبويب فقط: الموقّعون للمحرّر (المسودات)، والمراكز والمجموعات للإرسال (الصادرة)
    const needEditor = tab === 'drafts' && c.can_write;
    const needSend = (tab === 'outbox' || tab === 'issued') && c.can_write;
    const needTargets = needEditor && !minutes && !!c.can_warn;
    const [{ data: page, error: pageErr }, { data: options }, { data: targets }, [{ data: centers }, { data: groups }, { data: members }]] = await Promise.all([
      supabase.rpc('letters_page', { p_group: group, p_tab: tab, p_q: q || null, p_limit: 20, p_offset: 0 }),
      needEditor ? supabase.rpc('letter_signer_options') : Promise.resolve({ data: [] }),
      needTargets ? supabase.rpc('letter_warning_targets') : Promise.resolve({ data: [] }),
      needSend
        ? checkedAll([
            supabase.from('centers').select('id, name').eq('active', true).order('name'),
            supabase.from('center_groups').select('id, name').order('name'),
            supabase.from('center_group_members').select('center_id, group_id'),
          ])
        : Promise.resolve([{ data: [] }, { data: [] }, { data: [] }] as const),
    ]);
    if (pageErr) throw new Error(pageErr.message);
    const groupOpts: GroupOpt[] = (groups ?? []).map((g) => ({ id: g.id as string, name: g.name as string, centers: (members ?? []).filter((m) => m.group_id === g.id).map((m) => m.center_id as string) }));
    body = (
      <div className="space-y-3">
        <form method="get" action={basePath} className="flex flex-wrap gap-2">
          <input type="hidden" name="tab" value={tab} />
          <input name="q" defaultValue={q} placeholder="بحث بالعنوان أو الموضوع أو الرقم" className="h-10 min-w-64 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          <button type="submit" className="h-10 rounded-xl bg-navy px-4 text-sm font-bold text-white hover:bg-navy-900">بحث</button>
          {q ? <Link href={tabHref(tab)} className="inline-flex h-10 items-center px-2 text-sm font-bold text-ink-muted hover:text-navy">مسح</Link> : null}
        </form>
        <LettersList
          // التنقل داخل الصفحة نفسها (تبويب آخر أو «كتاب جديد») يعيد تهيئة القائمة، فيفتح المحرّر دون تحديث الصفحة
          key={`${tab}|${sp.new === '1' ? 'new' : ''}|${q}`}
          group={group}
          tab={tab}
          q={q}
          initial={(page as PageData | null) ?? { items: [], has_more: false }}
          openNew={tab === 'drafts' && sp.new === '1'}
          canWrite={c.can_write}
          isManager={c.is_manager}
          amirCenters={c.amir_centers ?? []}
          hierarchyOnly={!!c.hierarchy_only}
          canCircular={c.can_circular !== false}
          canWarn={!!c.can_warn}
          targets={(targets as TargetOption[] | null) ?? []}
          options={(options as SignerOption[] | null) ?? []}
          centers={(centers ?? []).map((x) => ({ id: x.id as string, name: x.name as string }))}
          groups={groupOpts}
          newHref={newHref}
          waAuto={!!sendWhatsConfig()}
        />
      </div>
    );
  }

  return (
    <div className="space-y-4">
      <ListHeader
        title={title}
        subtitle={subtitle}
        action={c.can_write ? <Link href={newHref} className={primaryLink}>{minutes ? 'محضر جديد' : 'كتاب جديد'}</Link> : undefined}
      />
      <nav className="flex flex-wrap gap-1 rounded-2xl border border-line bg-white p-1.5 shadow-card" aria-label="التبويبات">
        {tabs.map((t) => {
          const on = t.key === tab;
          return (
            <Link key={t.key} href={tabHref(t.key)} aria-current={on ? 'page' : undefined}
              className={`inline-flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-bold ${on ? 'bg-gold-gradient text-navy-900 shadow' : 'text-navy hover:bg-navy-50'}`}>
              {t.label}
              {t.badge ? <span className={`min-w-6 rounded-full px-1.5 text-center text-xs ${on ? 'bg-navy text-white' : 'bg-gold text-navy-900'}`}>{t.badge}</span> : null}
            </Link>
          );
        })}
      </nav>
      {body}
    </div>
  );
}
