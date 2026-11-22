'use client';

// خيار «إرسال ملخص لولي الأمر» في لوحة التسجيل (D146، spec/59): مفعّل لمن له رقم، ويحفظ الجهاز آخر اختيار للمعلم.
// بعد كل حفظ أو تعديل لأداء الطالب وهو مختار، يُدرج في الانتظار (أو يتأجل موعده)، فيُرسل بعد المدة المضبوطة.
import { useCallback, useEffect, useState } from 'react';
import { rpc } from '@/lib/client-api';

const KEY = 'sufraa.guardian-wa';

interface Row {
  student_id: string;
  has_phone: boolean;
  status: 'pending' | 'sending' | 'sent' | 'failed' | 'cancelled' | null;
  due_at: string | null;
  sent_at: string | null;
  work_date: string | null;
}

function readDefault(): boolean {
  try {
    return localStorage.getItem(KEY) !== '0';
  } catch {
    return true;
  }
}

export function useGuardianWa(circleId: string) {
  const [enabled, setEnabled] = useState(false);
  const [rows, setRows] = useState<Record<string, Row>>({});
  const [checked, setChecked] = useState<Record<string, boolean>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});

  const refresh = useCallback(async () => {
    const r = await rpc<{ enabled: boolean; students: Row[] }>('guardian_wa_status', { p_circle: circleId });
    if (!r.ok || !r.data) return;
    setEnabled(r.data.enabled);
    setRows(Object.fromEntries(r.data.students.map((s) => [s.student_id, s])));
  }, [circleId]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  const isChecked = (id: string) => checked[id] ?? readDefault();
  const wanted = (id: string) => enabled && !!rows[id]?.has_phone && isChecked(id);

  function setFor(id: string, v: boolean) {
    setChecked((c) => ({ ...c, [id]: v }));
    try {
      localStorage.setItem(KEY, v ? '1' : '0');
    } catch {
      /* التخزين غير متاح: يبقى الاختيار للجلسة */
    }
  }

  async function queue(id: string, date: string) {
    const r = await rpc('queue_guardian_summary', { p_student: id, p_circle: circleId, p_work_date: date });
    setErrors((e) => {
      const rest = { ...e };
      if (r.ok) delete rest[id];
      else rest[id] = r.message;
      return rest;
    });
    await refresh();
  }

  return { enabled, rows, isChecked, wanted, setFor, queue, errors };
}

const time = (iso: string) => new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });

export function GuardianSummaryBox({ studentId, date, gw, disabled }: { studentId: string; date: string; gw: ReturnType<typeof useGuardianWa>; disabled: boolean }) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 30_000);
    return () => clearInterval(t);
  }, []);
  if (!gw.enabled) return null;
  const row = gw.rows[studentId];
  const hasPhone = !!row?.has_phone;
  const minutes = row?.status === 'pending' && row.due_at ? Math.max(1, Math.ceil((new Date(row.due_at).getTime() - now) / 60_000)) : null;
  const line =
    gw.errors[studentId] ??
    (row?.status === 'pending' || row?.status === 'sending'
      ? minutes
        ? `سيُرسل الملخص بعد ${minutes} دقيقة`
        : 'يُرسل الملخص الآن'
      : row?.status === 'sent' && row.sent_at && row.work_date === date
        ? `أُرسل الملخص الساعة ${time(row.sent_at)}`
        : row?.status === 'failed' && row.work_date === date
          ? 'تعذّر إرسال الملخص'
          : null);
  return (
    <div className="mt-4 border-t border-line-soft pt-3">
      <label className={`flex items-center gap-2 text-sm font-bold ${hasPhone ? 'text-navy' : 'text-ink-muted'}`}>
        <input
          type="checkbox"
          className="h-4 w-4 accent-gold"
          checked={hasPhone && gw.isChecked(studentId)}
          disabled={!hasPhone || disabled}
          onChange={(e) => gw.setFor(studentId, e.target.checked)}
        />
        إرسال ملخص لولي الأمر
        {hasPhone ? null : <span className="text-xs font-normal">لا رقم واتساب</span>}
      </label>
      {line ? <p className={`mt-1 text-xs ${gw.errors[studentId] || row?.status === 'failed' ? 'text-bad-fg' : 'text-gold-700'}`}>{line}</p> : null}
    </div>
  );
}
