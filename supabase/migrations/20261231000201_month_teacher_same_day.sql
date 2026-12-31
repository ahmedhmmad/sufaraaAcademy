-- إصلاح D80: معلم الشهر حين يُسند معلمان أساسيان في اليوم نفسه (إسناد صُحِّح بعد لحظات).
-- كان الترتيب بتاريخ البداية وحده، فيُختار أيهما عند التساوي؛ فظهر في تقرير الحلقة اسم معلم أُسند ثم استُبدل فوراً،
-- وواتسابه وأيام غيابه. الآن عند التساوي: المستمر، ثم الأبعد نهايةً، ثم الأحدث إدخالاً.
create or replace function private.circle_month_main_teacher(p_circle uuid, p_from date, p_to date) returns uuid
language sql stable security definer set search_path = ''
as $$
  select ct.user_id from public.circle_teachers ct
  where ct.circle_id = p_circle and ct.kind = 'main'
    and ct.valid_from <= p_to and (ct.valid_to is null or ct.valid_to >= p_from)
  order by ct.valid_from desc, ct.valid_to desc nulls first, ct.created_at desc, ct.id desc limit 1
$$;
