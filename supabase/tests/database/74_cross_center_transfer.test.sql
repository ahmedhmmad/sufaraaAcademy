-- D154 (spec/64 §7): نقل الطالب إلى مركز آخر بطلب المعلم، باعتماد مشرف مركزه ثم مشرف المركز المستقبِل، ثم آلياً بسجله كله
begin;
select plan(26);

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
create function pg_temp.req(p_student int) returns uuid language sql as $$
  select id from public.transfer_requests where student_id = ('51000000-0000-0000-0000-00000000000' || p_student)::uuid order by requested_at desc limit 1
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000c', 'مركز مغلق', 'CC', 'EG', 'EGP', 'UTC', false);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', true),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'tch.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'tch.b', 'staff', true),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', true),
  ('a0000000-0000-0000-0000-000000000013', 'طالب 3', 'student.three', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ', 'course', 'mixed', array[]::text[]),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz', 'mixed', array['hifz', 'tathbeet']),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000c', 'حلقة المغلق', 'hifz', 'mixed', array['hifz']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.students (id, profile_id, home_center_id)
  select ('51000000-0000-0000-0000-00000000000' || n)::uuid, ('a0000000-0000-0000-0000-00000000001' || n)::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 3) n;
insert into public.enrollments (id, student_id, circle_id, program, start_date) values
  ('e0000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 10),
  ('e0000000-0000-0000-0000-000000000004', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000d', null, current_date - 10),
  ('e0000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 10),
  ('e0000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 10);
-- سجل سابق يبقى بعد النقل
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters)
values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
        'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date - 3, 'review', 4);

set local role authenticated;

-- ===== الوجهات =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select ok((select bool_or(x ->> 'center_id' = 'c0000000-0000-0000-0000-00000000000b') from jsonb_array_elements(public.transfer_destinations('e0000000-0000-0000-0000-000000000001')) x),
  'معلم الحلقة يرى المراكز الأخرى وجهةً');
select is((select x ->> 'center_id' from jsonb_array_elements(public.transfer_destinations('e0000000-0000-0000-0000-000000000001')) x limit 1),
  'c0000000-0000-0000-0000-00000000000a', 'ومركز الطالب أولاً');
select ok(not exists (select 1 from jsonb_array_elements(public.transfer_destinations('e0000000-0000-0000-0000-000000000001')) x where x ->> 'center_id' = 'c0000000-0000-0000-0000-00000000000c'),
  'ولا يرى المركز غير النشط');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(public.transfer_destinations('e0000000-0000-0000-0000-000000000001'), null, 'معلم من مركز آخر لا يرى الوجهات');

-- ===== الطلب والخطوة الأولى =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000c', null, 'انتقال سكن')$$),
  'invalid_state|center_is_not_active', 'لا نقل إلى مركز غير نشط');
select is((public.request_student_transfer('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', 'tathbeet', 'انتقال سكن') ->> 'status'),
  'pending', 'معلم الحلقة يطلب النقل إلى مركز آخر');
select is((select to_center_id::text from public.transfer_requests where id = pg_temp.req(1)), 'c0000000-0000-0000-0000-00000000000b', 'والطلب يحمل المركز المستقبِل');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000b', null, 'مرة ثانية')$$),
  'forbidden|not_your_circle', 'ولا يطلب لتسجيل في حلقة لا يدرّسها');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.err(format('select public.decide_transfer_request(%L, true)', pg_temp.req(1))), 'forbidden', 'مشرف المستقبِل لا يقرّر قبل مشرف المركز الحالي');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is((select count(*)::int from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = 'transfer'), 1, 'الطلب في «بانتظار إجرائي» لمشرف المركز الحالي');
select is((public.decide_transfer_request(pg_temp.req(1), true) ->> 'status'), 'pending_target', 'موافقته تنقل الطلب إلى المستقبِل');
select is(pg_temp.err(format('select public.decide_transfer_request(%L, true)', pg_temp.req(1))), 'forbidden', 'ولا يقرّر الخطوة الثانية');
reset role;
select is((select home_center_id::text from public.students where id = '51000000-0000-0000-0000-000000000001'), 'c0000000-0000-0000-0000-00000000000a', 'والطالب باقٍ في مركزه حتى الموافقة الثانية');
set local role authenticated;

-- ===== الخطوة الثانية والتنفيذ =====
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is((select count(*)::int from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = 'transfer'), 1, 'وينتظر مشرف المستقبِل');
select is((select count(*)::int from jsonb_array_elements(public.my_transfer_requests()) x where (x ->> 'can_decide')::boolean), 1, 'وفي قائمة طلبات النقل');
select is((public.decide_transfer_request(pg_temp.req(1), true) ->> 'status'), 'approved', 'موافقة المستقبِل تنفّذ النقل');
reset role;
select is((select home_center_id::text from public.students where id = '51000000-0000-0000-0000-000000000001'), 'c0000000-0000-0000-0000-00000000000b', 'الطالب صار في المركز المستقبِل');
select is((select string_agg(status, ',' order by status) from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and center_id = 'c0000000-0000-0000-0000-00000000000a'),
  'active,transferred', 'وحلقته القديمة «منقول»، ودورته باقية (D300)');
select is((select program from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000b' and status = 'active'),
  'tathbeet', 'ومسجَّل في الحلقة المطلوبة بالبرنامج المطلوب');
select is((select count(*)::int from public.student_work where student_id = '51000000-0000-0000-0000-000000000001' and center_id = 'c0000000-0000-0000-0000-00000000000a'), 1, 'وسجله السابق باقٍ بمركزه');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is((select count(*)::int from public.students where id = '51000000-0000-0000-0000-000000000001'), 0, 'ومعلمه القديم لا يراه بعد النقل');

-- ===== الرفض في الخطوة الثانية =====
select lives_ok($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000b', null, 'انتقال سكن')$$, 'طلب ثانٍ');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select lives_ok(format('select public.decide_transfer_request(%L, true)', pg_temp.req(2)), 'مشرف المركز الحالي يوافق');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is((public.decide_transfer_request(pg_temp.req(2), false, 'لا مكان في الحلقة') ->> 'status'), 'rejected', 'مشرف المستقبِل يرفض بسبب');
reset role;
select is((select home_center_id::text || '|' || (select status from public.enrollments where id = 'e0000000-0000-0000-0000-000000000002') from public.students where id = '51000000-0000-0000-0000-000000000002'),
  'c0000000-0000-0000-0000-00000000000a|active', 'والطالب باقٍ في حلقته');
set local role authenticated;

-- ===== من يملك الإدارة في المركزين: فوري =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
select is((public.request_student_transfer('e0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', null, 'نقل إداري') ->> 'status'), 'approved', 'طلب المدير يُنفَّذ فوراً');

select * from finish();
rollback;
