'use client';

import { useActionState, useEffect, useState } from 'react';
import { btnPrimary, Card, Empty, inputCls } from '@/components/ui';
import { scheduleAction } from '../actions';
import { EditSessionTime, type EditableTime } from '../EditSessionTime';
import type { MeetingProvider } from '@/lib/learning-meeting-provider';

export type GroupScheduleData = {
  circles: { id: string; name: string; center: string }[];
  teachers: { id: string; name: string }[];
  slots: (EditableTime & { teacher: string; provider: MeetingProvider; capacity: number; booked: number; has_link: boolean; meeting_state: string })[];
};

export function ManageGroupSchedule({ circle, data }: { circle: string; data: GroupScheduleData }) {
  const [zone, setZone] = useState('Africa/Cairo');
  const [result, submit, pending] = useActionState(scheduleAction, { ok: false, text: '' });
  useEffect(() => { setZone(Intl.DateTimeFormat().resolvedOptions().timeZone || 'Africa/Cairo'); }, []);
  const formatter = new Intl.DateTimeFormat('ar', { timeZone: zone, dateStyle: 'medium', timeStyle: 'short' });
  return (
    <div className="space-y-4">
      <Card title="إضافة وقت مؤكد مع المعلم">
        {data.teachers.length ? (
          <form action={submit} className="space-y-3">
            <input type="hidden" name="operation" value="admin_publish" />
            <input type="hidden" name="circle" value={circle} />
            <div className="grid gap-3 sm:grid-cols-2">
              <label className="text-sm font-bold">المعلم
                <select className={inputCls} name="teacher" required>{data.teachers.map((teacher) => <option key={teacher.id} value={teacher.id}>{teacher.name}</option>)}</select>
              </label>
              <label className="text-sm font-bold">المنطقة الزمنية
                <select className={inputCls} name="timezone" value={zone} onChange={(event) => setZone(event.target.value)}>
                  {[...new Set([zone,'Africa/Cairo','Asia/Gaza','Asia/Riyadh','UTC'])].map((item) => <option key={item} value={item}>{item}</option>)}
                </select>
              </label>
              <label className="text-sm font-bold">بداية الحصة<input className={inputCls} name="local" type="datetime-local" required /></label>
              <label className="text-sm font-bold">المدة بالدقائق<input className={inputCls} name="minutes" type="number" min={15} max={240} defaultValue={60} required /></label>
              <label className="text-sm font-bold">المقاعد المتاحة<input className={inputCls} name="capacity" type="number" min={1} max={40} required /></label>
              <label className="text-sm font-bold">عدد الأسابيع<input className={inputCls} name="weeks" type="number" min={1} max={12} defaultValue={1} required /></label>
            </div>
            <button type="submit" className={btnPrimary} disabled={pending}>{pending ? 'جارٍ الحفظ…' : 'حفظ الوقت'}</button>
            {result.text && <p role="status" className={result.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{result.text}</p>}
          </form>
        ) : <Empty>يتطلب تحديد الأوقات وجود معلم مكلّف بالمجموعة.</Empty>}
      </Card>
      <Card title="المواعيد القادمة">
        {data.slots.length ? <ul className="space-y-4">
          {data.slots.map((slot) => (
            <li key={slot.id} className="space-y-2 border-t border-line pt-3">
              <p className="text-sm font-bold text-navy" suppressHydrationWarning>{formatter.formatRange(new Date(slot.start),new Date(slot.end))}</p>
              <p className="text-sm text-ink-muted">{slot.teacher} · {slot.booked} من {slot.capacity} محجوز</p>
              {!slot.has_link && slot.provider !== 'teams' && slot.meeting_state === 'pending'
                ? <EditSessionTime key={slot.start + slot.end + zone} slot={slot} timezone={zone} />
                : <p className="text-sm text-ink-muted">بدأ تجهيز رابط هذا الموعد.</p>}
            </li>
          ))}
        </ul> : <Empty>لا توجد مواعيد قادمة لهذه المجموعة.</Empty>}
      </Card>
    </div>
  );
}
