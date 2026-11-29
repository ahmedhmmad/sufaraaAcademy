-- spec/90: نقل حلقة تحفيظ إلى مركز آخر بالنسخ والنقل
begin;
select plan(31);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', true);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف أ', 'sup.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', true),
  ('a0000000-0000-0000-0000-000000000006', 'معلم باقٍ في أ', 'teacher.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000008', 'معلم منقول إلى ب', 'teacher.two', 'staff', true),
  ('a0000000-0000-0000-0000-000000000009', 'معلم آخر في أ', 'teacher.three', 'staff', true),
  ('b0000000-0000-0000-0000-000000000001', 'طالب أول', 'st.one', 'student', true),
  ('b0000000-0000-0000-0000-000000000002', 'طالب مستثنى', 'st.two', 'student', true),
  ('b0000000-0000-0000-0000-000000000003', 'طالب موقوف', 'st.three', 'student', true),
  ('b0000000-0000-0000-0000-000000000004', 'طالب رابع', 'st.four', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, gender, level, capacity, location) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'حلقة النور', 'hifz', 'mixed', 'متوسط', 20, 'المسجد الكبير'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'دورة الأحكام', 'course', 'mixed', null, null, null),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'حلقة ثانية للمعلم', 'hifz', 'mixed', null, null, null),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'حلقة الفجر', 'hifz', 'mixed', null, null, null),
  ('c1000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'حلقة الفجر', 'hifz', 'mixed', null, null, null),
  ('c1000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'حلقة المشرف', 'hifz', 'mixed', null, null, null);
insert into public.circle_schedule_slots (circle_id, weekday, start_time, end_time) values
  ('c1000000-0000-0000-0000-000000000001', 1, '16:00', '18:00'),
  ('c1000000-0000-0000-0000-000000000001', 3, '16:00', '18:00');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from, valid_to) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000006', 'main', current_date - 30, null),
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000006', 'main', current_date - 30, null),
  ('c1000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000006', 'main', current_date - 30, null),
  ('c1000000-0000-0000-0000-000000000006', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30, null);
-- معلم حلقة الفجر نُقل سابقاً إلى ب، فانتهى إسناده لها (transfer_staff)
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from, valid_to)
select 'c1000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000008', 'main', current_date - 30, current_date - 1;
update public.center_memberships set active = false, valid_to = current_date
 where user_id = 'a0000000-0000-0000-0000-000000000008' and center_id = 'c0000000-0000-0000-0000-00000000000a';
insert into public.students (id, profile_id, home_center_id, status) values
  ('51000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'active'),
  ('51000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'active'),
  ('51000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'active'),
  ('51000000-0000-0000-0000-000000000004', 'b0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'active');
insert into public.enrollments (id, student_id, circle_id, start_date, program) values
  ('e1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', current_date - 20, 'hifz'),
  ('e1000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000002', current_date - 20, null),
  ('e1000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', current_date - 20, 'hifz'),
  ('e1000000-0000-0000-0000-000000000004', '51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000001', current_date - 20, 'hifz'),
  ('e1000000-0000-0000-0000-000000000005', '51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-000000000004', current_date - 20, 'hifz');
update public.students set status = 'suspended' where id = '51000000-0000-0000-0000-000000000003';

-- ======================= الصلاحية والشروط =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select ok(pg_temp.err($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000b')$$) like 'forbidden%',
  'مشرف المركز لا ينقل حلقة إلى مركز آخر');
select is((public.circle_center_transfer_info('c1000000-0000-0000-0000-000000000001') ->> 'can')::boolean, false, 'ولا يظهر له النقل');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000b')$$),
  'invalid_state|course_transfer_not_supported', 'الدورات لا تُنقل');
select ok(pg_temp.err($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a')$$) like 'validation_failed%',
  'لا نقل إلى المركز نفسه');
select is(pg_temp.err($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000009')$$),
  'invalid_state|teacher_not_in_target_center', 'معلم من المركز القديم ليس من معلمي الحلقة لا يُنقل معها');
select is(pg_temp.err($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b')$$),
  'invalid_state|supervisor_must_be_replaced_first', 'لا تُنقل حلقة معلمها مشرف المركز القديم');
select is((select count(*)::int from public.circles where center_id = 'c0000000-0000-0000-0000-00000000000b' and name = 'حلقة المشرف'), 0, 'والفشل لا يترك أثراً');

-- ======================= المعاينة =======================
select is((public.circle_center_transfer_info('c1000000-0000-0000-0000-000000000001') -> 'centers' -> 0 ->> 'name'), 'مركز ب', 'المراكز الممكنة للإدارة');
select is((public.circle_center_transfer_info('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000b') -> 'preview' -> 'teacher' -> 'releases'),
  '["حلقة ثانية للمعلم", "دورة الأحكام"]'::jsonb, 'المعاينة تعرض ما سيُفكّ منه المعلم');
select is(jsonb_array_length(public.circle_center_transfer_info('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000b') -> 'preview' -> 'students'), 3, 'وطلاب الحلقة');

-- ======================= النقل مع معلم ما زال في المركز القديم واستثناء طالب =======================
select lives_ok($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000b', null,
  array['51000000-0000-0000-0000-000000000002']::uuid[])$$, 'الإدارة تنقل الحلقة');
select is((select count(*)::int from public.circles where center_id = 'c0000000-0000-0000-0000-00000000000b' and name = 'حلقة النور' and level = 'متوسط'
            and capacity = 20 and location = 'المسجد الكبير' and transferred_from = 'c1000000-0000-0000-0000-000000000001'), 1, 'حلقة جديدة بخصائص القديمة ومربوطة بها');
select is((select count(*)::int from public.circle_schedule_slots s join public.circles n on n.id = s.circle_id
            where n.transferred_from = 'c1000000-0000-0000-0000-000000000001' and s.valid_to is null and s.start_time = '16:00'), 2, 'بجدولها');
select is((select t.user_id from public.circle_teachers t join public.circles n on n.id = t.circle_id
            where n.transferred_from = 'c1000000-0000-0000-0000-000000000001' and t.kind = 'main' and t.valid_to is null),
  'a0000000-0000-0000-0000-000000000006'::uuid, 'ومعلمها رئيسياً');
select is((select count(*)::int from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000006' and active and center_id = 'c0000000-0000-0000-0000-00000000000a'),
  0, 'انتقلت عضوية المعلم من المركز القديم');
select is((select count(*)::int from public.circle_teachers t join public.circles c on c.id = t.circle_id
            where t.user_id = 'a0000000-0000-0000-0000-000000000006' and t.valid_to is null and c.center_id = 'c0000000-0000-0000-0000-00000000000a'),
  0, 'وفُكّ من حلقاته ودوراته هناك');
select is((select status || '|' || center_id from public.enrollments where id = 'e1000000-0000-0000-0000-000000000001'),
  'transferred|c0000000-0000-0000-0000-00000000000a', 'التسجيل القديم «منقول» وباقٍ بمركزه القديم');
select is((select count(*)::int from public.enrollments e join public.circles n on n.id = e.circle_id
            where n.transferred_from = 'c1000000-0000-0000-0000-000000000001' and e.status = 'active' and e.student_id = '51000000-0000-0000-0000-000000000001'
              and e.program = 'hifz' and e.start_date = current_date), 1, 'وتسجيل جديد بالبرنامج نفسه');
select is((select home_center_id from public.students where id = '51000000-0000-0000-0000-000000000001'), 'c0000000-0000-0000-0000-00000000000b'::uuid, 'تغيّر مركز الطالب الأساسي');
select is((select status from public.enrollments where id = 'e1000000-0000-0000-0000-000000000002'), 'active', 'ودورته في المركز القديم باقية');
select is((select e.status || '|' || s.home_center_id from public.enrollments e join public.students s on s.id = e.student_id where e.id = 'e1000000-0000-0000-0000-000000000003'),
  'active|c0000000-0000-0000-0000-00000000000a', 'المستثنى باقٍ في الحلقة القديمة وبمركزه');
select is((select status from public.enrollments where id = 'e1000000-0000-0000-0000-000000000004'), 'active', 'والطالب غير النشط لا يُنقل');
select is((select active::text || coalesce(archived_at::text, '') from public.circles where id = 'c1000000-0000-0000-0000-000000000001'), 'true',
  'بقاء طلاب فيها يبقيها نشطة');
select is((select count(*)::int from public.circle_teachers where circle_id = 'c1000000-0000-0000-0000-000000000001' and valid_to is null), 0, 'بلا معلم');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000004' and kind = 'circle_transfer'), 1, 'ويُشعَر مشرف المركز القديم');
select is((select count(*)::int from audit.audit_log where action = 'circle.transfer_center' and (meta ->> 'moved')::int = 1 and (meta ->> 'teacher_moved')::boolean), 1, 'وسطر تدقيق');
select is((public.circle_center_transfer_info('c1000000-0000-0000-0000-000000000001') -> 'to' ->> 'center'), 'مركز ب', '«نُقلت إلى» في الحلقة القديمة');

-- ======================= معلم نُقل سابقاً، وتعارض الاسم، والأرشفة =======================
select is(pg_temp.err($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b')$$),
  'conflict|circle_name_taken', 'اسم مستعمل في المركز الجديد');
select lives_ok($$select public.transfer_circle_to_center('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', null, null, 'حلقة الفجر 2')$$,
  'باسم آخر، ومعلمها في المركز الجديد يُسند مباشرة');
select is((select archived_at is not null and not active from public.circles where id = 'c1000000-0000-0000-0000-000000000004'), true, 'وتُؤرشف القديمة إذ لم يبقَ فيها أحد');
select is((public.circle_center_transfer_info((select id from public.circles where transferred_from = 'c1000000-0000-0000-0000-000000000004')) -> 'from' ->> 'name'),
  'حلقة الفجر', '«منقولة من» في الجديدة');

select * from finish();
rollback;
