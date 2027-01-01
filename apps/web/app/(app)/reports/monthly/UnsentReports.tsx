'use client';

import Link from 'next/link';
import { useState } from 'react';
import { cell, DataTable } from '@/components/ListKit';
import { Badge, btnGhost, btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { remindText, STATE_LABEL, type RemindResult, type ReportStatus } from '@/lib/month-reports';
import { useAction } from '@/lib/use-action';

const shortDay = (at: string) => new Date(at).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long' });

/** من لم يُرسل تقريره (spec/141): تذكير داخل النظام، أو معه رسالة واتساب، لمن اختير أو للكل. */
export function UnsentReports({ month, rows, course }: { month: string; rows: ReportStatus[]; course: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [picked, setPicked] = useState<Set<string>>(() => new Set());
  const [confirm, setConfirm] = useState<boolean | null>(null);
  const [out, setOut] = useState<{ ok: boolean; text: string } | null>(null);
  const mine = rows.filter((r) => r.can_manage && r.month_ended);
  const ids = mine.filter((r) => picked.has(r.circle_id)).map((r) => r.circle_id);
  const toggle = (id: string) => setPicked((s) => { const n = new Set(s); if (!n.delete(id)) n.add(id); return n; });
  const send = (whatsapp: boolean) => {
    setConfirm(null);
    setOut(null);
    return run(() => rpc<RemindResult>('remind_monthly_reports', { p_period: month, p_circles: ids, p_whatsapp: whatsapp }), {
      onOk: (r) => { setOut(remindText(r, whatsapp)); setPicked(new Set()); },
    });
  };
  const all = mine.length > 0 && ids.length === mine.length;
  return (
    <div className="space-y-3">
      {mine.length ? (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" className={btnGhost} disabled={!ready} onClick={() => setPicked(all ? new Set() : new Set(mine.map((r) => r.circle_id)))}>
            {all ? 'إلغاء التحديد' : `تحديد الكل (${mine.length})`}
          </button>
          <button type="button" className={btnPrimary} disabled={busy || !ready || !ids.length} onClick={() => send(false)}>تذكير داخل النظام</button>
          <button type="button" className={btnPrimary} disabled={busy || !ready || !ids.length} onClick={() => setConfirm(true)}>تذكير بالواتساب</button>
          <span className="text-sm text-ink-muted">المحدَّد: {ids.length}</span>
        </div>
      ) : null}
      {confirm ? (
        <div role="alertdialog" aria-label="تأكيد رسائل الواتساب" className="space-y-3 rounded-2xl border border-gold bg-gold-soft p-4 text-sm text-navy">
          <p className="font-bold">تُرسل رسالة واتساب من رقم الأكاديمية، ومعها إشعار داخل النظام، إلى معلم كل {course ? 'دورة محدَّدة' : 'حلقة محدَّدة'} (العدد: {ids.length}).</p>
          <p>نصها: «تذكير: تقرير الشهر لم يُرسل بعد للاعتماد»، باسم {course ? 'الدورة' : 'الحلقة'} ورابط تقريرها.</p>
          <div className="flex gap-2">
            <button type="button" className={btnPrimary} disabled={busy} onClick={() => send(true)}>إرسال</button>
            <button type="button" className={btnGhost} onClick={() => setConfirm(null)}>إلغاء</button>
          </div>
        </div>
      ) : null}
      {out ? <Notice kind={out.ok ? 'success' : 'info'}>{out.text}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
      <DataTable head={[mine.length ? 'تحديد' : '', course ? 'الدورة' : 'الحلقة', 'المركز', 'المعلم', 'الحال', 'آخر تذكير']} minWidth="42rem">
        {rows.map((r) => (
          <tr key={r.circle_id} className="hover:bg-paper">
            <td className={cell}>
              {r.can_manage && r.month_ended ? (
                <input type="checkbox" className="h-5 w-5 accent-gold" aria-label={`تحديد ${r.circle}`} disabled={!ready} checked={picked.has(r.circle_id)} onChange={() => toggle(r.circle_id)} />
              ) : null}
            </td>
            <td className={cell}>
              <Link prefetch={false} href={r.report_id ? `/reports/monthly/${r.report_id}` : `/circles/${r.circle_id}`} className="font-bold text-navy hover:underline">{r.circle}</Link>
            </td>
            <td className={cell}>{r.center}</td>
            <td className={cell}>{r.teacher ?? 'بلا معلم'}</td>
            <td className={cell}><Badge tone={STATE_LABEL[r.state].tone}>{STATE_LABEL[r.state].label}</Badge></td>
            <td className={`${cell} text-ink-muted`}>{r.reminded_at ? `${shortDay(r.reminded_at)}${r.reminded_whatsapp ? ' · واتساب' : ''}` : '—'}</td>
          </tr>
        ))}
      </DataTable>
    </div>
  );
}
