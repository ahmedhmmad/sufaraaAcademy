-- spec/97: نوع شعبة الركيزة يختاره المدير (حلقة تحفيظ أو دورة) لكل شعبة أو لكل برنامج.
-- تغيير نوع شعبة مربوطة يفكّ ربطها (تبقى القديمة)، فتُنشئها المزامنة بالنوع الجديد وتنقل تسجيلات طلابها؛
-- والحضور يُكتب في حلقة الشعبة أيّاً كان نوعها؛ والعودة إلى النوع الأول تربط الحلقة القديمة ولا تكرّرها.
begin;
select plan(24);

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
  ('b2500000-0000-0000-0000-000000000001', 'مدرسة الاختبار', 'TST', 'EG', 'EGP', 'UTC');
update private.rakeeza_settings set center_id = 'b2500000-0000-0000-0000-000000000001', program_types = '{}';
insert into public.profiles (id, full_name, username, account_kind) values
  ('b2500000-0000-0000-0000-0000000000a1', 'مدير', 'test.st.admin', 'staff'),
  ('b2500000-0000-0000-0000-0000000000b1', 'طالب الأول', 'test.st.s1', 'student'),
  ('b2500000-0000-0000-0000-0000000000b2', 'طالب الخامس', 'test.st.s2', 'student');
insert into public.user_global_roles (user_id, role) values ('b2500000-0000-0000-0000-0000000000a1', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('b2500000-0000-0000-0000-0000000000d1', 'b2500000-0000-0000-0000-0000000000b1', 'b2500000-0000-0000-0000-000000000001'),
  ('b2500000-0000-0000-0000-0000000000d2', 'b2500000-0000-0000-0000-0000000000b2', 'b2500000-0000-0000-0000-000000000001');
-- دورة غير مربوطة في المركز (فشعبة القراءة بلا مطابقة تذهب للمراجعة، D232)
insert into public.circles (id, center_id, name, type) values
  ('b2500000-0000-0000-0000-000000000c04', 'b2500000-0000-0000-0000-000000000001', 'دورة التجويد', 'course');
insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values
  ('student', 'b2500000-0000-0000-0000-00000000ae01', 'b2500000-0000-0000-0000-0000000000d1', 'linked', '{"applied":{"full_name":"طالب الأول"}}'),
  ('student', 'b2500000-0000-0000-0000-00000000ae02', 'b2500000-0000-0000-0000-0000000000d2', 'linked', '{"applied":{"full_name":"طالب الخامس"}}');

create function pg_temp.sync_programs(p_extra jsonb default '[]') returns jsonb language sql as $$
  select public.admin_rakeeza_programs('b2500000-0000-0000-0000-0000000000a1', jsonb_build_array(
    jsonb_build_object('id', 'b2500000-0000-0000-0000-00000000ab02', 'kind', 'hifz_circle', 'name', 'تحفيظ القرآن الكريم', 'deleted', false,
      'sections', '[{"id":"b2500000-0000-0000-0000-00000000ad01","name":"الأول","teacher_id":null,"days":["sun"],"active":true,"deleted":false},
                    {"id":"b2500000-0000-0000-0000-00000000ad02","name":"الثاني","teacher_id":null,"days":["sun"],"active":true,"deleted":false}]'::jsonb || p_extra),
    jsonb_build_object('id', 'b2500000-0000-0000-0000-00000000ab01', 'kind', 'arabic_reading', 'name', 'قراءة عربية', 'deleted', false,
      'sections', '[{"id":"b2500000-0000-0000-0000-00000000ac05","name":"الخامس","teacher_id":null,"days":["mon"],"active":true,"deleted":false}]'::jsonb)))
$$;
create function pg_temp.sync_students() returns jsonb language sql as $$
  select public.admin_rakeeza_students('b2500000-0000-0000-0000-0000000000a1', $j$[
    {"id":"b2500000-0000-0000-0000-00000000ae01","full_name":"طالب الأول","gender":"male","id_hash":null,"username":null,
     "enrollments":[{"id":"b2500000-0000-0000-0000-00000000af01","section_id":"b2500000-0000-0000-0000-00000000ad01","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
     "deleted":false},
    {"id":"b2500000-0000-0000-0000-00000000ae02","full_name":"طالب الخامس","gender":"male","id_hash":null,"username":null,
     "enrollments":[{"id":"b2500000-0000-0000-0000-00000000af02","section_id":"b2500000-0000-0000-0000-00000000ac05","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
     "deleted":false}
  ]$j$)
$$;

-- ── المزامنة الأولى: النوع الافتراضي من البرنامج كما كان ──
set local role service_role;
select pg_temp.sync_programs();
select pg_temp.sync_students();
reset role;
create temp table old_hifz as select sufraa_id as id from private.rakeeza_links where kind = 'section' and rakeeza_id = 'b2500000-0000-0000-0000-00000000ad01';
select is((select c.type || '|' || c.name from public.circles c join old_hifz o on o.id = c.id), 'hifz|تحفيظ - الأول', 'شعبة التحفيظ تُنشأ حلقة تحفيظ (افتراضياً)');
select is((pg_temp.sec('b2500000-0000-0000-0000-00000000ac05')).status, 'review', 'وشعبة القراءة للمراجعة (افتراضياً دورة)');

select pg_temp.login('b2500000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is((select jsonb_object_agg(i -> 'data' ->> 'name', i ->> 'target_type') from jsonb_array_elements(public.rakeeza_links_list('section') -> 'items') i),
  '{"الأول":"hifz","الثاني":"hifz","الخامس":"course"}'::jsonb, 'قائمة الربط تعرض نوع كل شعبة');
select ok((select bool_and(o ? 'type') and count(*) filter (where o ->> 'type' = 'hifz') = 2
             from jsonb_array_elements(public.rakeeza_links_list('section') -> 'options') o), 'وخيارات الربط فيها الحلقات والدورات بنوعها');
select is(pg_temp.err($$select public.rakeeza_section_type('b2500000-0000-0000-0000-00000000ad01', 'other')$$), 'validation_failed|["type"]', 'نوع غير معروف يُرفض');

-- ── تغيير نوع شعبة مربوطة: تحفيظ ← دورة ──
select is(public.rakeeza_section_type('b2500000-0000-0000-0000-00000000ad01', 'course') ->> 'changed', '1', 'تغيير نوع الشعبة');
reset role;
select is((select l.status || '|' || coalesce(l.sufraa_id::text, 'null') || '|' || (l.data ->> 'previous_circle') || '|' || (l.data ->> 'target_type')
             from pg_temp.sec('b2500000-0000-0000-0000-00000000ad01') l),
  'create|null|' || (select id from old_hifz) || '|course', 'المربوطة يُفكّ ربطها وتُحفظ حلقتها السابقة');
select ok((select (s.cursors ? 'students') is false from private.rakeeza_settings s where s.id), 'ويُعاد سحب الطلاب كاملين');

-- شعبة قراءة (للمراجعة) ← حلقة تحفيظ؛ والربط اليدوي بحلقة من غير نوعها يُرفض؛ والتخطّي يثبت للتحفيظ
select pg_temp.login('b2500000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is(public.rakeeza_section_type('b2500000-0000-0000-0000-00000000ac05', 'hifz') ->> 'changed', '1', 'شعبة القراءة تُختار حلقة تحفيظ');
select is(public.rakeeza_section_type('b2500000-0000-0000-0000-00000000ac05', 'hifz') ->> 'changed', '0', 'واختيار النوع نفسه لا يغيّر شيئاً');
select is(pg_temp.err($$select public.rakeeza_link_set('section', 'b2500000-0000-0000-0000-00000000ad02', 'link', 'b2500000-0000-0000-0000-000000000c04')$$),
  'validation_failed|["target"]', 'ربط شعبة تحفيظ بدورة يُرفض');
select public.rakeeza_link_set('section', 'b2500000-0000-0000-0000-00000000ad02', 'skip');
reset role;

-- ── المزامنة التالية تُنشئ بالنوع الجديد ──
set local role service_role;
select lives_ok($$select pg_temp.sync_programs()$$, 'المزامنة بعد تغيير الأنواع');
reset role;
select is((select c.type || '|' || c.name || '|' || coalesce(c.program_id::text, 'null') from public.circles c
            where c.id = (pg_temp.sec('b2500000-0000-0000-0000-00000000ad01')).sufraa_id),
  'course|تحفيظ القرآن الكريم - الأول|null', 'شعبة التحفيظ تُنشأ دورة (بلا برنامج) ولو في المركز دورات غير مربوطة');
select ok((select c.active and c.deleted_at is null from public.circles c join old_hifz o on o.id = c.id), 'والحلقة السابقة باقية كما هي');
select is((select c.type || '|' || c.name from public.circles c where c.id = (pg_temp.sec('b2500000-0000-0000-0000-00000000ac05')).sufraa_id),
  'hifz|قراءة عربية - الخامس', 'وشعبة القراءة تُنشأ حلقة تحفيظ');
select is((select status || '|' || coalesce(sufraa_id::text, 'null') from pg_temp.sec('b2500000-0000-0000-0000-00000000ad02')), 'skipped|null',
  'وشعبة التحفيظ المتخطّاة بقرار المدير تبقى متخطّاة');

-- ── الطلاب ينتقلون إلى الحلقة الجديدة ──
set local role service_role;
select is(pg_temp.sync_students() -> 'errors', '[]'::jsonb, 'خطوة الطلاب بلا أخطاء');
reset role;
select is((select e.circle_id from public.enrollments e where e.student_id = 'b2500000-0000-0000-0000-0000000000d1' and e.status = 'active'),
  (pg_temp.sec('b2500000-0000-0000-0000-00000000ad01')).sufraa_id, 'الطالب يُسجَّل في الدورة الجديدة وحدها');
select is((select e.status from public.enrollments e join old_hifz o on o.id = e.circle_id where e.student_id = 'b2500000-0000-0000-0000-0000000000d1'),
  'ended', 'وتسجيله في الحلقة السابقة يُنهى');

-- ── الحضور في حلقة الشعبة أيّاً كان نوعها ──
set local role service_role;
select is(public.admin_rakeeza_attendance('b2500000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2500000-0000-0000-0000-00000000ba01","student_id":"b2500000-0000-0000-0000-00000000ae02","section_id":"b2500000-0000-0000-0000-00000000ac05","date":"2026-11-29","status":"present","deleted":false}
]$j$) ->> 'attendance_written', '1', 'حضور شعبة صارت حلقة تحفيظ يُكتب');
reset role;
select is((select a.circle_id from public.student_attendance a where a.student_id = 'b2500000-0000-0000-0000-0000000000d2' and a.work_date = '2026-11-29'),
  (pg_temp.sec('b2500000-0000-0000-0000-00000000ac05')).sufraa_id, 'في حلقة التحفيظ المربوطة بالشعبة');

-- ── البرنامج كله: العودة إلى التحفيظ تربط الحلقة السابقة ولا تكرّرها ──
select pg_temp.login('b2500000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is(public.rakeeza_program_type('b2500000-0000-0000-0000-00000000ab02', 'hifz') ->> 'changed', '1', 'زر البرنامج يغيّر ما اختلف نوعه فقط');
reset role;
set local role service_role;
select pg_temp.sync_programs();
reset role;
select is((pg_temp.sec('b2500000-0000-0000-0000-00000000ad01')).sufraa_id, (select id from old_hifz), 'العائدة إلى التحفيظ تُربط بحلقتها السابقة');

-- ── نوع البرنامج يسري على شعبه الجديدة ──
select pg_temp.login('b2500000-0000-0000-0000-0000000000a1');
set local role authenticated;
select public.rakeeza_program_type('b2500000-0000-0000-0000-00000000ab02', 'course');
reset role;
set local role service_role;
select pg_temp.sync_programs('[{"id":"b2500000-0000-0000-0000-00000000ad03","name":"الثالث","teacher_id":null,"days":[],"active":true,"deleted":false}]');
reset role;
select is((select c.type || '|' || c.name from public.circles c where c.id = (pg_temp.sec('b2500000-0000-0000-0000-00000000ad03')).sufraa_id),
  'course|تحفيظ القرآن الكريم - الثالث', 'الشعبة الجديدة في برنامج اختير دورةً تُنشأ دورة');

select * from finish();
rollback;
