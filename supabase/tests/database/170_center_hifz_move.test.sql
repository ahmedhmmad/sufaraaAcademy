-- D300 (spec/132): التسجيل والنقل داخل المركز بلا موافقة، وبين المراكز بموافقة المشرفَين؛ والدورات لا تتأثر
begin;
create extension if not exists pgtap;
select no_plan();

create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-0000000000' || p, 'aal', 'aal1', 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare d text;
begin execute p_sql; return 'ok';
exception when others then get stacked diagnostics d = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when d like '{%' then coalesce(d::jsonb ->> 'reason', d::jsonb ->> 'permission', d::jsonb -> 'fields' ->> 0) end), ''); end $$;
create function pg_temp.enr(p text) returns text language sql security definer as $$
  select string_agg(c.name || ':' || e.status, '|' order by c.name, e.status) from public.enrollments e join public.circles c on c.id = e.circle_id
   where e.student_id = ('51000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.home(p text) returns text language sql security definer as $$
  select ce.name from public.students s join public.centers ce on ce.id = s.home_center_id where s.id = ('51000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.ntf(p text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = ('a0000000-0000-0000-0000-0000000000' || p)::uuid and kind = 'transfer_request' $$;
create function pg_temp.req(p text) returns public.transfer_requests language sql security definer as $$
  select * from public.transfer_requests where student_id = ('51000000-0000-0000-0000-0000000000' || p)::uuid order by (status like 'pending%') desc, requested_at desc limit 1 $$;
create function pg_temp.items(p_circle text, q text) returns text language sql as $$
  select coalesce(string_agg((x ->> 'full_name') || '/' || coalesce(x ->> 'current_circle', '-'), '|' order by x ->> 'full_name'), '')
    from jsonb_array_elements(public.course_center_students(('c1000000-0000-0000-0000-00000000000' || p_circle)::uuid, q) -> 'items') x $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'), ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'), ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم ١', 'tch.1', 'staff'), ('a0000000-0000-0000-0000-000000000004', 'معلم ٢', 'tch.2', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'معلم ب', 'tch.b', 'staff'), ('a0000000-0000-0000-0000-000000000007', 'معلم الدورات', 'tch.c', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'أحمد سالم', '1000000011', 'student'), ('a0000000-0000-0000-0000-000000000012', 'خالد عمر', '1000000012', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'زيد علي', '1000000013', 'student'), ('a0000000-0000-0000-0000-000000000014', 'يوسف حسن', '1000000014', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'), ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'), ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'teacher'), ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'ح١', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'ح٢', 'hifz', 'mixed', array['hifz', 'tathbeet']),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000b', 'حب', 'hifz', 'mixed', array['hifz', 'tathbeet']),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'د١', 'course', 'mixed', '{}'),
  ('c1000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'د٢', 'course', 'mixed', '{}');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 60), ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 60),
  ('c1000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000006', 'main', current_date - 60),
  ('c1000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000007', 'main', current_date - 60), ('c1000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000007', 'main', current_date - 60);
insert into public.students (id, profile_id, home_center_id)
  select ('51000000-0000-0000-0000-0000000000' || n)::uuid, ('a0000000-0000-0000-0000-0000000000' || n)::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(11, 14) n;
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('e0000000-0000-0000-0000-000000000011', '51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000001', current_date - 40),
  ('e0000000-0000-0000-0000-000000000013', '51000000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000001', current_date - 40),
  ('e0000000-0000-0000-0000-000000000014', '51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000004', current_date - 40),
  ('e0000000-0000-0000-0000-000000000012', '51000000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000004', current_date - 40);

set local role authenticated;
-- ---------------------------------------------------------------- البحث
select pg_temp.login('04');
select is(pg_temp.items('2', 'سالم'), 'أحمد سالم/ح١', 'معلم الحلقة يبحث بجزء من الاسم ويرى حلقته الحالية');
select is(pg_temp.items('2', 'خالد'), 'خالد عمر/-', 'والمسجَّل في دورة وحدها بلا حلقة');
select is(pg_temp.err($$select public.course_center_students('c1000000-0000-0000-0000-000000000001')$$), 'forbidden|students.teacher_edit', 'ولا يبحث لحلقة غيره');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000002', '1000000011', null) -> 'student' ->> 'current_circle', 'ح١', 'وبالهوية يجد من في حلقة أخرى باسمها');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000002', '1000000012', null) -> 'student' ->> 'last_circle', null, 'والدورة لا تُعرض حلقةً سابقة');

-- ---------------------------------------------------------------- التسجيل داخل المركز
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000002')$$), 'ok', 'من في دورة يُسجَّل في الحلقة');
select is(pg_temp.enr('12'), 'ح٢:active|د١:active', 'وتبقى دورته');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000002', p_program => 'tathbeet')$$), 'ok', 'ومن في حلقة أخرى بالمركز يُسجَّل بلا موافقة');
select is(pg_temp.enr('11'), 'ح١:transferred|ح٢:active|د١:active', 'فتنتهي حلقته السابقة وحدها وتبقى دورته');
select is(pg_temp.ntf('02') || '/' || pg_temp.ntf('03') || '/' || pg_temp.ntf('04'), '1/1/0', 'يُشعَر المشرف ومعلم الحلقة السابقة لا من نفّذ');
select is((pg_temp.req('11')).status || '/' || (pg_temp.req('11')).program, 'approved/tathbeet', 'ويُسجَّل النقل في السجل');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000002')$$), 'conflict|already_enrolled', 'ولا يتكرر في الحلقة نفسها');
select pg_temp.login('07');
select is(public.enroll_course_students('c1000000-0000-0000-0000-000000000005', '{51000000-0000-0000-0000-000000000011}'), '{"enrolled":1}'::jsonb, 'دورة ثانية');
select is(pg_temp.enr('11'), 'ح١:transferred|ح٢:active|د١:active|د٢:active', 'لا تسحبه من حلقة ولا من دورة أخرى');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000002')$$), 'forbidden|enrollments.manage', 'ولا يسجّل معلم في حلقة غيره');

-- ---------------------------------------------------------------- «نقل الطالب» داخل المركز
select pg_temp.login('03');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000004')$$), 'invalid_state|transfer_kind_mismatch', 'لا نقل من حلقة إلى دورة');
select ok(not exists (select 1 from jsonb_array_elements(public.transfer_targets('c1000000-0000-0000-0000-000000000001')) x where x ->> 'type' = 'course'), 'ولا تُعرض الدورات وجهةً');
select is(public.request_student_transfer('e0000000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000002') ->> 'status', 'approved', 'النقل داخل المركز فوري وبلا سبب إلزامي');
select is(pg_temp.enr('13'), 'ح١:transferred|ح٢:active', 'ونُفّذ');
select is(pg_temp.ntf('02') || '/' || pg_temp.ntf('04'), '2/1', 'وأُشعِر المشرف ومعلم الحلقة الجديدة');
select pg_temp.login('07');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000003', null, 'سبب')$$), 'invalid_state|transfer_kind_mismatch', 'ولا من دورة إلى حلقة');

-- ---------------------------------------------------------------- بين المراكز بطلب المعلم المستقبِل
select pg_temp.login('06');
select is(pg_temp.items('3', 'سالم'), '', 'طالب المركز الآخر لا يظهر بالاسم');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000003', '1000000011', null) - 'transfer', '{"found":false,"reason":"other_center_transfer"}'::jsonb, 'وبالهوية يُعرض طلب نقله');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000003')$$), 'forbidden|enrollments.manage', 'ولا يُسجَّل مباشرة');
select is(pg_temp.err($$select public.request_hifz_transfer_in('c1000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000011', 'hifz', ' ')$$), 'validation_failed|reason', 'السبب إلزامي بين المراكز');
select is(public.request_hifz_transfer_in('c1000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000011', 'tathbeet', 'انتقل سكنه') ->> 'status', 'pending', 'طلب النقل');
select is(pg_temp.err($$select public.request_hifz_transfer_in('c1000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000011', 'hifz', 'مرة أخرى')$$), 'conflict|transfer_request_pending', 'ولا يتكرر');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000003', '1000000011', null) ->> 'reason', 'transfer_request_pending', 'والبحث يقول إنه قائم');
select is(pg_temp.err(format('select public.decide_transfer_request(%L, true)', (pg_temp.req('11')).id)), 'forbidden|enrollments.manage', 'والمعلم لا يعتمد');
select pg_temp.login('05');
select is(pg_temp.err(format('select public.decide_transfer_request(%L, true)', (pg_temp.req('11')).id)), 'forbidden|enrollments.manage', 'ولا المستقبِل قبل مركز الطالب');
select pg_temp.login('02');
select is(public.decide_transfer_request((pg_temp.req('11')).id, true) ->> 'status', 'pending_target', 'موافقة مشرف مركزه');
select pg_temp.login('05');
select is(public.decide_transfer_request((pg_temp.req('11')).id, true) ->> 'status', 'approved', 'ثم المستقبِل');
select is(pg_temp.enr('11') || '/' || pg_temp.home('11'), 'ح١:transferred|ح٢:transferred|حب:active|د١:active|د٢:active/مركز ب', 'انتقل بحلقته ومركزه وبقيت دورتاه');
select ok(pg_temp.ntf('04') >= 2, 'وأُشعِر معلم حلقته السابقة');

-- طالب بلا حلقة تحفيظ
select pg_temp.login('06');
select is(public.request_hifz_transfer_in('c1000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000014', null, 'انتقل سكنه') ->> 'status', 'pending', 'وطالب بلا حلقة يُطلب');
select is(public.my_transfer_requests() -> 0 ->> 'from', 'مركز أ', '«من» اسم المركز');
select pg_temp.login('02');
select is(public.decide_transfer_request((pg_temp.req('14')).id, true) ->> 'status', 'pending_target', 'موافقة مركزه');
select pg_temp.login('05');
select is(public.decide_transfer_request((pg_temp.req('14')).id, true) ->> 'status', 'approved', 'والمستقبِل');
select is(pg_temp.enr('14') || '/' || pg_temp.home('14'), 'حب:active/مركز ب', 'فيُسجَّل وينتقل');
select is((select count(*)::int from public.notifications where kind = 'transfer_request' and body is null), 0, 'ولا إشعار بلا نص');

-- ---------------------------------------------------------------- المشرف
select pg_temp.login('02');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000001')$$), 'ok', 'تسجيل المشرف ينقل كذلك');
select is(pg_temp.enr('13'), 'ح١:active|ح١:transferred|ح٢:transferred', 'فلا يبقى الطالب في حلقتين');

select * from finish();
rollback;
