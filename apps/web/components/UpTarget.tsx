'use client';

import { useEffect, useSyncExternalStore } from 'react';

export interface Up { href: string; label: string }

// المستوى الأعلى للصفحة المعروضة: تحدده الصفحة نفسها (مثل الدورة ← مركزها)، ويقرؤه زر «رجوع» في التخطيط
let target: Up | null = null;
const subs = new Set<() => void>();
const emit = () => subs.forEach((f) => f());

/** تعلن الصفحة به مستواها الأعلى؛ لا يرسم شيئاً */
export function SetUp({ href, label }: Up) {
  useEffect(() => {
    target = { href, label };
    emit();
    return () => {
      if (target?.href === href) {
        target = null;
        emit();
      }
    };
  }, [href, label]);
  return null;
}

export function useUp(): Up | null {
  return useSyncExternalStore(
    (f) => {
      subs.add(f);
      return () => subs.delete(f);
    },
    () => target,
    () => null,
  );
}
