import { Icon } from '@/components/icons';

// تمييز حلقة التحفيظ عن الدورة بمجرد النظر (D106): لونان مشتقان من الهوية، هادئان على العين.
// التحفيظ: ذهبي فاتح وأيقونة المصحف. الدورة: كحلي فاتح وأيقونة اللوح. يُستعملان بالطريقة نفسها في كل صفحة.
export type CircleKind = 'hifz' | 'course';

const KIND = {
  hifz: {
    label: 'حلقة تحفيظ',
    short: 'تحفيظ',
    icon: 'book',
    tag: 'border-gold-200 bg-gold-50 text-gold-700',
    stripe: '!border-s-[6px] !border-s-gold-400',
  },
  course: {
    label: 'دورة',
    short: 'دورة',
    icon: 'clipboard',
    tag: 'border-navy-200 bg-navy-50 text-navy-700',
    stripe: '!border-s-[6px] !border-s-navy-400',
  },
} as const;

const kindOf = (type: string): CircleKind => (type === 'course' ? 'course' : 'hifz');

/** شارة النوع: لون وأيقونة واسم. `short` للأماكن الضيقة («تحفيظ» بدل «حلقة تحفيظ») */
export function KindTag({ type, short = false, cssIcon = false, label }: { type: string; short?: boolean; cssIcon?: boolean; label?: string }) {
  const k = KIND[kindOf(type)];
  return (
    <span className={`inline-flex h-7 items-center gap-1.5 whitespace-nowrap rounded-full border px-2.5 text-xs font-bold ${k.tag} ${cssIcon ? `kind-icon-${k.icon}` : ''}`}>
      {!cssIcon && Icon[k.icon]('h-3.5 w-3.5')}
      {label ?? (short ? k.short : k.label)}
    </span>
  );
}

/** صفة المعلم (spec/125) بشارتي النوع نفسيهما: من يجمع بينهما تظهر له الاثنتان */
export function TeacherKindTags({ kinds }: { kinds: readonly string[] | undefined }) {
  if (!kinds?.length) return null;
  return (
    <>
      {kinds.includes('hifz') ? <KindTag type="hifz" label="تحفيظ" /> : null}
      {kinds.includes('course') ? <KindTag type="course" label="دورات" /> : null}
    </>
  );
}

/** تبويبا «حلقات التحفيظ» و«الدورات» بعدد كلٍّ منهما: تقاريرهما لا تُخلط (تعديل D284). query: بقية التصفية المختارة */
export function KindTabs({ base, query, current, counts }: { base: string; query: Record<string, string | undefined>; current: CircleKind; counts: Record<CircleKind, number> }) {
  const tabs: [CircleKind, string][] = [['hifz', 'حلقات التحفيظ'], ['course', 'الدورات']];
  return (
    <nav className="flex w-fit max-w-full gap-1 overflow-x-auto rounded-2xl border border-line bg-white p-1.5 shadow-card" aria-label="نوع التقارير">
      {tabs.map(([k, label]) => {
        const q = new URLSearchParams();
        for (const [name, v] of Object.entries(query)) if (v) q.set(name, v);
        q.set('t', k);
        return (
          <a
            key={k}
            href={`${base}?${q.toString()}`}
            aria-current={current === k ? 'page' : undefined}
            className={`inline-flex items-center gap-2 whitespace-nowrap rounded-xl px-4 py-2 text-sm font-bold transition ${current === k ? 'bg-gold-gradient text-navy-900 shadow' : 'text-navy hover:bg-navy-50'}`}
          >
            {Icon[KIND[k].icon]('h-4 w-4')}
            {label}
            <span className="tabular-nums">({counts[k]})</span>
          </a>
        );
      })}
    </nav>
  );
}

/** النوع المعروض: المختار، وإلا التحفيظ ما لم يكن كل ما للمستخدم دورات */
export const pickKind = (t: string | undefined, types: string[]): CircleKind =>
  t === 'hifz' || t === 'course' ? t : types.length > 0 && types.every((x) => x === 'course') ? 'course' : 'hifz';

/** شريط جانبي بلون النوع للبطاقات والصفوف: يُضاف إلى صنف العنصر */
export const kindStripe = (type: string) => KIND[kindOf(type)].stripe;
