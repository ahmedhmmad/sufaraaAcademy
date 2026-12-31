'use client';

// D303 (spec/135 ب-4): طلاب في ملف المعلم لم يدخلوا التقرير، حتى يدخلوا في رفع لاحق أو يُزالوا بعد معالجتهم.
import { ConfirmButton } from '@/components/ConfirmButton';
import { rpc } from '@/lib/client-api';

export interface SheetUnsavedData {
  can_dismiss: boolean;
  rows: { id: string; row: number | null; name: string; reason: string; file_name: string }[];
}

export function SheetUnsaved({ reportId, data }: { reportId: string; data: SheetUnsavedData }) {
  return (
    <div className="space-y-2 rounded-2xl border border-bad-bd bg-bad-bg p-5 text-sm">
      <p className="font-extrabold text-bad-fg">في ملف المعلم ولم يُحفظوا في التقرير ({data.rows.length})</p>
      <p className="text-ink-muted">يختفي الاسم عند حفظه في رفع لاحق للملف. ومن عولج يدوياً، أو ليس من طلاب الحلقة، يُزال من القائمة.</p>
      <ul className="divide-y divide-line">
        {data.rows.map((x) => (
          <li key={x.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span>
              <b className="text-navy">{x.name}</b>
              {x.row ? <span className="text-ink-muted"> (الصف {x.row}{x.file_name ? ` في «${x.file_name}»` : ''})</span> : null}: <span className="text-bad-fg">{x.reason}</span>
            </span>
            {data.can_dismiss ? (
              <ConfirmButton label="إزالة من القائمة" confirmLabel="تأكيد الإزالة" tone="ghost" action={() => rpc('dismiss_sheet_unsaved', { p_report: reportId, p_id: x.id })} />
            ) : null}
          </li>
        ))}
      </ul>
    </div>
  );
}
