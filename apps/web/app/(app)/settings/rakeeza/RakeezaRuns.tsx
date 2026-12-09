// سجل تشغيلات مزامنة الركيزة (D231): الوقت، ومن شغّله، والحالة، والأعداد، والأخطاء.
import { Badge, Empty } from '@/components/ui';
import { COUNT_LABELS, PART_LABELS, PARTS, type SyncParts } from './labels';

export interface Run {
  id: string;
  trigger: 'manual' | 'timer';
  started_at: string;
  finished_at: string | null;
  status: 'running' | 'ok' | 'failed';
  counts: Record<string, number>;
  errors: string[];
  started_by: string | null;
  /** spec/110: أجزاء التشغيل (null للتشغيلات الأقدم = الكل) */
  parts?: Partial<SyncParts> | null;
}

function partsText(p: Run['parts']): string {
  if (!p || PARTS.every((k) => p[k] !== false)) return '';
  return ` · ${PARTS.filter((k) => p[k] !== false).map((k) => PART_LABELS[k]).join('، ')}`;
}

const fmt = (iso: string) => new Date(iso).toLocaleString('ar-EG-u-nu-latn', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' });
const STATUS = { running: { label: 'يعمل', tone: 'info' }, ok: { label: 'اكتمل', tone: 'green' }, failed: { label: 'لم يكتمل', tone: 'red' } } as const;

export function RakeezaRuns({ runs }: { runs: Run[] }) {
  if (!runs.length) return <Empty>لم تُشغَّل المزامنة بعد.</Empty>;
  return (
    <ul className="space-y-2">
      {runs.map((r) => (
        <li key={r.id} className="rounded-xl border border-line bg-white p-4 text-sm">
          <details>
            <summary className="flex cursor-pointer flex-wrap items-center gap-2">
              <span className="font-bold text-navy">{fmt(r.started_at)}</span>
              <Badge tone={STATUS[r.status].tone}>{STATUS[r.status].label}</Badge>
              <span className="text-xs text-ink-muted">
                {r.trigger === 'timer' ? 'مجدول' : `يدوي${r.started_by ? `: ${r.started_by}` : ''}`}
                {r.finished_at ? ` · ${Math.max(1, Math.round((Date.parse(r.finished_at) - Date.parse(r.started_at)) / 1000))} ث` : ''}
                {` · طلاب ${r.counts.students ?? 0} · حضور ${r.counts.attendance_written ?? 0}`}
                {partsText(r.parts)}
                {r.errors.length ? ` · أخطاء ${r.errors.length}` : ''}
              </span>
            </summary>
            <ul className="mt-3 grid gap-1 sm:grid-cols-2">
              {Object.entries(r.counts).map(([k, v]) => (
                <li key={k}>
                  <span className="text-gold-700">{COUNT_LABELS[k] ?? k} : </span>
                  <span className="font-bold text-navy">{v}</span>
                </li>
              ))}
            </ul>
            {r.errors.length ? (
              <ul className="mt-2 list-inside list-disc text-bad-fg">
                {r.errors.map((e, i) => (
                  <li key={i}>{e}</li>
                ))}
              </ul>
            ) : null}
          </details>
        </li>
      ))}
    </ul>
  );
}
