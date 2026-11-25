import type { ChangeEvent } from 'react';

// اختيار الشهر من قائمة واحدة قصيرة: أشهر السنة الحالية الاثنا عشر (بدل <input type="month"> الذي يتحوّل إلى كتابة نصية
// في متصفحات كثيرة). إن كانت القيمة المحفوظة من سنة أخرى عُرضت أشهر سنتها حتى لا تضيع.
// بلا حالة ولا hooks، فيعمل في صفحات الخادم داخل نموذج GET وفي المكوّنات التفاعلية على السواء. القيمة بصيغة YYYY-MM.

const MONTHS = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

const key = (y: number, m: number) => `${y}-${String(m).padStart(2, '0')}`;
const valid = (k?: string | null): k is string => !!k && /^\d{4}-(0[1-9]|1[0-2])/.test(k);

export function MonthSelect({
  name,
  id,
  value,
  defaultValue,
  onChange,
  min,
  max,
  className,
  ariaLabel,
}: {
  name?: string;
  id?: string;
  value?: string;
  defaultValue?: string;
  onChange?: (value: string) => void;
  /** أقدم شهر مسموح (YYYY-MM)؛ ما قبله معطّل */
  min?: string;
  /** آخر شهر مسموح (YYYY-MM)؛ ما بعده معطّل */
  max?: string;
  className?: string;
  ariaLabel?: string;
}) {
  const current = valid(value) ? value.slice(0, 7) : valid(defaultValue) ? defaultValue.slice(0, 7) : null;
  const year = current ? Number(current.slice(0, 4)) : new Date().getFullYear();
  const lo = valid(min) ? min.slice(0, 7) : null;
  const hi = valid(max) ? max.slice(0, 7) : null;

  const shared = { name, id, className, 'aria-label': ariaLabel } as const;
  const handler = onChange ? { onChange: (e: ChangeEvent<HTMLSelectElement>) => onChange(e.target.value) } : {};
  const body = MONTHS.map((label, i) => {
    const v = key(year, i + 1);
    const out = v !== current && ((lo !== null && v < lo) || (hi !== null && v > hi));
    return (
      <option key={v} value={v} disabled={out}>
        {label} {year}
      </option>
    );
  });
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
