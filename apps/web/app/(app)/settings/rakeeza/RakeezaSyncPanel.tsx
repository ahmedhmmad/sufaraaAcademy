'use client';

// «مزامنة الآن» (D230 ب، spec/93 §3): لمن يملك sync.rakeeza أو settings.rakeeza، مع خيار «مزامنة كاملة»، ونتيجة التشغيل بأعدادها.
import { useState } from 'react';
import { btnPrimary } from '@/components/ui';
import { useAction } from '@/lib/use-action';
import { api } from './api';
import { COUNT_LABELS } from './labels';

type SyncOut = { ok: boolean; skipped?: string; counts: Record<string, number>; errors: string[] };

export function RakeezaSyncPanel({ ready, running }: { ready: boolean; running: boolean }) {
  const sync = useAction();
  const [full, setFull] = useState(false);
  const [synced, setSynced] = useState<SyncOut | null>(null);

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-4">
        <button
          type="button"
          disabled={sync.busy || !sync.ready || !ready || running}
          className={btnPrimary}
          onClick={() => {
            const what = full ? 'مزامنة كاملة (كل الطلاب، والحضور من أول الشهر الماضي)' : 'المزامنة';
            if (!window.confirm(`تشغيل ${what} الآن؟ تُكتب بيانات الركيزة في سفراء باسمك، وما عُدِّل هنا يبقى ويظهر تعارضاً.`)) return;
            setSynced(null);
            void sync.run(() => api<SyncOut>('/api/v1/settings/rakeeza/sync', 'POST', { full }), { onOk: (d) => setSynced(d) });
          }}
        >
          {sync.busy ? 'جارٍ المزامنة… (قد تستغرق دقائق)' : running ? 'مزامنة تعمل الآن' : 'مزامنة الآن'}
        </button>
        <label className="flex items-center gap-2 text-sm font-bold text-navy">
          <input type="checkbox" className="h-4 w-4 accent-gold" checked={full} onChange={(e) => setFull(e.target.checked)} />
          مزامنة كاملة
          <span className="font-normal text-ink-muted">(كل الطلاب، والحضور من أول الشهر الماضي)</span>
        </label>
      </div>
      {!ready ? <p className="text-sm text-ink-muted">إعداد التكامل غير مكتمل: يكمله المدير (الرابط والمفتاحان والمركز).</p> : null}
      {sync.error ? <p role="alert" className="text-sm font-bold text-bad-fg">{sync.error}</p> : null}
      {synced ? (
        <div className="space-y-2 rounded-xl border border-line bg-paper p-4 text-sm">
          <p className={`font-bold ${synced.ok ? 'text-ok-fg' : 'text-bad-fg'}`}>{synced.ok ? 'اكتملت المزامنة' : 'لم تكتمل المزامنة'}</p>
          <ul className="grid gap-1 sm:grid-cols-2">
            {Object.entries(synced.counts).map(([k, v]) => (
              <li key={k}>
                <span className="text-gold-700">{COUNT_LABELS[k] ?? k} : </span>
                <span className="font-bold text-navy">{v}</span>
              </li>
            ))}
          </ul>
          {synced.errors.length ? (
            <ul className="list-inside list-disc text-bad-fg">
              {synced.errors.slice(0, 30).map((e, i) => (
                <li key={i}>{e}</li>
              ))}
            </ul>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
