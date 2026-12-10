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
export function KindTag({ type, short = false, cssIcon = false }: { type: string; short?: boolean; cssIcon?: boolean }) {
  const k = KIND[kindOf(type)];
  return (
    <span className={`inline-flex h-7 items-center gap-1.5 whitespace-nowrap rounded-full border px-2.5 text-xs font-bold ${k.tag} ${cssIcon ? `kind-icon-${k.icon}` : ''}`}>
      {!cssIcon && Icon[k.icon]('h-3.5 w-3.5')}
      {short ? k.short : k.label}
    </span>
  );
}

/** شريط جانبي بلون النوع للبطاقات والصفوف: يُضاف إلى صنف العنصر */
export const kindStripe = (type: string) => KIND[kindOf(type)].stripe;
