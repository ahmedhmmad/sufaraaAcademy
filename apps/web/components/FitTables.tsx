'use client';

// جداول تقارير PDF والطباعة (D134، طلب المالك 2026-11-20): خلايا عريضة في الوسط، المحتوى بسطر واحد بلا التفاف
// ورأس الجدول على سطرين على الأكثر (فلا يوسّع رأسٌ طويل عموده)، بأكبر خط تتسع له الصفحة: يبدأ من 16px وينزل نصف بكسل حتى يتسع أعرض جدول في التقرير لعرض المنطقة الآمنة،
// وخط واحد لكل جداول التقرير فلا تختلف صفحاته. الجدول يحمل الصنف rtable؛ وخلية الملاحظات (rt-wrap) وحدها تلتف.
import { useLayoutEffect } from 'react';

const MAX = 16;
const MIN = 8;

const CSS = `
  .rtable { table-layout: auto !important; width: 100%; }
  .rtable th, .rtable td {
    white-space: nowrap !important; text-align: center !important; vertical-align: middle !important;
    font-weight: 700 !important; font-size: var(--rt-size, ${MAX}px) !important; line-height: 1.35 !important;
    overflow: visible !important; padding-left: 2px !important; padding-right: 2px !important;
  }
  .rtable th { font-weight: 800 !important; font-size: var(--rt-size, ${MAX}px) !important; white-space: pre-line !important; line-height: 1.2 !important; }
  .rtable .clamp { display: inline !important; -webkit-line-clamp: unset !important; overflow: visible !important; }
  /* الملاحظات نص حر قد يطول: وحدها تلتف (سطران على الأكثر) حتى لا يصغر خط التقرير كله بسببها */
  .rtable td.rt-wrap { white-space: normal !important; max-width: 40mm; }
  .rtable td.rt-wrap .clamp { display: -webkit-box !important; -webkit-line-clamp: 2 !important; -webkit-box-orient: vertical; overflow: hidden !important; }
`;

/** عدد أسطر نص الخلية كما رُسمت */
function lines(el: Element): number {
  const r = document.createRange();
  r.selectNodeContents(el);
  return new Set([...r.getClientRects()].filter((x) => x.width > 0).map((x) => Math.round(x.top))).size;
}

function fits(root: ParentNode): boolean {
  return [...root.querySelectorAll<HTMLTableElement>('table.rtable')].every((t) => {
    const box = t.parentElement;
    if (box && t.scrollWidth > box.clientWidth + 1) return false;
    // الرأس العمودي (أيام الشهر، D153) يُرسم عمودياً فلا تُعدّ أسطره
    return [...t.querySelectorAll('th:not(.rt-vert)')].every((th) => lines(th) <= 2);
  });
}

/** أكبر خط يتسع له أعرض جدول داخل root، يُكتب على style الخاص بـ holder */
function fitIn(root: ParentNode, holder: HTMLElement) {
  for (let s = MAX; s >= MIN; s -= 0.5) {
    holder.style.setProperty('--rt-size', `${s}px`);
    if (fits(root)) return s;
  }
  return MIN;
}

/** خط واحد لكل جداول التقرير؛ وفي الملف المجمَّع (D284) لكل تقرير [data-fit] خطه، فلا يصغّر جدول عريض بقية الملف */
export function fitTables() {
  const groups = document.querySelectorAll<HTMLElement>('[data-fit]');
  if (groups.length) groups.forEach((g) => fitIn(g, g));
  else fitIn(document, document.documentElement);
}

export function FitTables() {
  useLayoutEffect(() => {
    fitTables();
    void document.fonts?.ready.then(() => fitTables());
    window.addEventListener('beforeprint', fitTables);
    return () => window.removeEventListener('beforeprint', fitTables);
  }, []);
  return <style>{CSS}</style>;
}
