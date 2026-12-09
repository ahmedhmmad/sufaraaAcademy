'use client';

import dynamic from 'next/dynamic';
import { useState } from 'react';

const CenterCreateForm = dynamic(() => import('./CenterCreateForm').then((mod) => mod.CenterCreateForm), {
  loading: () => <p role="status">جارٍ تحميل نموذج المركز…</p>,
});

export function CenterCreateDetails() {
  const [opened, setOpened] = useState(false);
  return (
    <details className="rounded-2xl border border-line bg-white p-4 shadow-card"
      onToggle={(event) => { if (event.currentTarget.open) setOpened(true); }}>
      <summary className="cursor-pointer text-sm font-bold text-navy">إضافة مركز جديد</summary>
      {opened && <div className="mt-3"><CenterCreateForm /></div>}
    </details>
  );
}
