'use client';

// قسما التحفيظ والدورات بأسلوب قالب Figma (D60): نفس البيانات، والاختلاف في الشكل فقط.
import Link from 'next/link';
import { circleHref } from '@/lib/circle-href';
import { Icon } from '@/components/icons';
import { CollapsibleList } from '@/components/CollapsibleList';
import { Badge, Empty, Meter } from '@/components/ui';

export interface FigmaSectionProps {
  isHifz: boolean;
  /** لقب مشرف المركز من المسمّيات (D116) */
  supervisorTitle: string;
  stats: [string, number, keyof typeof Icon, string, 'navy' | 'gold' | 'green' | 'amber'][];
  centers: {
    id: string;
    name: string;
    supervisor: string | null;
    /** أمير المراكز (D120) بلقبه المشتق: «أمير مراكز» + اسم المجموعة */
    amir: { name: string; title: string } | null;
    enrolled: number;
    capacity: number;
    circles: { id: string; name: string; sub_code?: string | null; group_note?: string | null; teacher: string | null; enrolled: number; capacity: number | null; active: boolean; note?: string | null }[];
  }[];
  emptyText: string;
}

const TILE = {
  navy: 'bg-navy-50 text-primary-container',
  gold: 'bg-gold-100 text-gold-700',
  green: 'bg-ok-bg text-ok-fg',
  amber: 'bg-warn-bg text-warn-fg',
} as const;

function Person({ title, name }: { title: string; name: string | null }) {
  return (
    <div className="min-w-0">
      <span className="mb-1 block truncate text-[10px] text-gold-700">{title}</span>
      {name ? (
        <div className="flex items-center gap-1.5">
          <i className="flex h-[27px] w-[27px] shrink-0 items-center justify-center rounded-lg bg-gold-soft text-[10px] font-extrabold not-italic text-gold-700">{name.trim().charAt(0)}</i>
          <b className="truncate text-xs">{name}</b>
        </div>
      ) : (
        <span className="text-ink-muted">لم يُعيَّن</span>
      )}
    </div>
  );
}

export function FigmaSection({ isHifz, supervisorTitle, stats, centers, emptyText }: FigmaSectionProps) {
  const word = isHifz ? 'حلقات تحفيظ' : 'دورات';
  return (
    <>
      <div className="mb-5 grid grid-cols-2 gap-3.5 lg:grid-cols-4">
        {stats.map(([label, v, icon, note, tone]) => (
          <article key={label} className="flex items-center gap-3.5 rounded-2xl border border-[rgba(15,35,82,.07)] bg-white p-4 shadow-card">
            <span className={`flex h-[46px] w-[46px] shrink-0 items-center justify-center rounded-[13px] ${TILE[tone]}`}>{Icon[icon]('h-5 w-5')}</span>
            <span className="min-w-0">
              <span className="block text-[11px] text-ink-muted">{label}</span>
              <strong className="block text-[1.65rem] font-extrabold leading-tight tabular-nums">{v}</strong>
              <small className="block text-[10px] text-ok-fg">{note}</small>
            </span>
          </article>
        ))}
      </div>

      {centers.length ? (
        <div className="grid gap-4 xl:grid-cols-2">
          {centers.map((c) => {
            const occ = c.capacity ? Math.round((c.enrolled / c.capacity) * 100) : 0;
            return (
              <article key={c.id} className="overflow-hidden rounded-2xl border border-[rgba(15,35,82,.08)] bg-white shadow-card">
                <div className="flex items-center justify-between gap-3 border-b border-line px-4 py-4">
                  <div className="flex min-w-0 items-center gap-3">
                    <span className="flex h-[43px] w-[43px] shrink-0 items-center justify-center rounded-xl bg-navy-50 text-primary-container">{Icon.structure('h-5 w-5')}</span>
                    <div className="min-w-0">
                      <h2 className="truncate text-sm font-extrabold">{c.name}</h2>
                      <p className="text-[11px] text-ink-muted">
                        {c.circles.length} {word}
                      </p>
                    </div>
                  </div>
                  <Badge tone="green">نشط</Badge>
                </div>

                <div className="grid grid-cols-[.65fr_1.15fr_1.2fr] divide-x divide-x-reverse divide-line bg-[#fafbfc] px-4 py-3.5 text-xs">
                  <div className="pe-3">
                    <span className="mb-1 block text-[10px] text-ink-muted">عدد {isHifz ? 'الحلقات' : 'الدورات'}</span>
                    <strong className="text-base tabular-nums">{c.circles.length}</strong>
                  </div>
                  <div className="px-3">
                    <span className="mb-1 block text-[10px] text-ink-muted">المسجلون / السعة</span>
                    <strong className="text-base tabular-nums">
                      {c.enrolled}
                      {c.capacity ? ` / ${c.capacity}` : ''}
                    </strong>
                    {c.capacity ? (
                      <div className="mt-1.5">
                        <Meter value={occ} label="نسبة الإشغال" />
                      </div>
                    ) : null}
                  </div>
                  <div className="min-w-0 space-y-2.5 ps-3">
                    <Person title={supervisorTitle} name={c.supervisor} />
                    {c.amir ? <Person title={c.amir.title} name={c.amir.name} /> : null}
                  </div>
                </div>

                <div className="px-4 pb-1 pt-3.5">
                  <div className="mb-1 flex items-center justify-between">
                    <h3 className="text-xs font-bold">{isHifz ? 'حلقات المركز' : 'دورات المركز'}</h3>
                    <span className="grid h-[22px] min-w-6 place-items-center rounded-lg bg-navy-50 text-[10px] font-extrabold text-primary-container">{c.circles.length}</span>
                  </div>
                  <CollapsibleList
                    limit={5}
                    noun={isHifz ? 'حلقة' : 'دورة'}
                    listClass="divide-y divide-line"
                    items={c.circles.map((x) => ({
                      key: x.id,
                      text: `${x.name} ${x.sub_code ?? ''} ${x.group_note ?? ''} ${x.teacher ?? ''}`,
                      node: (
                        <li className="grid min-h-[3.5rem] grid-cols-[2.2rem_1fr_auto] items-center gap-2.5">
                          <span className="flex h-[34px] w-[34px] items-center justify-center rounded-[9px] bg-gold-100 text-gold-700">{Icon.book('h-4 w-4')}</span>
                          <div className="min-w-0">
                            <Link href={circleHref({ id: x.id, type: isHifz ? 'hifz' : 'course' })} className="block truncate text-xs font-bold hover:underline">
                              {x.name}
                              {x.sub_code ? <span className="ms-1.5 rounded bg-gold-soft px-1.5 text-[11px] font-bold text-gold-700">{x.sub_code}</span> : null}{x.group_note ? <span className="ms-1.5 text-[11px] font-normal text-ink-muted">- {x.group_note}</span> : null}
                            </Link>
                            <small className="text-[10px] text-ink-muted">
                              {isHifz ? 'المعلم' : 'المدرب'}: {x.teacher ?? 'لم يُعيَّن'}
                            </small>
                            {x.note ? <small className="block text-[10px] font-bold text-gold-700">{x.note}</small> : null}
                          </div>
                          <span className="flex items-center gap-2 text-[11px] text-ink-muted">
                            {x.active ? null : <Badge>موقوفة</Badge>}
                            <span className="inline-flex items-center gap-1 tabular-nums">
                              {Icon.students('h-3.5 w-3.5')}
                              {x.enrolled}
                              {x.capacity ? ` / ${x.capacity}` : ''}
                            </span>
                          </span>
                        </li>
                      ),
                    }))}
                  />
                </div>
                <div className="flex justify-end px-4 pb-4 pt-3">
                  <Link href={`/centers/${c.id}`} className="ui-btn-ghost inline-flex h-10 items-center gap-2 rounded-[11px] border border-[#cbd2e1] bg-white px-3.5 text-xs font-bold text-primary-container">
                    عرض المركز {Icon.arrow('h-4 w-4 rotate-180')}
                  </Link>
                </div>
              </article>
            );
          })}
        </div>
      ) : (
        <Empty>{emptyText}</Empty>
      )}
    </>
  );
}
