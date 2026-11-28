'use client';

import { useActionState, useState } from 'react';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { saveMeetingSettings } from './actions';
import { meetingProviderName, type MeetingProvider } from '@/lib/learning-meeting-provider';

export type ActiveProvider = Exclude<MeetingProvider, 'teams'>;
export type TeacherHost = { id: string; name: string; google_meet: string | null; zoom: string | null };

export function ProviderForm({ current }: { current: ActiveProvider }) {
  const [result, action, pending] = useActionState(saveMeetingSettings, { ok: false, message: '' });
  return (
    <form action={action} className="space-y-3">
      <input type="hidden" name="operation" value="default" />
      <label className="block text-sm font-bold">المزوّد للمواعيد الجديدة
        <select name="provider" defaultValue={current} className={inputClass}>
          <option value="google_meet">Google Meet</option>
          <option value="zoom">Zoom</option>
        </select>
      </label>
      <button type="submit" className={buttonClass} disabled={pending}>{pending ? 'جارٍ الحفظ…' : 'حفظ المزوّد'}</button>
      {result.message && <p role="status" className={result.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{result.message}</p>}
    </form>
  );
}

export function HostForm({ teachers, current }: { teachers: TeacherHost[]; current: ActiveProvider }) {
  const [teacher, setTeacher] = useState(teachers[0]?.id ?? '');
  const [provider, setProvider] = useState<ActiveProvider>(current);
  const [result, action, pending] = useActionState(saveMeetingSettings, { ok: false, message: '' });
  return (
    <form action={action} className="space-y-3">
      <label className="block text-sm font-bold">خدمة حساب المضيف
        <select name="provider" value={provider} className={inputClass} onChange={(event) => setProvider(event.target.value as ActiveProvider)}>
          <option value="google_meet">Google Meet</option>
          <option value="zoom">Zoom</option>
        </select>
      </label>
      <label className="block text-sm font-bold">المعلم
        <select name="teacher" value={teacher} className={inputClass} onChange={(event) => setTeacher(event.target.value)}>
          {teachers.map((item) => <option key={item.id} value={item.id}>{item.name}{item[provider] ? ' · مرتبط' : ''}</option>)}
        </select>
      </label>
      <label className="block text-sm font-bold">بريد المضيف في {meetingProviderName[provider]}
        <input key={`${teacher}-${provider}`} name="host" type="email" dir="ltr" className={inputClass} maxLength={254} required
          defaultValue={teachers.find((item) => item.id === teacher)?.[provider] ?? ''} />
      </label>
      <button type="submit" className={buttonClass} disabled={pending}>{pending ? 'جارٍ الحفظ…' : 'حفظ ربط المعلم'}</button>
      {result.message && <p role="status" className={result.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{result.message}</p>}
    </form>
  );
}
