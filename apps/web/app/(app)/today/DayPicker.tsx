'use client';

import { useRouter } from 'next/navigation';

export function DayPicker({ date, min, max, circle }: { date: string; min: string; max: string; circle?: string }) {
  const router = useRouter();
  return (
    <label className="inline-flex items-center gap-2 rounded-xl bg-navy-50 px-3 py-1.5 text-sm font-bold text-primary-container">
      اليوم
      <input
        type="date"
        value={date}
        min={min}
        max={max}
        onChange={(e) => e.target.value && router.push(`/today?date=${e.target.value}${circle ? `&circle=${circle}` : ''}`)}
        className="rounded-lg border border-line bg-white px-2 py-1 text-sm font-bold text-primary-container"
      />
    </label>
  );
}
