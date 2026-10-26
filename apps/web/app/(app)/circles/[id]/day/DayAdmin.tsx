'use client';

import type { FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

interface Closure {
  id: string;
  circle_id: string | null;
  reason: string;
}

/** أدوات الإدارة لليوم: إغلاق/فتح سجلات يوم (غير إلزامي)، وتسجيل عدم انعقاد الحلقة. للصلاحيات الإدارية فقط. */
export function DayAdmin({ centerId, circleId, date, closures }: { centerId: string; circleId: string; date: string; closures: Closure[] }) {
  const close = useAction();
  const reopen = useAction();
  const cancel = useAction();

  async function onClose(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const scope = String(f.get('scope'));
    await close.run(() => rpc('close_day', { p_center: centerId, p_work_date: date, p_reason: String(f.get('reason')), p_circle: scope === 'circle' ? circleId : null }));
  }
  async function onReopen(e: FormEvent<HTMLFormElement>, id: string) {
    e.preventDefault();
    await reopen.run(() => rpc('reopen_day', { p_closure: id, p_reason: String(new FormData(e.currentTarget).get('reason')) }));
  }
  async function onCancel(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    await cancel.run(() => rpc('cancel_circle_day', { p_circle: circleId, p_work_date: date, p_reason: String(new FormData(e.currentTarget).get('reason')) }));
  }

  return (
    <Card title="إدارة اليوم (للإدارة)">
      <div className="space-y-5 text-sm">
        <div>
          <h3 className="mb-2 font-medium text-slate-800">إغلاق سجلات اليوم</h3>
          {closures.length ? (
            <div className="space-y-2">
              {closures.map((c) => (
                <form key={c.id} method="post" onSubmit={(e) => onReopen(e, c.id)} className="flex flex-wrap items-end gap-2">
                  <span className="text-slate-700">
                    مغلق ({c.circle_id ? 'هذه الحلقة' : 'كل حلقات المركز'}): {c.reason}
                  </span>
                  <Field label="سبب الفتح" htmlFor={`ro-${c.id}`}>
                    <input id={`ro-${c.id}`} name="reason" required minLength={3} className={`${inputCls} w-56`} />
                  </Field>
                  <button type="submit" className={btnGhost} disabled={reopen.busy || !reopen.ready}>
                    فتح اليوم
                  </button>
                </form>
              ))}
              {reopen.error ? <Notice kind="error">{reopen.error}</Notice> : null}
            </div>
          ) : (
            <form method="post" onSubmit={onClose} className="flex flex-wrap items-end gap-2">
              <Field label="النطاق" htmlFor="cl-scope">
                <select id="cl-scope" name="scope" defaultValue="circle" className={inputCls}>
                  <option value="circle">هذه الحلقة</option>
                  <option value="center">كل حلقات المركز</option>
                </select>
              </Field>
              <Field label="سبب الإغلاق" htmlFor="cl-reason">
                <input id="cl-reason" name="reason" required minLength={3} maxLength={500} className={`${inputCls} w-64`} />
              </Field>
              <button type="submit" className={btnPrimary} disabled={close.busy || !close.ready}>
                إغلاق اليوم
              </button>
              {close.error ? <Notice kind="error">{close.error}</Notice> : null}
            </form>
          )}
          <p className="mt-1 text-xs text-slate-500">لا إغلاق يومي إلزامي. بعد الإغلاق لا يعدّل اليوم إلا من يملك صلاحية تصحيح الأيام المغلقة.</p>
        </div>
        <div>
          <h3 className="mb-2 font-medium text-slate-800">حلقة لم تنعقد في هذا اليوم</h3>
          <form method="post" onSubmit={onCancel} className="flex flex-wrap items-end gap-2">
            <Field label="السبب" htmlFor="cc-reason">
              <input id="cc-reason" name="reason" required minLength={3} maxLength={300} className={`${inputCls} w-64`} />
            </Field>
            <button type="submit" className={btnGhost} disabled={cancel.busy || !cancel.ready}>
              تسجيل عدم الانعقاد
            </button>
            {cancel.error ? <Notice kind="error">{cancel.error}</Notice> : null}
          </form>
          <p className="mt-1 text-xs text-slate-500">عدم انعقاد الحلقة لا يُحتسب غياباً للمعلم.</p>
        </div>
      </div>
    </Card>
  );
}
