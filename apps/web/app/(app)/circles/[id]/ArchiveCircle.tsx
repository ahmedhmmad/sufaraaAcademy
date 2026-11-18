'use client';

import { btnGhost, btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/**
 * أرشفة حلقة أو دورة واستعادتها (D121): تختفي من القوائم والكشوف والتقارير وبنود الرواتب، ويبقى طلابها وتقدمهم كما هم.
 */
export function ArchiveCircle({ circleId, name, isCourse, archived }: { circleId: string; name: string; isCourse: boolean; archived: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  const what = isCourse ? 'الدورة' : 'الحلقة';
  return (
    <div className="space-y-2">
      {archived ? (
        <button type="button" className={btnPrimary} disabled={busy || !ready}
          onClick={() => run(() => rpc('archive_circle', { p_circle: circleId, p_archive: false }), { success: `استُعيدت ${what} من الأرشيف` })}>
          استعادة من الأرشيف
        </button>
      ) : (
        <button type="button" className={btnGhost} disabled={busy || !ready}
          onClick={() => window.confirm(`أرشفة ${what} «${name}»؟ تختفي من القوائم والكشوف والتقارير، ويبقى طلابها وتقدمهم محفوظين، وتستعيدها من الأرشيف متى شئت.`)
            && run(() => rpc('archive_circle', { p_circle: circleId, p_archive: true }), { success: `أُرشفت ${what}` })}>
          أرشفة {what}
        </button>
      )}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
