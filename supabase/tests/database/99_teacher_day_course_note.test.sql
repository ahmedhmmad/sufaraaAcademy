-- الاسم الفرعي للدورة: list_teacher_day («يومي») وlist_circle_day (رسالة «مشاركة تقرير اليوم») يحملان note، وبلا اسم فرعي null
begin;
select plan(5);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null);
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
-- بلا جدول: مفتاح «فتح الحلقات» (D171) مفعَّل افتراضياً فتظهر في يومه
insert into public.circles (id, center_id, name, type, gender, group_note) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية', 'course', 'mixed', 'الثامن أ'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية', 'course', 'mixed', null),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed', null);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  select id, 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30 from public.circles where center_id = 'c0000000-0000-0000-0000-00000000000a';

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table d as select public.list_teacher_day() -> 'circles' as v;

select is((select x ->> 'note' from d, jsonb_array_elements(d.v) x where x ->> 'id' = 'c1000000-0000-0000-0000-00000000000a'), 'الثامن أ',
  'الدورة تحمل اسمها الفرعي');
select is((select x -> 'note' from d, jsonb_array_elements(d.v) x where x ->> 'id' = 'c1000000-0000-0000-0000-00000000000b'), 'null'::jsonb,
  'دورة بلا اسم فرعي: null');
select is((select x ->> 'name' from d, jsonb_array_elements(d.v) x where x ->> 'id' = 'c1000000-0000-0000-0000-00000000000a'), 'دورة القراءة العربية',
  'والاسم الرئيسي كما هو');

select public.record_teacher_attendance();
select is(public.list_circle_day('c1000000-0000-0000-0000-00000000000a') -> 'circle' ->> 'note', 'الثامن أ',
  'شاشة اليوم للدورة تحمل اسمها الفرعي');
select is(public.list_circle_day('c1000000-0000-0000-0000-00000000000b') -> 'circle' -> 'note', 'null'::jsonb,
  'وبلا اسم فرعي: null');

reset role;
select * from finish();
rollback;
