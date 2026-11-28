'use client';

import { useActionState, useEffect, useState, type ReactNode } from 'react';
import { useRouter } from 'next/navigation';
import { buttonClass, inputClass } from '@/components/AuthShell';
import { Card, Empty } from '@/components/ui';
import { scheduleAction } from './actions';
import { EditSessionTime } from './EditSessionTime';
import { meetingProviderName, type MeetingProvider } from '@/lib/learning-meeting-provider';
import { LearningIcon } from '@/components/learning/LearningIcon';

type Slot = { id: string; course: string; start: string; end: string; capacity: number; cancelled: boolean; url: string | null; provider: MeetingProvider; meeting_state: string };
type Teaching = Slot & { has_link: boolean; students: { id: string; name: string }[] };
type Learning = Slot & { student_id: string; student: string; teacher: string; booked: boolean; spots: number; host_linked: boolean; has_link: boolean; before_link: boolean };
export type Schedule = { circles: { id: string; name: string }[]; teaching: Teaching[]; learning: Learning[]; host_linked: boolean; provider: MeetingProvider };
export type WhatsAppPreference = { enabled: boolean; has_phone: boolean };

function ActionForm({ operation, slot, student, children, label, primary = false }: {
  operation: string; slot?: string; student?: string; children?: ReactNode; label: string; primary?: boolean;
}) {
  const [state, action, pending] = useActionState(scheduleAction, { ok: false, text: '' });
  return (
    <form action={action} className="space-y-2">
      <input type="hidden" name="operation" value={operation} />
      {slot && <input type="hidden" name="slot" value={slot} />}
      {student && <input type="hidden" name="student" value={student} />}
      {children}
      <button type="submit" disabled={pending} className={primary ? buttonClass : 'rounded-lg border border-line px-3 py-1.5 text-sm font-bold text-navy hover:bg-navy-50 disabled:opacity-60'}>
        {pending ? 'جارٍ الحفظ…' : label}
      </button>
      {state.text && <p role="status" className={state.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{state.text}</p>}
    </form>
  );
}

export function LearningSchedule({ data, preference, configured }: { data: Schedule; preference: WhatsAppPreference; configured: Record<MeetingProvider, boolean> }) {
  const router = useRouter();
  const [timezone, setTimezone] = useState('');
  useEffect(() => { setTimezone(Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC'); }, []);
  const hasUpcomingBooking = data.learning.some((item) => item.booked && !item.cancelled) || data.teaching.some((item) => !item.cancelled);
  useEffect(() => {
    if (!hasUpcomingBooking) return;
    const refresh = window.setInterval(() => router.refresh(), 30_000);
    return () => window.clearInterval(refresh);
  }, [hasUpcomingBooking, router]);
  const formatter = timezone ? new Intl.DateTimeFormat('ar', { timeZone: timezone, dateStyle: 'medium', timeStyle: 'short' }) : null;
  const date = (slot: Slot) => formatter?.formatRange(new Date(slot.start), new Date(slot.end)) ?? 'جارٍ ضبط توقيت العرض…';

  return (
    <>
      {timezone && <p className="inline-flex w-fit items-center gap-2 rounded-full border border-line bg-white px-3 py-1 text-sm font-bold text-navy">
        <LearningIcon name="globe" size={16} /> توقيت جهازك <bdi className="font-normal text-ink-muted">{timezone}</bdi>
      </p>}
      <details className="rounded-2xl border border-line bg-white px-5 py-3">
        <summary className="cursor-pointer font-extrabold text-navy">رسائل واتساب للتعلّم</summary>
        <div className="pt-3">
          {preference.enabled || (timezone && preference.has_phone) ? (
            <ActionForm operation={preference.enabled ? 'whatsapp_off' : 'whatsapp_on'} label={preference.enabled ? 'إيقاف الرسائل' : 'أوافق على استقبال التأكيد والتذكيرات'}>
              <input type="hidden" name="timezone" value={timezone} />
              <p className="text-sm text-ink-muted">تصل الرسائل إلى رقم الجوال المسجّل في حسابك.</p>
            </ActionForm>
          ) : <p className="text-sm text-ink-muted">تحتاج الرسائل إلى رقم جوال مسجّل في حسابك.</p>}
        </div>
      </details>
      {data.circles.length > 0 && timezone && (
        <Card title="إتاحة أوقات للحجز">
          <p className="mb-3 text-sm text-ink-muted">{configured[data.provider] && data.host_linked
            ? `ينشئ النظام رابط ${meetingProviderName[data.provider]} تلقائيًا بعد أول حجز.`
            : `يمكن نشر الأوقات الآن. تضيف المنصة رابط اللقاء تلقائيًا بعد ربط حسابك بـ${meetingProviderName[data.provider]}.`}</p>
          <ActionForm operation="publish" label="نشر الأوقات" primary>
            <input type="hidden" name="timezone" value={timezone} />
            <div className="grid gap-3 sm:grid-cols-2">
              <label className="text-sm">الدورة أو الحلقة<select name="circle" className={inputClass}>{data.circles.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
              <label className="text-sm">بداية الموعد بتوقيت جهازك<input name="local" type="datetime-local" className={inputClass} required /></label>
              <label className="text-sm">المدة بالدقائق<input name="minutes" type="number" min={15} max={240} defaultValue={60} className={inputClass} required /></label>
              <label className="text-sm">عدد المقاعد، مقعد واحد للقاء الفردي<input name="capacity" type="number" min={1} max={40} defaultValue={1} className={inputClass} required /></label>
              <label className="text-sm">عدد الأسابيع<input name="weeks" type="number" min={1} max={12} defaultValue={1} className={inputClass} required /></label>
            </div>
          </ActionForm>
        </Card>
      )}
      {data.teaching.length > 0 && (
        <section className="space-y-3" aria-label="الأوقات التي أتاحها المعلم">
          <h2 className="text-lg font-bold text-navy">الأوقات التي أتحْتها</h2>
          {data.teaching.map((item) => (
            <Card key={item.id} title={item.course}>
              <p className="text-sm">{date(item)} · {item.students.length} من {item.capacity} محجوز</p>
              {item.cancelled ? <p className="text-sm text-ink-muted">الموعد ملغى</p> : (
                <div className="mt-3 space-y-3">
                  {item.url && <a href={item.url} target="_blank" rel="noreferrer" className="text-sm font-bold text-navy underline">فتح {meetingProviderName[item.provider]}</a>}
                  {!item.has_link && <p className="text-sm text-ink-muted">{item.meeting_state === 'review' ? 'رابط اللقاء يحتاج مراجعة الإدارة.' : item.students.length ? 'رابط اللقاء قيد التجهيز.' : 'يتجهز رابط اللقاء بعد أول حجز.'}</p>}
                  {timezone && !item.has_link && item.meeting_state === 'pending' && item.provider !== 'teams'
                    && new Date(item.start).getTime() > Date.now() && <EditSessionTime key={item.start + item.end} slot={item} timezone={timezone} />}
                  {item.students.map((student) => (
                    <div key={student.id} className="flex flex-wrap items-start gap-3 border-t border-line pt-2">
                      <span className="text-sm">{student.name}</span>
                      <ActionForm operation="remind" slot={item.id} student={student.id} label="إرسال تذكير يدوي" />
                    </div>
                  ))}
                  <ActionForm operation="cancel_slot" slot={item.id} label="إلغاء الموعد" />
                </div>
              )}
            </Card>
          ))}
        </section>
      )}
      <section className="space-y-3" aria-label="حجوزات الطالب">
        <h2 className="text-lg font-bold text-navy">الحجوزات والأوقات المتاحة</h2>
        {data.learning.length === 0 && <Empty>تظهر هنا مواعيد المعلمين المنشورة للدورات التي لديك فيها اشتراك نشط.</Empty>}
        {data.learning.map((item) => (
            <article key={`${item.id}-${item.student_id}`} className="grid items-start gap-4 rounded-2xl border border-line bg-white p-5 sm:grid-cols-[minmax(0,1fr)_minmax(12rem,0.75fr)]">
              <div className="flex min-w-0 items-start gap-3">
                <span className="grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-navy-50 text-navy"><LearningIcon name="calendar" /></span>
                <div className="min-w-0">
                  <h3 className="font-extrabold text-navy">{item.course}</h3>
                  <p className="font-bold text-navy">{date(item)}</p>
                  <p className="text-sm text-ink-muted">{item.teacher} · {item.student} · {item.capacity === 1 ? 'لقاء فردي' : 'لقاء جماعي'}</p>
                </div>
              </div>
              <div className="min-w-0">
                {item.cancelled ? <p className="text-sm text-ink-muted">الموعد ملغى</p> : item.booked ? (
                  <div className="space-y-2">
                    {item.url ? (
                      <a href={item.url} target="_blank" rel="noreferrer" className="inline-flex min-h-11 items-center gap-2 rounded-xl bg-gold px-4 text-sm font-extrabold text-navy-900">
                        <LearningIcon name="video" size={18} />الانضمام عبر {meetingProviderName[item.provider]}
                      </a>
                    ) : <p className="rounded-xl bg-gold-soft p-3 text-sm text-navy">{item.meeting_state === 'review' ? 'الحجز مؤكد. تراجع الإدارة رابط اللقاء.'
                      : item.before_link && !item.has_link ? 'الحجز مؤكد. يُضاف رابط اللقاء تلقائيًا بعد ربط حساب المعلم، ويظهر هنا قبل الحصة بـ15 دقيقة.'
                      : 'الحجز مؤكد. يظهر رابط الانضمام قبل الحصة بـ15 دقيقة بعد تجهيزه.'}</p>}
                    <ActionForm operation="cancel_booking" slot={item.id} student={item.student_id} label="إلغاء الحجز" />
                  </div>
                ) : item.before_link || (configured[item.provider] && item.host_linked)
                  ? <ActionForm operation="book" slot={item.id} student={item.student_id} label={`حجز موعد · ${item.spots} متاح`}>
                    {item.before_link && !item.has_link && <p className="text-sm text-ink-muted">يُضاف رابط اللقاء تلقائيًا بعد ربط حساب المعلم.</p>}
                  </ActionForm>
                  : <p className="text-sm text-ink-muted">يُفتح الحجز بعد اكتمال ربط المعلم بـ{meetingProviderName[item.provider]}.</p>}
              </div>
            </article>
        ))}
      </section>
    </>
  );
}
