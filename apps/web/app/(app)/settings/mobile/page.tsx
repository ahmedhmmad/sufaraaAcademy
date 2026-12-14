import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { requireSession } from '@/lib/server/session';
import { can } from '@/lib/me';
import { ListHeader } from '@/components/ListKit';
import { Notice, btnPrimary } from '@/components/ui';

type Stats = {version:string; active:number; pending:number; unconfirmed?:number; registered:number; metrics:Record<string,number>|null};
async function save(form:FormData){
  'use server';
  const {supabase,me}=await requireSession();
  if(!can(me,'settings.manage')) throw new Error('غير مصرح');
  const text=(key:string)=>String(form.get(key)??'').trim();
  const {error}=await supabase.rpc('set_mobile_policy',{
    p_latest:text('latest'),p_minimum:text('minimum'),p_notes:text('notes'),
    p_notice:text('notice'),p_available:form.has('available'),p_maintenance:form.has('maintenance'),
  });
  revalidatePath('/settings/mobile');
  redirect('/settings/mobile?result='+(error?'error':'saved'));
}
export default async function MobilePage({searchParams}:{searchParams:Promise<{result?:string}>}){
 const {supabase,me}=await requireSession();
 if(!can(me,'settings.manage'))return <Notice kind="error">غير مصرح بإدارة التطبيق.</Notice>;
 const [policy,health,query]=await Promise.all([supabase.rpc('mobile_policy'),supabase.rpc('mobile_health'),searchParams]);
 if(policy.error||health.error)return <Notice kind="error">تعذّر تحميل إعدادات الجوال. تحقّق من تحديث قاعدة البيانات والصلاحيات.</Notice>;
 const p=policy.data;
 const input='block w-full rounded-lg border p-2 mt-1';
 return <main className="space-y-5" dir="rtl">
 <ListHeader title="صحة تطبيق الجوال" subtitle="أجهزة أندرويد النشطة خلال سبعة أيام ومتوسط زمن العمليات المبلّغ عنها بالمللي ثانية" />
 <div className="grid gap-4 md:grid-cols-2">
 {(health.data as Stats[]).map(row=>{
  const m=row.metrics??{};
  const avg=(k:string)=>{const n=m[k+'_n']??0;return n?Math.round((m[k+'_ms']??0)/n)+' ('+n+')':'—';};
  return <section className="space-y-2 rounded-xl border bg-white p-5" key={row.version}>
   <h2 className="text-lg font-bold">الإصدار <bdi>{row.version}</bdi></h2>
   <p>الأجهزة النشطة {row.active??0} · برمز إشعارات {row.registered??0} · معلّقة حسب آخر بلاغ {row.pending??0}</p>
   {!!row.unconfirmed && <p className="rounded-lg bg-amber-50 p-2 text-sm text-amber-950">بلاغات سابقة عن {row.unconfirmed} من العمليات. جرت مزامنة بعدها ولم يصل عدد محدّث من الجهاز. تحقّق من شاشة المزامنة قبل إعادة أي تسجيل.</p>}
   <p>حتى إطار الرئيسية {avg('boot')} · فتح الحلقة {avg('circle')} · تأكيد الحفظ {avg('save')}</p>
   <p>أخطاء الشبكة {m.network??0} · المزامنة {m.sync_error??0} · رفض {(m.rejected??0)+(m.invalid??0)} · تعارض {m.conflict??0}</p>
   <p>إشعارات قبلها Firebase {m.fcm_sent??0} · إعادة محاولة {m.fcm_retry??0} · رمز منتهي {m.fcm_unregistered??0}</p>
   <p>أخطاء الواجهة {m.framework??0} · أخطاء غير معالجة {m.uncaught??0} · تعذّر تسجيل الإشعارات {m.push_error??0}</p>
  </section>;
 })}
 {!health.data?.length && <p>لا توجد بيانات خلال الفترة المختارة.</p>}
 </div>
 <p>عدد القياسات بين قوسين. الشرطة تعني عدم وصول قياسات. قبول Firebase للإشعار لا يثبت استلامه على الهاتف.</p>
 <form action={save} className="space-y-4 rounded-xl border bg-white p-5">
 <h2 className="text-lg font-bold">تحديث التطبيق والصيانة</h2>
 {query.result==='saved'&&<p role="status">حُفظت الإعدادات.</p>}
 {query.result==='error'&&<Notice kind="error">تعذّر الحفظ. راجع ترتيب الإصدارين وأكّد توفر النسخة في المتجر.</Notice>}
 <p>من يستخدم إصدارًا أقدم من الحد الأدنى يلزمه التحديث. يظهر التحديث اختياريًا لباقي الإصدارات الأقدم من الأحدث. أدخل 0.0.0 لتعطيل الحد الأدنى.</p>
 <div className="grid gap-4 md:grid-cols-2">
 <label>أحدث إصدار متاح<input className={input} name="latest" dir="ltr" required defaultValue={p?.latest_app_version??process.env.MIN_APP_VERSION??'0.0.0'}/></label>
 <label>الحد الأدنى<input className={input} name="minimum" dir="ltr" required defaultValue={p?.min_app_version??process.env.MIN_APP_VERSION??'0.0.0'}/></label>
 </div>
 <label className="block">تفاصيل التحديث<textarea className={input} name="notes" maxLength={500} defaultValue={p?.release_notes}/></label>
 <label className="block"><input type="checkbox" name="available"/> تحققت من إتاحة الإصدار في Google Play لجميع المستخدمين المستهدفين</label>
 <label className="block"><input type="checkbox" name="maintenance" defaultChecked={p?.maintenance}/> تفعيل الصيانة لجميع الحسابات</label>
 <label className="block">رسالة الصيانة<input className={input} name="notice" maxLength={300} defaultValue={p?.maintenance_message}/></label>
 <button className={btnPrimary}>حفظ إعدادات الجوال</button>
 </form></main>;
}