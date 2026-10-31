'use client';

import { useEffect } from 'react';

/**
 * شريط أعلى نسخة PDF (لا يُطبع): زر الحفظ، وفتح نافذة الطباعة تلقائياً عند ?auto=1
 * بعد تحميل ورقة الأكاديمية (حتى لا تُطبع الصفحة بلا خلفية). اسم المستند يصبح اسم ملف PDF المقترح.
 */
export function PrintToolbar({ auto, fileName }: { auto: boolean; fileName: string }) {
  useEffect(() => {
    document.title = fileName;
    if (!auto) return;
    const img = document.querySelector<HTMLImageElement>('img.lh-bg');
    const go = () => setTimeout(() => window.print(), 300);
    if (!img || img.complete) go();
    else img.addEventListener('load', go, { once: true });
  }, [auto, fileName]);

  return (
    <div className="sticky top-0 z-10 flex items-center justify-between gap-3 bg-[#0f2352] px-4 py-2 text-sm text-white print:hidden">
      <span>لحفظ الملف PDF: اضغط الزر ثم اختر «حفظ بتنسيق PDF» واتجاه الصفحة عمودي، وفعّل «رسومات الخلفية».</span>
      <button type="button" onClick={() => window.print()} className="rounded-lg bg-[#c9972b] px-4 py-1.5 font-bold text-[#0f2352]">
        حفظ PDF / طباعة
      </button>
    </div>
  );
}
