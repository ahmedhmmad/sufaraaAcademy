'use client';

import { useId, useState } from 'react';
import { inputCls } from '@/components/ui';
import { findSurah, suggestSurahs } from '@/lib/course-week';

/** سورة الدورة الحالية بالكتابة: «الب» تقترح «البقرة»، والاختيار بالنقر أو بالأسهم وEnter (spec/115) */
export function SurahInput({ id, value, onChange, disabled }: { id: string; value: string; onChange: (v: string) => void; disabled: boolean }) {
  const listId = useId();
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(0);
  const options = open && !disabled ? suggestSurahs(value) : [];
  const pick = (name: string) => {
    onChange(name);
    setOpen(false);
  };
  return (
    <div className="relative">
      <input
        id={id}
        role="combobox"
        aria-expanded={options.length > 0}
        aria-controls={listId}
        aria-autocomplete="list"
        aria-activedescendant={options.length ? `${listId}-${active}` : undefined}
        autoComplete="off"
        value={value}
        disabled={disabled}
        placeholder="اكتب أول الاسم: الب ← البقرة"
        className={inputCls}
        onChange={(e) => {
          onChange(e.target.value);
          setActive(0);
          setOpen(true);
        }}
        onBlur={() => {
          setOpen(false);
          const s = findSurah(value);
          if (s && s.name !== value) onChange(s.name);
        }}
        onKeyDown={(e) => {
          if (!options.length) return;
          if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
            e.preventDefault();
            setActive((a) => (a + (e.key === 'ArrowDown' ? 1 : options.length - 1)) % options.length);
          } else if (e.key === 'Enter') {
            e.preventDefault();
            pick(options[active]!.name);
          } else if (e.key === 'Escape') setOpen(false);
        }}
      />
      {options.length ? (
        <ul id={listId} role="listbox" aria-label="السور المقترحة" className="absolute z-20 mt-1 w-full overflow-hidden rounded-xl border border-line bg-white shadow-card">
          {options.map((s, i) => (
            <li
              key={s.number}
              id={`${listId}-${i}`}
              role="option"
              aria-selected={i === active}
              // قبل blur الحقل
              onMouseDown={(e) => {
                e.preventDefault();
                pick(s.name);
              }}
              className={`cursor-pointer px-3.5 py-2.5 text-sm font-bold text-navy ${i === active ? 'bg-gold-soft' : 'hover:bg-navy-50'}`}
            >
              {s.name}
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
