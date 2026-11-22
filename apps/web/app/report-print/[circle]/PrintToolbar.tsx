'use client';

import { useEffect } from 'react';
import { fitTables } from '@/components/FitTables';

/** كل الصور (ورقة الأكاديمية وغيرها) محمَّلة */
function imagesLoaded(): Promise<void> {
  const pending = [...document.images].filter((i) => !i.complete);
  return Promise.all(pending.map((i) => new Promise<void>((r) => (i.addEventListener('load', () => r(), { once: true }), i.addEventListener('error', () => r(), { once: true }))))).then(() => undefined);
}

/**
 * شريط أعلى نسخة PDF (لا يُطبع): زر الحفظ، وفتح نافذة الطباعة تلقائياً عند ?auto=1
 * بعد تحميل ورقة الأكاديمية (حتى لا تُطبع الصفحة بلا خلفية). اسم المستند يصبح اسم ملف PDF المقترح.
 * وعلامة الجاهزية data-pdf-ready (D139) بعد الصور والخطوط وضبط الجداول: ينتظرها الخادم قبل حفظ الملف.
 */
export function PrintToolbar({ auto, fileName, landscape = false }: { auto: boolean; fileName: string; landscape?: boolean }) {
  useEffect(() => {
    document.title = fileName;
    let live = true;
    void Promise.all([imagesLoaded(), document.fonts?.ready]).then(() => {
      if (!live) return;
      if (document.querySelector('table.rtable')) fitTables();
      // setTimeout لا requestAnimationFrame: الأخير يتوقف في التبويب غير الظاهر
      setTimeout(() => {
        document.documentElement.dataset.pdfName = fileName;
        document.documentElement.dataset.pdfReady = '1';
        if (auto) setTimeout(() => window.print(), 300);
      }, 0);
    });
    return () => {
      live = false;
    };
  }, [auto, fileName]);

  return (
    <div className="sticky top-0 z-10 flex items-center justify-between gap-3 bg-navy px-4 py-2 text-sm text-white print:hidden">
      <span>لحفظ الملف PDF: اضغط الزر ثم اختر «حفظ بتنسيق PDF» واتجاه الصفحة {landscape ? 'أفقي (بالعرض)' : 'عمودي'}، وفعّل «رسومات الخلفية».</span>
      <button type="button" onClick={() => window.print()} className="rounded-lg bg-gold px-4 py-1.5 font-bold text-navy">
        حفظ PDF / طباعة
      </button>
    </div>
  );
}
