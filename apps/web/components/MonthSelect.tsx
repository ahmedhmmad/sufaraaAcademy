'use client';

import { useEffect, useRef, useState } from 'react';

// منتقي الشهر: زر يعرض الشهر المختار، يفتح لوحة فيها السنة بسهمين للتنقل وشبكة الأشهر 3×4.
// بدل <input type="month"> الذي يتحوّل إلى كتابة نصية في متصفحات كثيرة. القيمة بصيغة YYYY-MM.
// مع `name` تُرسَل القيمة في حقل مخفي، فيعمل داخل نماذج GET في صفحات الخادم كما هي.

const MONTHS = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

const key = (y: number, m: number) => `${y}-${String(m + 1).padStart(2, '0')}`;
const valid = (k?: string | null): k is string => !!k && /^\d{4}-(0[1-9]|1[0-2])/.test(k);

function Chevron({ dir }: { dir: 'right' | 'left' }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" className="h-4 w-4" aria-hidden="true">
      <path d={dir === 'right' ? 'm9 6 6 6-6 6' : 'm15 6-6 6 6 6'} />
    </svg>
  );
}

export function MonthSelect({
  name,
  id,
  value,
  defaultValue,
  onChange,
  min,
  max,
  className = '',
  ariaLabel,
}: {
  name?: string;
  id?: string;
  value?: string;
  defaultValue?: string;
  onChange?: (value: string) => void;
  /** أقدم شهر مسموح (YYYY-MM) */
  min?: string;
  /** آخر شهر مسموح (YYYY-MM) */
  max?: string;
  className?: string;
  ariaLabel?: string;
}) {
  const controlled = value !== undefined;
  const [inner, setInner] = useState(valid(defaultValue) ? defaultValue.slice(0, 7) : '');
  const raw = controlled ? value : inner;
  const current = valid(raw) ? raw.slice(0, 7) : null;
  const lo = valid(min) ? min.slice(0, 7) : null;
  const hi = valid(max) ? max.slice(0, 7) : null;

  const now = new Date();
  const thisMonth = key(now.getFullYear(), now.getMonth());
  const [open, setOpen] = useState(false);
  const [year, setYear] = useState(() => (current ? Number(current.slice(0, 4)) : now.getFullYear()));
  const box = useRef<HTMLSpanElement>(null);
  const picked = useRef(false);

  // بعد أن يحمل الحقل المخفي الشهر الجديد: يُعلَن للنموذج (AutoSubmitForm)
  useEffect(() => {
    if (!picked.current) return;
    picked.current = false;
    box.current?.dispatchEvent(new Event('month-select', { bubbles: true }));
  }, [current]);

  useEffect(() => {
    if (!open) return;
    const away = (e: MouseEvent | TouchEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    };
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', away);
    document.addEventListener('touchstart', away);
    document.addEventListener('keydown', esc);
    return () => {
      document.removeEventListener('mousedown', away);
      document.removeEventListener('touchstart', away);
      document.removeEventListener('keydown', esc);
    };
  }, [open]);

  const toggle = () => {
    if (!open) setYear(current ? Number(current.slice(0, 4)) : now.getFullYear());
    setOpen(!open);
  };
  const pick = (v: string) => {
    picked.current = v !== current;
    if (!controlled) setInner(v);
    onChange?.(v);
    setOpen(false);
  };
  const out = (v: string) => (lo !== null && v < lo) || (hi !== null && v > hi);
  const canPrev = lo === null || year > Number(lo.slice(0, 4));
  const canNext = hi === null || year < Number(hi.slice(0, 4));

  const label = current ? `${MONTHS[Number(current.slice(5, 7)) - 1]} ${current.slice(0, 4)}` : 'اختر الشهر';
  const arrow = 'inline-flex h-8 w-8 items-center justify-center rounded-lg text-navy hover:bg-navy-50 disabled:cursor-not-allowed disabled:opacity-30';

  return (
    <span ref={box} className="relative inline-block">
      {name ? <input type="hidden" name={name} value={current ?? ''} /> : null}
      <button
        type="button"
        id={id}
        aria-label={ariaLabel ? `${ariaLabel}: ${label}` : undefined}
        aria-haspopup="dialog"
        aria-expanded={open}
        onClick={toggle}
        className={`inline-flex items-center justify-between gap-2 text-start ${className}`}
      >
        <span className={current ? '' : 'text-ink-muted'}>{label}</span>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" className="h-4 w-4 shrink-0 text-gold-700" aria-hidden="true">
          <rect x="3.5" y="5" width="17" height="15" rx="2.5" />
          <path d="M8 3v4M16 3v4M3.5 10h17" />
        </svg>
      </button>
      {open ? (
        <div role="dialog" aria-label="اختيار الشهر" className="absolute start-0 top-full z-50 mt-1 w-64 rounded-xl border border-line bg-white p-2 text-sm font-normal shadow-lg">
          <div className="mb-2 flex items-center justify-between rounded-lg bg-navy-50 px-1 py-1">
            {/* في الاتجاه من اليمين لليسار: السهم الأيمن للسنة السابقة والأيسر للتالية */}
            <button type="button" className={arrow} disabled={!canPrev} onClick={() => setYear(year - 1)} aria-label="السنة السابقة">
              <Chevron dir="right" />
            </button>
            <span className="text-base font-bold text-navy tabular-nums">{year}</span>
            <button type="button" className={arrow} disabled={!canNext} onClick={() => setYear(year + 1)} aria-label="السنة التالية">
              <Chevron dir="left" />
            </button>
          </div>
          <div className="grid grid-cols-3 gap-1">
            {MONTHS.map((m, i) => {
              const v = key(year, i);
              const selected = v === current;
              const disabled = out(v) && !selected;
              return (
                <button
                  key={v}
                  type="button"
                  disabled={disabled}
                  aria-pressed={selected}
                  onClick={() => pick(v)}
                  className={`h-10 rounded-lg border text-sm font-bold transition-colors ${
                    selected
                      ? 'border-gold bg-gold text-navy-900'
                      : disabled
                        ? 'cursor-not-allowed border-transparent text-ink-muted/40'
                        : v === thisMonth
                          ? 'border-gold text-gold-700 hover:bg-gold-soft'
                          : 'border-line text-navy hover:bg-navy-50'
                  }`}
                >
                  {m}
                </button>
              );
            })}
          </div>
        </div>
      ) : null}
    </span>
  );
}
