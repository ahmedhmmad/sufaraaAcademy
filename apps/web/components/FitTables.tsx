'use client';

// جداول تقارير PDF والطباعة (D134، طلب المالك 2026-11-20): خلايا عريضة في الوسط بسطر واحد بلا التفاف،
// بأكبر خط تتسع له الصفحة: يبدأ من 13px وينزل نصف بكسل حتى يتسع أعرض جدول في التقرير لعرض المنطقة الآمنة،
// وخط واحد لكل جداول التقرير فلا تختلف صفحاته. الجدول يحمل الصنف rtable؛ وخلية الملاحظات (rt-wrap) وحدها تلتف.
import { useLayoutEffect } from 'react';

const MAX = 13;
const MIN = 8;

const CSS = `
  .rtable { table-layout: auto !important; width: 100%; }
  .rtable th, .rtable td {
    white-space: nowrap !important; text-align: center !important; vertical-align: middle !important;
    font-weight: 700 !important; font-size: var(--rt-size, ${MAX}px) !important; line-height: 1.35 !important;
    overflow: visible !important; padding-left: 3px !important; padding-right: 3px !important;
  }
  .rtable th { font-weight: 800 !important; font-size: calc(var(--rt-size, ${MAX}px) + 1px) !important; }
  .rtable .clamp { display: inline !important; -webkit-line-clamp: unset !important; overflow: visible !important; }
  /* الملاحظات نص حر قد يطول: وحدها تلتف (سطران على الأكثر) حتى لا يصغر خط التقرير كله بسببها */
  .rtable td.rt-wrap { white-space: normal !important; max-width: 40mm; }
  .rtable td.rt-wrap .clamp { display: -webkit-box !important; -webkit-line-clamp: 2 !important; -webkit-box-orient: vertical; overflow: hidden !important; }
`;

function fits(): boolean {
  return [...document.querySelectorAll<HTMLTableElement>('table.rtable')].every((t) => {
    const box = t.parentElement;
    return !box || t.scrollWidth <= box.clientWidth + 1;
  });
}

export function fitTables() {
  const root = document.documentElement;
  for (let s = MAX; s >= MIN; s -= 0.5) {
    root.style.setProperty('--rt-size', `${s}px`);
    if (fits()) return s;
  }
  return MIN;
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
