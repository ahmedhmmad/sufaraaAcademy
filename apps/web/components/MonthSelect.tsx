import type { ChangeEvent } from 'react';

// اختيار الشهر من قائمة (بدل <input type="month"> الذي يتحوّل إلى كتابة نصية في متصفحات كثيرة).
// بلا حالة ولا hooks، فيعمل في صفحات الخادم داخل نموذج GET وفي المكوّنات التفاعلية على السواء. القيمة بصيغة YYYY-MM.

const MONTHS = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

const key = (y: number, m: number) => `${y}-${String(m).padStart(2, '0')}`;
const toIndex = (k: string) => Number(k.slice(0, 4)) * 12 + Number(k.slice(5, 7)) - 1;
const valid = (k?: string | null): k is string => !!k && /^\d{4}-(0[1-9]|1[0-2])/.test(k);

export function MonthSelect({
  name,
  id,
  value,
  defaultValue,
  onChange,
  min = '2025-01',
  max,
  className,
  ariaLabel,
}: {
  name?: string;
  id?: string;
  value?: string;
  defaultValue?: string;
  onChange?: (value: string) => void;
  /** أقدم شهر (YYYY-MM) */
  min?: string;
  /** آخر شهر؛ الافتراضي بعد الشهر الحالي بسنة */
  max?: string;
  className?: string;
  ariaLabel?: string;
}) {
  const now = new Date();
  const nowIdx = now.getFullYear() * 12 + now.getMonth();
  const current = valid(value) ? value.slice(0, 7) : valid(defaultValue) ? defaultValue.slice(0, 7) : null;
  let lo = toIndex(valid(min) ? min : '2025-01');
  let hi = valid(max) ? toIndex(max) : nowIdx + 12;
  // القيمة الحالية تبقى في القائمة ولو خرجت عن المدى
  if (current) {
    lo = Math.min(lo, toIndex(current));
    hi = Math.max(hi, toIndex(current));
  }
  const options: { v: string; label: string }[] = [];
  for (let i = hi; i >= lo; i--) {
    const y = Math.floor(i / 12);
    const m = (i % 12) + 1;
    options.push({ v: key(y, m), label: `${MONTHS[m - 1]} ${y}` });
  }
  const shared = { name, id, className, 'aria-label': ariaLabel } as const;
  const handler = onChange ? { onChange: (e: ChangeEvent<HTMLSelectElement>) => onChange(e.target.value) } : {};
  const body = options.map((o) => (
    <option key={o.v} value={o.v}>
      {o.label}
    </option>
  ));
  return value !== undefined ? (
    <select {...shared} {...handler} value={current ?? ''}>
      {current ? null : <option value="">اختر الشهر</option>}
      {body}
    </select>
  ) : (
    <select {...shared} {...handler} defaultValue={current ?? ''}>
      {current ? null : <option value="">اختر الشهر</option>}
      {body}
    </select>
  );
}
