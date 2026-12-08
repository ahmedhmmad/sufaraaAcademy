'use client';

import { useState } from 'react';

/** مطابقة ملف {what} ببصمته (SHA-256) في المتصفح: لا يُرفع الملف إلى أي مكان. تغيير بايت واحد يجعله «غير مطابق» (AC-8.4) */
export function FileCheck({ sha256, what = 'الشهادة', previous = [] }: { sha256: string; what?: string; previous?: { pdf_sha256: string; replaced_at: string }[] }) {
  const [state, setState] = useState<null | 'match' | 'mismatch' | { replaced_at: string }>(null);
  return (
    <section className="rounded-2xl border border-line bg-white p-5 text-sm">
      <p className="mb-2 font-bold text-navy">مطابقة ملف {what}</p>
      <p className="mb-3 text-ink-muted">اختر ملف PDF الذي بين يديك للتأكد أنه الملف الأصلي نفسه دون أي تعديل. الفحص في جهازك ولا يُرفع الملف.</p>
      <input
        type="file"
        accept="application/pdf"
        aria-label={`ملف ${what}`}
        onChange={async (e) => {
          const f = e.target.files?.[0];
          if (!f) return;
          const digest = await crypto.subtle.digest('SHA-256', await f.arrayBuffer());
          const hex = [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
          const old = previous.find((p) => p.pdf_sha256 === hex);
          setState(hex === sha256 ? 'match' : old ? { replaced_at: old.replaced_at } : 'mismatch');
        }}
      />
      {state === 'match' ? <p className="mt-3 font-extrabold text-ok-fg">✓ الملف مطابق للأصل</p> : null}
      {state && typeof state === 'object' ? (
        <p className="mt-3 font-extrabold text-warn-fg">✓ نسخة سابقة صحيحة من هذه {what === 'الشهادة' ? 'الشهادة' : 'الوثيقة'}، استُبدلت بنسخة جديدة في {new Date(state.replaced_at).toLocaleDateString('ar-EG')}</p>
      ) : null}
      {state === 'mismatch' ? <p className="mt-3 font-extrabold text-bad-fg">✕ الملف غير مطابق: عُدِّل أو ليس ملف هذه {what === 'الشهادة' ? 'الشهادة' : 'الوثيقة'}</p> : null}
    </section>
  );
}
