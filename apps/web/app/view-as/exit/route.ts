// إنهاء معاينة «عرض ك» (spec/118): يغلق الجلسة في القاعدة ويمسح الكوكي ثم يعود إلى صفحة المدير.
import { cookies } from 'next/headers';
import { NextResponse } from 'next/server';
import { createSupabaseServer } from '@/lib/supabase/server';
import { VIEW_AS_COOKIE, VIEW_AS_ROLE_COOKIE } from '@/lib/view-as';

export async function GET() {
  const supabase = await createSupabaseServer({ asSelf: true });
  // غير مدير النظام (كوكي مزروعة) أو جلسة منتهية: لا شيء يُغلق، والكوكي تُمسح في كل حال
  await supabase.rpc('view_as_end');
  const store = await cookies();
  store.delete(VIEW_AS_COOKIE);
  store.delete(VIEW_AS_ROLE_COOKIE);
  // وجهة نسبية: خلف الوكيل يرى Next مضيفاً داخلياً
  return new NextResponse(null, { status: 303, headers: { location: '/', 'cache-control': 'no-store' } });
}
