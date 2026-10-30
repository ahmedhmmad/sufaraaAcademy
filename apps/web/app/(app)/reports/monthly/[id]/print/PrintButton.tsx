'use client';

import { btnPrimary } from '@/components/ui';

export function PrintButton() {
  return (
    <button type="button" className={btnPrimary} onClick={() => window.print()}>
      طباعة / حفظ PDF
    </button>
  );
}
