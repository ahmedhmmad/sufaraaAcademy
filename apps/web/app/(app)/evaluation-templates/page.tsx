import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { notFound } from 'next/navigation';
import { TemplateActions } from './TemplateActions';
import { TemplateForm, type TemplateDraft } from './TemplateForm';

interface TemplateRow {
  id: string;
  name: string;
  kind: string;
  version: number;
  active: boolean;
  criteria: { items: { key: string; label: string; weight: number; max: number }[]; penalties?: { mistake?: number; hesitation?: number }; pass_mark: number };
  grade_bands: { min: number; label: string }[];
}

export const KIND_AR: Record<string, string> = {
  juz_test: 'اختبار جزء',
  monthly: 'اختبار شهري',
  recital: 'تسميع',
  khatm: 'ختمة',
  course_final: 'نهائي دورة',
  course_test: 'اختبار دورة',
};

export default async function TemplatesPage({ searchParams }: { searchParams: Promise<{ from?: string }> }) {
  const { from } = await searchParams;
  const { supabase, me } = await requireSession();
  if (!can(me, 'evaluation_templates.manage') && !can(me, 'exams.create') && !me.memberships.length) notFound();

  const { data, error } = await supabase.from('evaluation_templates').select('*').order('name').order('version', { ascending: false });
  if (error) throw new Error(error.message);
  const rows = (data ?? []) as TemplateRow[];
  const manage = can(me, 'evaluation_templates.manage');

  const base = from && UUID_RE.test(from) ? rows.find((r) => r.id === from) : undefined;
  const initial: TemplateDraft | undefined = base
    ? { name: base.name, kind: base.kind, items: base.criteria.items, mistake: base.criteria.penalties?.mistake ?? 0, hesitation: base.criteria.penalties?.hesitation ?? 0, passMark: base.criteria.pass_mark, bands: base.grade_bands, lockName: true }
    : undefined;

  return (
    <>
      <PageHeader title="قوالب التقييم" subtitle="كل تعديل ينشئ إصداراً جديداً، والاختبارات الجارية تحتفظ بالإصدار الذي أُنشئت به" />
      <div className="space-y-5">
        {manage ? (
          <Card title={initial ? `إصدار جديد من «${initial.name}»` : 'قالب جديد'}>
            <TemplateForm key={from ?? 'new'} initial={initial} />
          </Card>
        ) : null}

        <Card title="القوالب">
          {rows.length ? (
            <ul className="divide-y divide-slate-100">
              {rows.map((t) => (
                <li key={t.id} className="space-y-2 py-3 text-sm">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="font-medium text-navy">
                      {t.name} <Badge tone="gray">{KIND_AR[t.kind] ?? t.kind}</Badge> <Badge tone="navy">الإصدار {t.version}</Badge>{' '}
                      {t.active ? <Badge tone="green">نشط</Badge> : <Badge tone="gray">معطَّل</Badge>}
                    </span>
                    {manage ? <TemplateActions id={t.id} active={t.active} /> : null}
                  </div>
                  <p className="text-slate-600">
                    {t.criteria.items.map((i) => `${i.label} (${i.weight} من ${i.max})`).join('، ')} · النجاح من {t.criteria.pass_mark}
                    {t.criteria.penalties ? ` · خصم الخطأ ${t.criteria.penalties.mistake ?? 0} والتنبيه ${t.criteria.penalties.hesitation ?? 0}` : ''}
                  </p>
                  <p className="text-xs text-slate-500">{[...t.grade_bands].sort((a, b) => b.min - a.min).map((b) => `${b.label} ≥ ${b.min}`).join(' · ')}</p>
                </li>
              ))}
            </ul>
          ) : (
            <Empty>لا قوالب بعد.</Empty>
          )}
        </Card>
      </div>
    </>
  );
}
