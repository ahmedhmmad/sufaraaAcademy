-- D171 (spec/70، بطلب المالك 2026-11-25، مؤقت لتسهيل بدء العمل): مفتاح «فتح الحلقات بلا جدول» للأكاديمية كلها.
-- ما دام مفعَّلاً تقبل كل حلقة نشطة مُسنَدة إقرارَ المعلم وحضورَ الطلاب والرصدَ في أي يوم ضمن نافذة المركز، بجدول أو بدونه.
-- الإلغاء واليوم المغلق وD54 والصلاحيات كما هي. والغياب المشتق للمعلم (D38: teacher_due_circles، list_teacher_attendance) على الجدول الحقيقي.
-- والتقارير: يوم الانعقاد = يوم في الجدول، أو يوم سُجّل فيه حضور أو رصد للحلقة (بقرار المالك).
--
-- الدوال تُعدَّل من تعريفها الحالي في القاعدة (pg_get_functiondef) باستبدال شرط الجدول وحده، فلا تُنسخ أجسامها الطويلة يدوياً؛
-- وكل استبدال يُتحقق من عدد مواضعه، فإن تغيّر نص دالة في هجرة لاحقة فشلت هذه الهجرة بدل أن تتخطاه بصمت.
-- CREATE OR REPLACE يبقي المالك والامتيازات.

insert into public.app_settings (key, value) values ('circles_open', '{"open": true}') on conflict (key) do nothing;

create function private.circles_open() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select (value ->> 'open')::boolean from public.app_settings where key = 'circles_open'), false)
$$;

-- الحلقة مفتوحة للرصد في اليوم: المفتاح مفعَّل، أو لها حصة في جدولها ذلك اليوم (الشرط السابق نفسه)
create function private.circle_open_on(p_circle uuid, p_date date) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.circles_open()
      or exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle and sl.weekday = extract(isodow from p_date)::smallint
                 and sl.valid_from <= p_date and (sl.valid_to is null or sl.valid_to >= p_date))
$$;

-- يوم انعقاد في التقارير: في الجدول، أو سُجّل فيه حضور طالب أو رصد غير ملغى للحلقة
create function private.circle_met_on(p_circle uuid, p_date date) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle and sl.weekday = extract(isodow from p_date)::smallint
                 and sl.valid_from <= p_date and (sl.valid_to is null or sl.valid_to >= p_date))
      or exists (select 1 from public.student_attendance sa where sa.circle_id = p_circle and sa.work_date = p_date)
      or exists (select 1 from public.student_work w where w.circle_id = p_circle and w.work_date = p_date and w.voided_at is null)
$$;

-- حلقات المعلم المفتوحة له في اليوم: كـ teacher_due_circles (الإسناد والعضوية والإلغاء) مع circle_open_on بدل شرط الجدول
create function private.teacher_open_circles(p_user uuid, p_date date)
returns table (circle_id uuid, center_id uuid)
language sql stable security definer set search_path = '' as $$
  select c.id, c.center_id
  from public.circle_teachers ct
  join public.circles c on c.id = ct.circle_id and c.active
  join public.center_memberships m on m.user_id = ct.user_id and m.center_id = c.center_id and m.role = 'teacher' and m.active
  where ct.user_id = p_user
    and ct.valid_from <= p_date and (ct.valid_to is null or ct.valid_to >= p_date)
    and private.circle_open_on(c.id, p_date)
    and not exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = p_date)
$$;

revoke all on function private.circles_open(), private.circle_open_on(uuid, date), private.circle_met_on(uuid, date),
  private.teacher_open_circles(uuid, date) from public, anon;
grant execute on function private.circles_open(), private.circle_open_on(uuid, date), private.circle_met_on(uuid, date),
  private.teacher_open_circles(uuid, date) to authenticated, service_role;

-- قراءة المفتاح وتغييره (صفحة الإعدادات)، على نمط quran_map_settings
create function private.circles_open_settings() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('open', private.circles_open())
$$;
create function private.set_circles_open(p_open boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_open is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('open')));
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('circles_open', jsonb_build_object('open', p_open), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return jsonb_build_object('open', p_open);
end
$$;
revoke all on function private.circles_open_settings(), private.set_circles_open(boolean) from public, anon;
grant execute on function private.circles_open_settings(), private.set_circles_open(boolean) to authenticated;
create function public.circles_open_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circles_open_settings() $$;
create function public.set_circles_open(p_open boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_circles_open(p_open) $$;
revoke all on function public.circles_open_settings(), public.set_circles_open(boolean) from public, anon;
grant execute on function public.circles_open_settings(), public.set_circles_open(boolean) to authenticated;

-- تعديل الدوال القائمة: كل استبدالات الدالة الواحدة تُطبَّق على نصها معاً ثم تُنفَّذ مرة واحدة
do $patch$
declare
  -- شرط الجدول بصيغه المستعملة: الحلقة (c.id أو p_circle) واليوم (v_date أو g أو x.d)، وعلى أكثر من سطر
  v_sched constant text := 'exists \(select 1 from public\.circle_schedule_slots sl where sl\.circle_id = ([a-z_.]+) and sl\.weekday = extract\(isodow from ([a-z_.]+)\)::smallint\s+and sl\.valid_from <= [a-z_.:]+ and \(sl\.valid_to is null or sl\.valid_to >= [a-z_.:]+\)\)';
  f record;
  r record;
  v_def text;
  v_n int;
begin
  create temp table d171_patches (ord int, schema_name text, fn text, pat text, rep text, expected int) on commit drop;
  insert into d171_patches values
    -- الرصد: يفتح بالمفتاح
    (1,  'private', 'create_work_core',          v_sched, 'private.circle_open_on(\1, (\2)::date)', 1),
    (2,  'private', 'record_student_attendance', v_sched, 'private.circle_open_on(\1, (\2)::date)', 1),
    (3,  'private', 'list_circle_day',           v_sched, 'private.circle_open_on(\1, (\2)::date)', 1),
    (4,  'private', 'teacher_home',              v_sched, 'private.circle_open_on(\1, (\2)::date)', 1),
    (5,  'private', 'record_teacher_attendance', 'private\.teacher_due_circles\(', 'private.teacher_open_circles(', 1),
    (6,  'private', 'list_teacher_day',          'private\.teacher_due_circles\(', 'private.teacher_open_circles(', 1),
    -- التقارير: يوم الانعقاد بالجدول أو بما سُجّل
    (7,  'private', 'circle_achievement',        v_sched, 'private.circle_met_on(\1, (\2)::date)', 1),
    (8,  'private', 'get_circle_month_export',   v_sched, 'private.circle_met_on(\1, (\2)::date)', 1),
    (9,  'public',  'student_attendance_register', v_sched, 'private.circle_met_on(\1, (\2)::date)', 1),
    -- لقطة التطبيق دون اتصال: التطبيق يحسب «مجدول» من slots محلياً، فمع المفتاح تُرسل أيام الأسبوع كلها
    -- (تعمل بها كل نسخ التطبيق المثبتة دون إصدار جديد). الاسم wd لا d: في الدالة متغير d (الجهاز)
    (10, 'private', 'teacher_offline_snapshot',  '''slots'', \(select coalesce',
         '''slots'', case when private.circles_open() then (select jsonb_agg(jsonb_build_object(''weekday'', wd.n, ''valid_from'', null, ''valid_to'', null)) from generate_series(1, 7) wd(n)) else (select coalesce', 1),
    (11, 'private', 'teacher_offline_snapshot',  'sl\.valid_to >= v_from\)\),', 'sl.valid_to >= v_from)) end,', 1);

  for f in select distinct schema_name, fn from d171_patches loop
    select pg_get_functiondef(p.oid) into v_def
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = f.fn and n.nspname = f.schema_name;
    if v_def is null then raise exception 'D171: الدالة %.% غير موجودة', f.schema_name, f.fn; end if;
    for r in select * from d171_patches where schema_name = f.schema_name and fn = f.fn order by ord loop
      select count(*) into v_n from regexp_matches(v_def, r.pat, 'g');
      if v_n <> r.expected then
        raise exception 'D171: %.% فيها % موضعاً للنمط % والمتوقع %', f.schema_name, f.fn, v_n, r.ord, r.expected;
      end if;
      v_def := regexp_replace(v_def, r.pat, r.rep, 'g');
    end loop;
    execute v_def;
  end loop;
end
$patch$;
