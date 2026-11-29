'use client';

import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { AcademyIcon, type AcademyIconName } from '@/components/AcademyIcon';
import { btnGold, btnGhost, btnPrimary } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';

export function FinanceDialog({ title, description, trigger, triggerLabel, triggerClass, initiallyOpen, children }: {
  title: string;
  description?: string;
  trigger: ReactNode;
  triggerLabel?: string;
  triggerClass: string;
  initiallyOpen?: boolean;
  children: ReactNode;
}) {
  const ready = useHydrated();
  const heading = useId();
  const dialog = useRef<HTMLDialogElement>(null);
  const opener = useRef<HTMLButtonElement>(null);
  const [visited, setVisited] = useState(Boolean(initiallyOpen));

  useEffect(() => {
    if (initiallyOpen && dialog.current && !dialog.current.open) {
      setVisited(true);
      dialog.current.showModal();
    }
  }, [initiallyOpen]);

  return (
    <>
      <button ref={opener} type="button" aria-label={triggerLabel} disabled={!ready} className={triggerClass}
        onClick={() => { setVisited(true); dialog.current?.showModal(); }}>{trigger}</button>
      <dialog ref={dialog} dir="rtl" aria-labelledby={heading} onClose={() => opener.current?.focus({ preventScroll: true })}
        className="m-auto max-h-[90dvh] w-[calc(100%_-_1.5rem)] max-w-3xl overflow-y-auto rounded-2xl border border-line bg-white p-0 text-ink shadow-xl backdrop:bg-navy/60">
        <div className="sticky top-0 z-10 flex items-start justify-between gap-4 border-b border-line bg-white p-4 sm:px-6">
          <div>
            <h2 id={heading} className="text-xl font-extrabold text-navy">{title}</h2>
            {description ? <p className="text-sm text-ink-muted">{description}</p> : null}
          </div>
          <button type="button" onClick={() => dialog.current?.close()} aria-label="إغلاق"
            className="grid h-11 w-11 shrink-0 place-items-center rounded-lg border border-line text-navy hover:bg-paper">
            <AcademyIcon name="close" />
          </button>
        </div>
        {visited ? <div className="space-y-4 p-4 sm:p-6">{children}</div> : null}
      </dialog>
    </>
  );
}


export function FinanceLaunch({ label, description, icon, children, initiallyOpen }: {
  label: string; description?: string; icon: AcademyIconName; children: ReactNode; initiallyOpen?: boolean;
}) {
  return (
    <FinanceDialog title={label} description={description} initiallyOpen={initiallyOpen} triggerClass={btnGold}
      trigger={<><AcademyIcon name={icon} size={18} />{label}</>}>
      {children}
    </FinanceDialog>
  );
}


export function FinanceScopeOptions({ academy, center }: { academy?: ReactNode; center?: ReactNode }) {
  const [scope, setScope] = useState<'academy' | 'center' | null>(null);
  if (!academy || !center) return <>{academy ?? center}</>;
  return (
    <div className="space-y-4">
      <fieldset className="flex flex-wrap gap-2">
        <legend className="mb-2 text-sm font-bold text-navy">اختر الجهة</legend>
        <button type="button" aria-pressed={scope === 'academy'} className={scope === 'academy' ? btnPrimary : btnGhost}
          onClick={() => setScope('academy')}>الأكاديمية</button>
        <button type="button" aria-pressed={scope === 'center'} className={scope === 'center' ? btnPrimary : btnGhost}
          onClick={() => setScope('center')}>أحد المراكز</button>
      </fieldset>
      <div hidden={scope !== 'academy'}>{academy}</div>
      <div hidden={scope !== 'center'}>{center}</div>
    </div>
  );
}
