import { NextResponse } from 'next/server';
import { FINANCE_CURRENCIES } from '@/lib/finance-workflows';
import { createAdminClient } from '@/lib/server/admin-client';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';
import type { FinanceData } from '@/lib/finance-workflows';

export async function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const date = searchParams.get('date') ?? '';
  const center = searchParams.get('center') ?? '';
  if ((center !== 'academy' && !UUID_RE.test(center)) || !/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(Date.parse(date)) ||
      new Date(date).toISOString().slice(0, 10) !== date) {
    return NextResponse.json({ message: 'تحقق من المركز وتاريخ التوريد' }, { status: 400 });
  }
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ message: 'سجّل الدخول أولاً' }, { status: 401 });
  const { data } = await supabase.rpc('finance_workflows', { p_tab: 'permissions' });
  const finance = data as FinanceData | null;
  const scope = center === 'academy' ? finance?.academy : finance?.centers.find((c) => c.id === center);
  if (!scope?.can_record) return NextResponse.json({ message: 'لا تملك صلاحية تسجيل إيراد لهذه الجهة' }, { status: 403 });
  if (date > scope.today) return NextResponse.json({ message: 'تاريخ التوريد في المستقبل' }, { status: 400 });

  const quotes = FINANCE_CURRENCIES.filter((currency) => currency !== 'USD');
  const params = new URLSearchParams({ base: 'USD', quotes: quotes.join(','), date, expand: 'providers' });
  try {
    const response = await fetch(`https://api.frankfurter.dev/v2/rates?${params}`, {
      cache: 'no-store', signal: AbortSignal.timeout(7000),
    });
    if (!response.ok) throw new Error(String(response.status));
    const observations = await response.json() as { date: string; base: string; quote: string; rate: number }[];
    const rates: Record<string, string> = { USD: '1' };
    for (const currency of quotes) {
      const observation = observations.find((o) => o.base === 'USD' && o.quote === currency && o.date === date);
      if (observation && Number.isFinite(observation.rate) && observation.rate > 0) rates[currency] = String(observation.rate);
    }
    const missing = quotes.filter((currency) => !rates[currency]);
    if (missing.length) {
      return NextResponse.json({ message: `المصدر لم ينشر أسعار يوم التوريد للعملات التالية: ${missing.join('، ')}` }, { status: 422 });
    }
    const { data: quote, error } = await createAdminClient().from('finance_fx_quotes')
      .insert({ rate_date: date, rates, observations }).select('id').single();
    if (error) return NextResponse.json({ message: 'تعذّر حفظ أسعار يوم التوريد' }, { status: 500 });
    return NextResponse.json({ id: quote.id, date, rates });
  } catch {
    return NextResponse.json({ message: 'تعذّر الوصول إلى مصدر أسعار الصرف لهذا التاريخ' }, { status: 502 });
  }
}
