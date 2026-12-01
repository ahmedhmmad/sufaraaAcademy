'use client';

// قرارات الربط مع الركيزة (D231، spec/93 §2): الشعب ← دورات المركز، والمحفّظون ← الموظفين، والطلاب الذين ينتظرون المراجعة.
// القرار يُطبَّق في المزامنة التالية (ويعيد سحب الطلاب والحضور كاملين).
// ولكل شعبة نوع يختاره المدير: حلقة تحفيظ أو دورة، أو للبرنامج كله (spec/97).
import { useState } from 'react';
import { KindTag } from '@/components/CircleKind';
import { Badge, btnGhost, btnPrimary, Empty, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

type Status = 'linked' | 'review' | 'skipped' | 'create';
type SectionType = 'hifz' | 'course';
interface Candidate {
  student_id?: string;
  id?: string;
  full_name?: string;
  name?: string;
  birth_date?: string | null;
  center_name?: string;
  circle?: string | null;
  match?: string;
}
export interface LinkItem {
  rakeeza_id: string;
  status: Status;
  sufraa_id: string | null;
  sufraa_name: string | null;
  target_type?: SectionType | null;
  data: Record<string, unknown> & {
    name?: string;
    full_name?: string;
    program_kind?: string;
    program_id?: string;
    program_name?: string;
    candidates?: Candidate[];
    reason?: string;
    sections?: string[];
  };
}
export interface LinkList {
  items: LinkItem[];
  options: { id: string; name: string; type?: SectionType }[];
}

const TYPE_LABEL: Record<SectionType, string> = { hifz: 'حلقة تحفيظ', course: 'دورة' };

const STATUS: Record<Status, { label: string; tone: 'green' | 'gold' | 'gray' | 'info' }> = {
  linked: { label: 'مربوط', tone: 'green' },
  review: { label: 'ينتظر قرارك', tone: 'gold' },
  skipped: { label: 'متخطّى', tone: 'gray' },
  create: { label: 'يُنشأ في المزامنة التالية', tone: 'info' },
};
const MATCH: Record<string, string> = { id: 'الهوية', exact: 'الاسم', spacing: 'الاسم (المسافات)', first_last: 'الاسم الأول والأخير', phone: 'الجوال' };

function Row({ kind, item, options }: { kind: 'section' | 'teacher' | 'student'; item: LinkItem; options: LinkList['options'] }) {
  const act = useAction();
  const [target, setTarget] = useState(item.sufraa_id ?? '');
  const set = (action: 'link' | 'create' | 'skip' | 'review', t?: string) =>
    void act.run(() => rpc('rakeeza_link_set', { p_kind: kind, p_rakeeza_id: item.rakeeza_id, p_action: action, p_target: t ?? null }), { success: 'حُفظ القرار' });
  const type: SectionType = item.target_type === 'hifz' ? 'hifz' : 'course';
  const title = String(item.data.name ?? item.data.full_name ?? '—');
  const st = STATUS[item.status];
  const setType = (t: SectionType) => {
    if (t === type) return;
    if (
      item.status === 'linked' &&
      !window.confirm(
        `تجعل الشعبة «${title}» ${TYPE_LABEL[t]}؟ يُفكّ ربطها بـ«${item.sufraa_name ?? ''}» وتبقى تلك كما هي بسجلاتها (تحذفها أنت إن شئت)، وتُنشئ المزامنة التالية ${TYPE_LABEL[t]} جديدة وتنقل إليها تسجيلات الطلاب وحضورهم من الركيزة. ما رصده المعلمون يدوياً لا يُنقل.`,
      )
    )
      return;
    void act.run(() => rpc('rakeeza_section_type', { p_rakeeza_id: item.rakeeza_id, p_type: t }), { success: 'حُفظ النوع: يُطبَّق في المزامنة التالية' });
  };
  const sectionOptions = options.filter((o) => (o.type ?? 'course') === type);

  return (
    <li className="space-y-2 rounded-xl border border-line bg-white p-4">
      <div className="flex flex-wrap items-center gap-2">
        <span className="font-bold text-navy">{title}</span>
        {kind === 'section' ? <KindTag type={type} short /> : null}
        <Badge tone={st.tone}>{st.label}</Badge>
        {item.sufraa_name ? (
          <span className="text-sm">
            <span className="text-gold-700">في سفراء : </span>
            <span className="font-bold text-navy">{item.sufraa_name}</span>
          </span>
        ) : null}
      </div>

      {kind === 'teacher' && item.data.phone ? (
        <p className="text-xs text-ink-muted">
          الجوال : <span dir="ltr">{String(item.data.phone)}</span>
        </p>
      ) : null}
      {kind === 'student' ? (
        <div className="space-y-1 text-xs text-ink-muted">
          <p>
            {item.data.birth_date ? `الميلاد ${String(item.data.birth_date)} · ` : ''}
            {item.data.id_last4 ? `الهوية …${String(item.data.id_last4)} · ` : 'بلا هوية · '}
            {item.data.guardian_name ? `ولي الأمر ${String(item.data.guardian_name)} · ` : ''}
            {item.data.sections?.length ? `الشعبة ${item.data.sections.join('، ')}` : ''}
          </p>
          {item.data.reason ? <p className="font-bold text-warn-fg">{item.data.reason}</p> : null}
        </div>
      ) : null}

      {kind === 'section' ? (
        <div className="flex flex-wrap items-center gap-2 text-sm">
          <span className="text-gold-700">تُستورد : </span>
          {(['hifz', 'course'] as const).map((t) => (
            <button
              key={t}
              type="button"
              aria-pressed={t === type}
              className={t === type ? btnPrimary : btnGhost}
              disabled={act.busy || !act.ready}
              onClick={() => setType(t)}
            >
              {TYPE_LABEL[t]}
            </button>
          ))}
          {type === 'hifz' && item.status !== 'linked' && item.status !== 'skipped' ? (
            <span className="text-xs text-ink-muted">تُنشأ حلقة التحفيظ تلقائياً في المزامنة التالية، أو اربطها بحلقة قائمة.</span>
          ) : null}
          {item.data.reason && item.status !== 'linked' ? <span className="text-xs font-bold text-warn-fg">{item.data.reason}</span> : null}
        </div>
      ) : null}

      {kind === 'student' ? (
        <div className="space-y-2">
          {(item.data.candidates ?? []).map((c) => (
            <div key={c.student_id} className="flex flex-wrap items-center gap-2 rounded-lg bg-navy-50 px-3 py-2 text-sm">
              <span className="font-bold text-navy">{c.full_name}</span>
              <span className="text-xs text-ink-muted">
                {c.center_name}
                {c.circle ? ` · ${c.circle}` : ''}
                {c.birth_date ? ` · ${c.birth_date}` : ''} · يطابق {MATCH[c.match ?? ''] ?? c.match}
              </span>
              <button type="button" className={btnGhost} disabled={act.busy || !act.ready} onClick={() => set('link', c.student_id)}>
                اربطه به
              </button>
            </div>
          ))}
          <div className="flex flex-wrap gap-2">
            <button type="button" className={btnPrimary} disabled={act.busy || !act.ready || item.status === 'create'} onClick={() => set('create')}>
              أنشئه طالباً جديداً
            </button>
            <button type="button" className={btnGhost} disabled={act.busy || !act.ready || item.status === 'skipped'} onClick={() => set('skip')}>
              تخطَّه
            </button>
            {item.status !== 'review' ? (
              <button type="button" className={btnGhost} disabled={act.busy || !act.ready} onClick={() => set('review')}>
                أعده للمراجعة
              </button>
            ) : null}
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap items-end gap-2">
          <select value={target} onChange={(e) => setTarget(e.target.value)} className={`${inputCls} max-w-sm`}>
            <option value="">— {kind === 'section' ? `اختر ${type === 'hifz' ? 'حلقة التحفيظ' : 'الدورة'}` : 'اختر الموظف'} —</option>
            {(kind === 'teacher' && item.data.candidates?.length
              ? [...(item.data.candidates as { id: string; name: string }[]), ...options.filter((o) => !(item.data.candidates as { id: string }[]).some((c) => c.id === o.id))]
              : kind === 'section'
                ? sectionOptions
                : options
            ).map((o) => (
              <option key={o.id} value={o.id}>
                {o.name}
              </option>
            ))}
          </select>
          <button type="button" className={btnPrimary} disabled={act.busy || !act.ready || !target || target === item.sufraa_id} onClick={() => set('link', target)}>
            اربط
          </button>
          {kind === 'section' && type === 'course' ? (
            <button type="button" className={btnGhost} disabled={act.busy || !act.ready || item.status === 'create'} onClick={() => set('create')}>
              أنشئ دورة جديدة
            </button>
          ) : null}
          <button type="button" className={btnGhost} disabled={act.busy || !act.ready || item.status === 'skipped'} onClick={() => set('skip')}>
            تخطَّ
          </button>
          {kind === 'section' && item.status === 'skipped' ? (
            <button type="button" className={btnGhost} disabled={act.busy || !act.ready} onClick={() => set('review')}>
              ألغِ التخطّي
            </button>
          ) : null}
        </div>
      )}
      {act.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{act.error}</p> : null}
      {act.done ? <p className="text-sm font-bold text-ok-fg">{act.done}</p> : null}
    </li>
  );
}

// نوع البرنامج كله: يغيّر كل شعبه، والجديدة فيه لاحقاً تأخذه
function ProgramTypes({ items }: { items: LinkItem[] }) {
  const act = useAction();
  const programs = new Map<string, { name: string; hifz: number; course: number }>();
  for (const i of items) {
    const id = i.data.program_id;
    if (!id) continue;
    const p = programs.get(id) ?? { name: String(i.data.program_name ?? '—'), hifz: 0, course: 0 };
    p[i.target_type === 'hifz' ? 'hifz' : 'course'] += 1;
    programs.set(id, p);
  }
  if (!programs.size) return null;
  const apply = (id: string, name: string, t: SectionType, linked: number) => {
    if (
      linked &&
      !window.confirm(
        `تجعل كل شعب «${name}» ${t === 'hifz' ? 'حلقات تحفيظ' : 'دورات'}؟ ما كان منها مربوطاً بنوع آخر يُفكّ ربطه وتبقى حلقته كما هي، وتُنشئ المزامنة التالية بدلها بالنوع الجديد وتنقل إليها تسجيلات الطلاب.`,
      )
    )
      return;
    void act.run(() => rpc('rakeeza_program_type', { p_program_id: id, p_type: t }), { success: 'حُفظ النوع: يُطبَّق في المزامنة التالية' });
  };
  return (
    <div className="space-y-2 rounded-xl border border-line bg-navy-50 p-4">
      <p className="text-sm font-bold text-navy">نوع البرنامج كله</p>
      {[...programs].map(([id, p]) => {
        const linkedOther = (t: SectionType) => items.filter((i) => i.data.program_id === id && i.status === 'linked' && (i.target_type ?? 'course') !== t).length;
        return (
          <div key={id} className="flex flex-wrap items-center gap-2 text-sm">
            <span className="font-bold text-navy">{p.name}</span>
            <span className="text-xs text-ink-muted">
              ({p.hifz} حلقة تحفيظ · {p.course} دورة)
            </span>
            <button type="button" className={btnGhost} disabled={act.busy || !act.ready || p.course === 0} onClick={() => apply(id, p.name, 'hifz', linkedOther('hifz'))}>
              طبّق «حلقة تحفيظ» على كل شعبه
            </button>
            <button type="button" className={btnGhost} disabled={act.busy || !act.ready || p.hifz === 0} onClick={() => apply(id, p.name, 'course', linkedOther('course'))}>
              طبّق «دورة» على كل شعبه
            </button>
          </div>
        );
      })}
      {act.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{act.error}</p> : null}
      {act.done ? <p className="text-sm font-bold text-ok-fg">{act.done}</p> : null}
    </div>
  );
}

export function RakeezaLinks({ kind, list, pending }: { kind: 'section' | 'teacher' | 'student'; list: LinkList; pending: number }) {
  const [all, setAll] = useState(false);
  if (!list.items.length) {
    return <Empty>{kind === 'student' ? 'لا طلاب ينتظرون المراجعة.' : 'لا شيء بعد: شغّل المزامنة مرة لتظهر بيانات الركيزة هنا.'}</Empty>;
  }
  const shown = all ? list.items : list.items.filter((i) => i.status !== 'linked');
  return (
    <div className="space-y-3">
      {kind === 'section' ? <ProgramTypes items={list.items} /> : null}
      <div className="flex flex-wrap items-center gap-3 text-sm">
        <span className="text-gold-700">ينتظر قرارك : </span>
        <span className="font-bold text-navy">{pending}</span>
        {kind !== 'student' ? (
          <button type="button" className={btnGhost} onClick={() => setAll(!all)}>
            {all ? 'ما يحتاج قراراً فقط' : `عرض الكل (${list.items.length})`}
          </button>
        ) : null}
      </div>
      {shown.length ? (
        <ul className="space-y-2">
          {shown.map((i) => (
            <Row key={i.rakeeza_id} kind={kind} item={i} options={list.options} />
          ))}
        </ul>
      ) : (
        <Empty>كل ما في هذه القائمة مربوط.</Empty>
      )}
    </div>
  );
}
