-- spec/99 ج: البرنامج الفرعي لكل شعبة في إعدادات الركيزة. التحفيظ يصير افتراضي حلقتها فيأخذه طلابها الجدد بالمزامنة،
-- والدورة تُنشأ بدورة الكتالوج المختارة؛ والاختيار لشعب من نوع واحد، ولمن يملك settings.rakeeza، ومدقَّق.
begin;
select plan(11);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb ->> 'fields') end), '');
end
$$;
create function pg_temp.sec(p uuid) returns private.rakeeza_links language sql as $$
  select * from private.rakeeza_links where kind = 'section' and rakeeza_id = p
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b2600000-0000-0000-0000-000000000001', 'مدرسة الاختبار', 'TSP', 'EG', 'EGP', 'UTC');
update private.rakeeza_settings set center_id = 'b2600000-0000-0000-0000-000000000001', program_types = '{}', section_programs = '{}';
insert into public.profiles (id, full_name, username, account_kind) values
  ('b2600000-0000-0000-0000-0000000000a1', 'مدير', 'test.sp.admin', 'staff'),
  ('b2600000-0000-0000-0000-0000000000a2', 'موظف', 'test.sp.staff', 'staff'),
  ('b2600000-0000-0000-0000-0000000000b1', 'طالب الأول', 'test.sp.s1', 'student');
insert into public.user_global_roles (user_id, role) values ('b2600000-0000-0000-0000-0000000000a1', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('b2600000-0000-0000-0000-0000000000d1', 'b2600000-0000-0000-0000-0000000000b1', 'b2600000-0000-0000-0000-000000000001');
-- دورة غير مربوطة (فشعبة القراءة تذهب للمراجعة أولاً، D232)، ودورة في الكتالوج
insert into public.circles (id, center_id, name, type) values
  ('b2600000-0000-0000-0000-000000000c04', 'b2600000-0000-0000-0000-000000000001', 'دورة التجويد', 'course');
insert into public.programs (id, name, type) values ('b2600000-0000-0000-0000-0000000000f1', 'دورة النحو للاختبار', 'course');
insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values
  ('student', 'b2600000-0000-0000-0000-00000000ae01', 'b2600000-0000-0000-0000-0000000000d1', 'linked', '{"applied":{"full_name":"طالب الأول"}}');

create function pg_temp.sync_programs() returns jsonb language sql as $$
  select public.admin_rakeeza_programs('b2600000-0000-0000-0000-0000000000a1', jsonb_build_array(
    jsonb_build_object('id', 'b2600000-0000-0000-0000-00000000ab02', 'kind', 'hifz_circle', 'name', 'تحفيظ القرآن الكريم', 'deleted', false,
      'sections', '[{"id":"b2600000-0000-0000-0000-00000000ad01","name":"الأول","teacher_id":null,"days":["sun"],"active":true,"deleted":false},
                    {"id":"b2600000-0000-0000-0000-00000000ad02","name":"الثاني","teacher_id":null,"days":["sun"],"active":true,"deleted":false}]'::jsonb),
    jsonb_build_object('id', 'b2600000-0000-0000-0000-00000000ab01', 'kind', 'arabic_reading', 'name', 'قراءة عربية', 'deleted', false,
      'sections', '[{"id":"b2600000-0000-0000-0000-00000000ac05","name":"الخامس","teacher_id":null,"days":["mon"],"active":true,"deleted":false}]'::jsonb)))
$$;

set local role service_role;
select pg_temp.sync_programs();
reset role;
select is((pg_temp.sec('b2600000-0000-0000-0000-00000000ac05')).status, 'review', 'شعبة القراءة للمراجعة');

select pg_temp.login('b2600000-0000-0000-0000-0000000000a2');
select is(pg_temp.err($$select public.rakeeza_section_program(array['b2600000-0000-0000-0000-00000000ad01']::uuid[], 'arabic_reading')$$), 'forbidden', 'بلا settings.rakeeza: مرفوض');

select pg_temp.login('b2600000-0000-0000-0000-0000000000a1');
select is(pg_temp.err($$select public.rakeeza_section_program(array['b2600000-0000-0000-0000-00000000ad01', 'b2600000-0000-0000-0000-00000000ac05']::uuid[], 'arabic_reading')$$),
  'invalid_state|sections_mixed_types', 'شعب من نوعين معاً مرفوضة');
select isnt(pg_temp.err($$select public.rakeeza_section_program(array['b2600000-0000-0000-0000-00000000ad01']::uuid[], 'nope')$$), 'no_error', 'برنامج تحفيظ غير موجود مرفوض');
select is(pg_temp.err($$select public.rakeeza_section_program(array['b2600000-0000-0000-0000-00000000ad01']::uuid[], 'arabic_reading')$$), 'no_error', 'المدير يختار برنامج شعبة التحفيظ');
select is((select c.default_program from public.circles c where c.id = (pg_temp.sec('b2600000-0000-0000-0000-00000000ad01')).sufraa_id), 'arabic_reading',
  'حلقتها المربوطة تأخذه افتراضياً فوراً');
select is((select c.default_program from public.circles c where c.id = (pg_temp.sec('b2600000-0000-0000-0000-00000000ad02')).sufraa_id), null, 'والشعبة الأخرى كما هي');
select is(pg_temp.err($$select public.rakeeza_section_program(array['b2600000-0000-0000-0000-00000000ac05']::uuid[], 'b2600000-0000-0000-0000-0000000000f1')$$), 'no_error', 'ودورة الكتالوج لشعبة الدورة');
select ok((select count(*) = 2 from audit.audit_log where action = 'rakeeza_section_program'), 'كل اختيار مدقَّق');
select public.rakeeza_link_set('section', 'b2600000-0000-0000-0000-00000000ac05', 'create', null);
reset request.jwt.claims;

-- المزامنة التالية: الدورة تُنشأ بالدورة المختارة، والطالب الجديد في حلقة التحفيظ يأخذ برنامجها
set local role service_role;
select pg_temp.sync_programs();
select public.admin_rakeeza_students('b2600000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2600000-0000-0000-0000-00000000ae01","full_name":"طالب الأول","gender":"male","id_hash":null,"username":null,
   "enrollments":[{"id":"b2600000-0000-0000-0000-00000000af01","section_id":"b2600000-0000-0000-0000-00000000ad01","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
   "deleted":false}
]$j$);
reset role;
select is((select c.program_id from public.circles c where c.id = (pg_temp.sec('b2600000-0000-0000-0000-00000000ac05')).sufraa_id), 'b2600000-0000-0000-0000-0000000000f1'::uuid,
  'الدورة المنشأة بدورة الكتالوج المختارة');
select is((select e.program from public.enrollments e where e.student_id = 'b2600000-0000-0000-0000-0000000000d1' and e.status = 'active'
             and e.circle_id = (pg_temp.sec('b2600000-0000-0000-0000-00000000ad01')).sufraa_id), 'arabic_reading', 'الطالب الجديد بالمزامنة يأخذ برنامج شعبته');

select * from finish();
rollback;
