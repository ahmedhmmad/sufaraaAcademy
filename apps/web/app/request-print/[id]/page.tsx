import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { REQUEST_STATUS } from '@/lib/labels';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export const metadata: Metadata = { title: 'طلبية PDF' };

interface Item {
  id: string;
  name: string;
  quantity: number;
  unit: string | null;
  unit_price: number | null;
  note: string | null;
  approved_quantity: number | null;
  approved_unit_price: number | null;
  approved_note: string | null;
}
interface WfStep { step_no: number; name: string }
interface WfAction { step_no: number; cycle: number; action: string; escalated: boolean; comment: string | null; at: string; actor_name: string | null }
interface Workflow { status: string; current_step: number; cycle: number; steps: WfStep[]; actions: WfAction[] }

const th = 'border border-navy bg-gold text-navy px-1.5 py-1 text-center text-[10px] font-extrabold';
const tdc = 'border border-navy px-1.5 py-1 text-center text-[10px]';
const ROWS_FIRST = 12;
const ROWS_REST = 22;
const fmt = (n: number | null) => (n === null ? '—' : n.toLocaleString('ar-EG', { maximumFractionDigits: 2 }));
const date = (s: string) => new Date(s).toLocaleDateString('ar-EG', { year: 'numeric', month: '2-digit', day: '2-digit' });
const ACTION: Record<string, string> = { approve: 'اعتُمدت', reject: 'رُفضت', return: 'أُعيدت للتعديل' };

// نسخة PDF للطلبية (D86) على ورق الأكاديمية الرسمي: البيانات والبنود (المطلوب والمعتمد) وحالة الاعتماد بخطواتها.
// القراءة مقيَّدة بصلاحية رؤية الطلبية (RLS)؛ والحفظ PDF من نافذة الطباعة كتقارير D80.
export default async function RequestPrint({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ auto?: string }> }) {
  const { id } = await params;
  const sp = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data: r } = await supabase.from('requests').select('*').eq('id', id).maybeSingle();
  if (!r) notFound();
  const [{ data: items }, { data: center }, { data: person }, { data: wfData }, { data: type }] = await Promise.all([
    supabase.from('request_items').select('*').eq('request_id', id).order('position'),
    supabase.from('centers').select('name').eq('id', r.center_id).maybeSingle(),
    supabase.from('profiles').select('full_name').eq('id', r.requester_id).maybeSingle(),
    supabase.rpc('get_workflow', { p_entity_type: 'request', p_entity_id: id }),
    r.type_id ? supabase.from('request_types').select('name').eq('id', r.type_id).maybeSingle() : Promise.resolve({ data: null }),
  ]);
  const list = (items ?? []) as Item[];
  const wf = (wfData ?? null) as Workflow | null;
  const decided = ['approved', 'in_execution', 'done', 'closed'].includes(r.status);
  const status = REQUEST_STATUS[r.status]?.label ?? r.status;
  const pages: Item[][] = [list.slice(0, ROWS_FIRST)];
  for (let i = ROWS_FIRST; i < list.length; i += ROWS_REST) pages.push(list.slice(i, i + ROWS_REST));

  const fields: [string, string][] = [
    ['رقم الطلبية', r.number],
    ['المركز', center?.name ?? '—'],
    ['مقدِّم الطلب', person?.full_name ?? '—'],
    ['تاريخ التقديم', date(r.created_at)],
    ['النوع', (type as { name?: string } | null)?.name ?? '—'],
    ['الأولوية', r.priority === 'urgent' ? 'عاجلة' : 'عادية'],
    ['مطلوبة قبل', r.needed_by ? date(`${r.needed_by}T00:00:00Z`) : '—'],
    ['الحالة', status],
  ];

  return (
    <div className="report-print bg-slate-200 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { background: #fff !important; margin: 0; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; break-after: page; page-break-after: always; }
        .page:last-child { break-after: auto; page-break-after: auto; }
        @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
        .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 15mm; left: 15mm; }
      `}</style>
      <PrintToolbar auto={sp.auto === '1'} fileName={`طلبية ${r.number}`} />
      {pages.map((rows, p) => {
        const offset = p === 0 ? 0 : ROWS_FIRST + (p - 1) * ROWS_REST;
        const last = p === pages.length - 1;
        return (
          <section key={p} className="page">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src="/letterhead-a4.webp" alt="" className="lh lh-bg" />
            <div className="safe flex flex-col text-[11px] text-ink">
              {p === 0 ? (
                <>
                  <h1 className="mb-2 text-center text-[16px] font-extrabold text-navy">طلبية: {r.title}</h1>
                  <div className="mb-2 grid grid-cols-2 gap-x-6 font-bold leading-6">
                    {fields.map(([k, v]) => (
                      <p key={k}>
                        <span className="text-gold-700">{k} : </span>
                        <span className="text-navy">{v}</span>
                      </p>
                    ))}
                  </div>
                  {r.justification ? (
                    <p className="mb-2 leading-5">
                      <span className="font-bold text-gold-700">المبرر : </span>
                      {r.justification}
                    </p>
                  ) : null}
                </>
              ) : (
                <p className="mb-2 text-center text-[12px] font-bold text-navy">تابع الطلبية {r.number}</p>
              )}
              <table className="w-full border-collapse">
                <thead>
                  <tr>
                    <th className={th}>م</th>
                    <th className={th}>البند</th>
                    <th className={th}>الكمية المطلوبة</th>
                    <th className={th}>السعر التقديري</th>
                    <th className={th}>الكمية المعتمدة</th>
                    <th className={th}>السعر المعتمد</th>
                    <th className={th}>ملاحظات</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((it, i) => (
                    <tr key={it.id} className={(offset + i) % 2 ? 'bg-navy-50/90' : 'bg-white/75'}>
                      <td className={tdc}>{offset + i + 1}</td>
                      <td className={`${tdc} text-right font-bold`}>{it.name}</td>
                      <td className={`${tdc} tabular-nums`}>{fmt(it.quantity)} {it.unit ?? ''}</td>
                      <td className={`${tdc} tabular-nums`}>{fmt(it.unit_price)}</td>
                      <td className={`${tdc} tabular-nums`}>{decided ? fmt(it.approved_quantity ?? it.quantity) : '—'}</td>
                      <td className={`${tdc} tabular-nums`}>{decided ? fmt(it.approved_unit_price ?? it.unit_price) : '—'}</td>
                      <td className={`${tdc} text-right`}>{[it.note, it.approved_note && `الإدارة: ${it.approved_note}`].filter(Boolean).join(' · ')}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {last ? (
                <div className="mt-2 space-y-2">
                  <p className="font-bold">
                    <span className="text-gold-700">الإجمالي التقديري : </span>
                    <span className="text-navy">{fmt(r.estimated_total)}</span>
                    {decided ? (
                      <>
                        <span className="ms-6 text-gold-700">الإجمالي المعتمد : </span>
                        <span className="text-navy">{fmt(r.approved_total)}</span>
                      </>
                    ) : null}
                  </p>
                  {wf ? (
                    <div>
                      <p className="mb-1 font-bold text-navy">مسار الاعتماد{wf.cycle > 1 ? ` (الدورة ${wf.cycle})` : ''}</p>
                      <table className="w-full border-collapse">
                        <thead>
                          <tr>
                            <th className={th}>الخطوة</th>
                            <th className={th}>الحالة</th>
                            <th className={th}>بواسطة</th>
                            <th className={th}>التاريخ</th>
                            <th className={th}>الملاحظة</th>
                          </tr>
                        </thead>
                        <tbody>
                          {wf.steps.map((s, i) => {
                            const a = wf.actions.filter((x) => x.step_no === s.step_no && x.cycle === wf.cycle).at(-1);
                            const current = wf.status === 'in_progress' && s.step_no === wf.current_step;
                            return (
                              <tr key={s.step_no} className={i % 2 ? 'bg-navy-50/90' : 'bg-white/75'}>
                                <td className={`${tdc} font-bold`}>{s.step_no}. {s.name}</td>
                                <td className={tdc}>{a ? `${ACTION[a.action] ?? a.action}${a.escalated ? ' (بالتصعيد)' : ''}` : current ? 'بانتظار الاعتماد' : 'لم تبدأ'}</td>
                                <td className={tdc}>{a?.actor_name ?? '—'}</td>
                                <td className={`${tdc} tabular-nums`}>{a ? date(a.at) : '—'}</td>
                                <td className={`${tdc} text-right`}>{a?.comment ?? ''}</td>
                              </tr>
                            );
                          })}
                        </tbody>
                      </table>
                    </div>
                  ) : null}
                  {r.decision_note ? (
                    <p>
                      <span className="font-bold text-gold-700">ملاحظة القرار : </span>
                      {r.decision_note}
                    </p>
                  ) : null}
                </div>
              ) : null}
              <p className="mt-auto pt-1 text-center text-[9px] text-ink-muted">
                صفحة {p + 1} من {pages.length} · طُبعت في {date(new Date().toISOString())}
              </p>
            </div>
          </section>
        );
      })}
    </div>
  );
}
