'use client';

// تصفية كشف الحضور: قائمة الحلقات تتبع المركز والقسم فوراً (لا تنتظر «عرض»)، واختيار الحلقة يعرض كشفها مباشرة (ملاحظة المالك 2026-11-06).
import { useRef, useState } from 'react';
import { btnGhost, inputCls } from '@/components/ui';

interface Circle {
  id: string;
  name: string;
  type: string;
  center_id: string;
}

export function CircleFilter({
  month,
  centers,
  circles,
  center,
  type,
  circle,
  showCenter,
  showType,
}: {
  month: string;
  centers: { id: string; name: string }[];
  circles: Circle[];
  center: string;
  type: string;
  circle: string;
  showCenter: boolean;
  showType: boolean;
}) {
  const [c, setC] = useState(center);
  const [t, setT] = useState(type);
  const form = useRef<HTMLFormElement>(null);
  const choices = circles.filter((x) => (!c || x.center_id === c) && (!t || x.type === t));
  const selected = choices.some((x) => x.id === circle) ? circle : (choices[0]?.id ?? '');

  return (
    <form ref={form} method="get" className="flex flex-wrap items-end gap-2">
      <input type="hidden" name="m" value={month} />
      {showCenter ? (
        <label className="text-sm">
          <span className="mb-1 block font-bold text-gold-700">المركز :</span>
          <select name="center" value={c} onChange={(e) => setC(e.target.value)} className={`${inputCls} min-w-40`}>
            <option value="">كل المراكز</option>
            {centers.map((x) => (
              <option key={x.id} value={x.id}>{x.name}</option>
            ))}
          </select>
        </label>
      ) : null}
      {showType ? (
        <label className="text-sm">
          <span className="mb-1 block font-bold text-gold-700">القسم :</span>
          <select name="type" value={t} onChange={(e) => setT(e.target.value)} className={`${inputCls} min-w-32`}>
            <option value="">الكل</option>
            <option value="hifz">التحفيظ</option>
            <option value="course">الدورات</option>
          </select>
        </label>
      ) : null}
      <label className="text-sm">
        <span className="mb-1 block font-bold text-gold-700">الحلقة / الدورة :</span>
        <select key={`${c}|${t}`} name="circle" defaultValue={selected} onChange={() => form.current?.requestSubmit()} className={`${inputCls} min-w-52`}>
          {choices.length ? (
            choices.map((x) => (
              <option key={x.id} value={x.id}>
                {x.name} {x.type === 'course' ? '(دورة)' : ''}
              </option>
            ))
          ) : (
            <option value="">لا حلقات</option>
          )}
        </select>
      </label>
      <button type="submit" className={btnGhost} disabled={!choices.length}>
        عرض
      </button>
    </form>
  );
}
