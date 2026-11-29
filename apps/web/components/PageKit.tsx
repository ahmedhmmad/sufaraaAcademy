// عناصر صفحات التفاصيل الموحّدة (إعادة الهيكلة بطلب المالك 2026-11-05): ترويسة الكيان، ومؤشرات بألوان ومعانٍ مختلفة،
// وعناوين أقسام واضحة، وتبويبات بروابط. تُستعمل في صفحات المركز والطالب، وتُطبَّق على بقية الصفحات لاحقاً.
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { SetUp } from '@/components/UpTarget';

export type Accent = 'navy' | 'gold' | 'green' | 'info';

/** مؤشر رئيسي: الرقم أكبر عنصر، وشريط جانبي ولون يميزان معناه، وجملة تشرحه */
export function Kpi({ label, value, unit, hint, icon, accent, selected = false, children }: { label: string; value: string | number; unit?: string; hint?: string; icon: keyof typeof Icon; accent: Accent; selected?: boolean; children?: ReactNode }) {
  // شريط علوي ملوّن وأيقونة ملوّنة ورقم بلون المعنى: تمييز واضح بين المؤشرات من النظرة الأولى (ملاحظة المالك)
  const bar = { navy: 'bg-navy', gold: 'bg-gold-gradient', green: 'bg-navy-400', info: 'bg-gold-300' }[accent];
  const chip = { navy: 'bg-navy text-gold-300', gold: 'bg-gold-gradient text-navy-900', green: 'bg-navy-100 text-navy-700', info: 'bg-gold-100 text-gold-700' }[accent];
  const num = { navy: 'text-navy', gold: 'text-gold-700', green: 'text-navy-600', info: 'text-gold-700' }[accent];
  return (
    <div className={`relative h-full overflow-hidden rounded-2xl border border-line bg-white p-5 pt-6 shadow-card ${selected ? 'ring-2 ring-gold ring-offset-2 ring-offset-paper' : ''}`}>
      <span className={`absolute inset-x-0 top-0 h-1.5 ${bar}`} aria-hidden="true" />
      <div className="flex items-center gap-2 text-sm font-bold text-ink-muted">
        <span className={`flex h-8 w-8 items-center justify-center rounded-lg ${chip}`}>{Icon[icon]('h-4 w-4')}</span>
        {label}
      </div>
      <div className="mt-3 flex items-baseline gap-1.5">
        <span className={`text-4xl font-extrabold tabular-nums leading-none ${num}`}>{value}</span>
        {unit ? <span className="text-sm font-bold text-ink-muted">{unit}</span> : null}
      </div>
      {hint ? <p className="mt-2 text-xs text-ink-muted">{hint}</p> : null}
      {children}
    </div>
  );
}

/** عنوان قسم بخط ذهبي يفصله عما قبله */
export function Section({ title, subtitle, action, children }: { title: string; subtitle?: string; action?: ReactNode; children: ReactNode }) {
  return (
    <section className="space-y-3">
      <div className="flex flex-wrap items-end justify-between gap-3 border-b-2 border-gold/60 pb-2">
        <div>
          <h2 className="text-lg font-extrabold text-navy">{title}</h2>
          {subtitle ? <p className="text-sm text-ink-muted">{subtitle}</p> : null}
        </div>
        {action}
      </div>
      {children}
    </section>
  );
}

/** تبويبات صفحة الكيان بروابط (?tab=) */
export function TabBar({ base, tabs, current, label, param = 'tab', prefetch }: { base: string; tabs: readonly (readonly [string, string])[]; current: string; label: string; param?: string; prefetch?: boolean }) {
  return (
    <nav className="flex gap-1 overflow-x-auto rounded-2xl border border-line bg-white p-1.5 shadow-card" aria-label={label}>
      {tabs.map(([k, text]) => (
        <Link
          key={k}
          href={`${base}?${param}=${k}`}
          prefetch={prefetch && k === current ? false : prefetch}
          aria-current={current === k ? 'page' : undefined}
          className={`whitespace-nowrap rounded-xl px-4 py-2 text-sm font-bold transition ${current === k ? 'bg-gold-gradient text-navy-900 shadow' : 'text-navy hover:bg-navy-50'}`}
        >
          {text}
        </Link>
      ))}
    </nav>
  );
}

/** ترويسة كحلية: رابط العودة، والاسم، وسطر التعريف، وشارات، وإجراءات */
export function EntityHero({ back, title, avatar, meta, badges, actions, compact = false }: { back: { href: string; label: string }; title: string; avatar?: string; meta: ReactNode; badges?: ReactNode; actions?: ReactNode; /** ترويسة مضغوطة (شاشة الحلقة اليومية) */ compact?: boolean }) {
  return (
    <section className={`relative overflow-hidden rounded-[18px] bg-navy-gradient text-white shadow-lift ${compact ? 'px-4 py-3 md:px-5 md:py-3.5' : 'p-6 md:p-8'}`}>
      <SetUp href={back.href} label={back.label} />
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 items-start gap-4">
          {avatar ? <span className="flex h-16 w-16 shrink-0 items-center justify-center rounded-2xl bg-white/10 text-3xl font-extrabold text-gold-300">{avatar}</span> : null}
          <div className="min-w-0">
            <Link href={back.href} className="inline-flex items-center gap-1 text-xs font-bold text-gold-300 hover:underline">
              {back.label}
            </Link>
            <h1 className={compact ? 'mt-0.5 text-lg font-extrabold md:text-xl' : 'mt-1 text-2xl font-extrabold md:text-3xl'}>{title}</h1>
            <div className={`flex flex-wrap gap-x-4 gap-y-1 text-white/75 ${compact ? 'mt-1 text-xs' : 'mt-2 text-sm'}`}>{meta}</div>
            {badges ? <div className={`flex flex-wrap gap-2 ${compact ? 'mt-1.5' : 'mt-3'}`}>{badges}</div> : null}
          </div>
        </div>
        {actions}
      </div>
    </section>
  );
}
