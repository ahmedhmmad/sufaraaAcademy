import { notFound } from 'next/navigation';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { DocumentsView } from '../Documents';
import { LettersBoard, type GroupOpt, type Letter, type SignerOption } from './Letters';

export default async function CircularsPage({ searchParams }: { searchParams: Promise<{ s?: string; y?: string; q?: string; t?: string; letter?: string }> }) {
  const { supabase, me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  const sp = await searchParams;
  // الكتب الرسمية (D124): الإنشاء والتوقيع والإصدار والإرسال، والواردة لمستلميها
  const { data: list } = await supabase.rpc('letters_list');
  const L = (list ?? { letters: [], can_write: false, is_manager: false, amir_centers: [] }) as { letters: Letter[]; can_write: boolean; is_manager: boolean; amir_centers: string[] };
  const [{ data: options }] = L.can_write ? [await supabase.rpc('letter_signer_options')] : [{ data: [] }];
  const [{ data: centers }, { data: groups }, { data: members }] = L.can_write
    ? await checkedAll([
        supabase.from('centers').select('id, name').eq('active', true).order('name'),
        supabase.from('center_groups').select('id, name').order('name'),
        supabase.from('center_group_members').select('center_id, group_id'),
      ])
    : [{ data: [] }, { data: [] }, { data: [] }];
  const groupOpts: GroupOpt[] = (groups ?? []).map((g) => ({ id: g.id as string, name: g.name as string, centers: (members ?? []).filter((m) => m.group_id === g.id).map((m) => m.center_id as string) }));
  return (
    <>
      {L.letters.length || L.can_write ? (
        <LettersBoard
          letters={L.letters}
          canWrite={L.can_write}
          isManager={L.is_manager}
          amirCenters={L.amir_centers ?? []}
          options={(options as SignerOption[] | null) ?? []}
          centers={(centers ?? []).map((c) => ({ id: c.id as string, name: c.name as string }))}
          groups={groupOpts}
          meId={me.profile.id}
          openId={sp.letter ?? null}
        />
      ) : null}
      <DocumentsView
        basePath="/correspondence/circulars"
        title="التعاميم والخطط"
        subtitle="التعاميم الصادرة عن الإدارة وخطط العمل، بالأرشفة نفسها: يرفعها المخوَّلون ويطّلع عليها الجمهور المحدَّد"
        categories={[
          { value: 'circular', label: 'تعميم' },
          { value: 'plan', label: 'خطة' },
        ]}
        sp={sp}
      />
    </>
  );
}
