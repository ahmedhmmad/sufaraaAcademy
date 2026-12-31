-- D303 م-4 (spec/135 أ-3 وأ-4): إشعار الحلقة التي فقدت معلمها، وطلب المعلم إعادة حلقته السابقة
begin;
select plan(31);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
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
-- معرّفات قصيرة: ce مركز، aa شخص، c1 حلقة
create function pg_temp.ce(n int) returns uuid language sql immutable as $$ select ('ce000000-0000-0000-0000-00000000000' || n)::uuid $$;
create function pg_temp.aa(n int) returns uuid language sql immutable as $$ select ('aa000000-0000-0000-0000-00000000000' || n)::uuid $$;
create function pg_temp.ci(n int) returns uuid language sql immutable as $$ select ('c1000000-0000-0000-0000-00000000000' || n)::uuid $$;
create function pg_temp.st(n int) returns uuid language sql immutable as $$ select ('51000000-0000-0000-0000-00000000000' || n)::uuid $$;
-- نهاية المعاملة: الفحص مؤجل إليها، ثم تُقدَّم الإشعارات ساعة كي لا تُحسب من المعاملة التالية
create function pg_temp.commit_now() returns void language plpgsql as $$
begin
  set constraints all immediate;
  set constraints all deferred;
end $$;
create function pg_temp.next_tx() returns void language sql as $$ update public.notifications set created_at = created_at - interval '1 hour' $$;
create function pg_temp.lost(p_circle int) returns int language sql as $$
  select count(*)::int from public.notifications where kind = 'circle_no_teacher' and entity_id = pg_temp.ci(p_circle) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  (pg_temp.ce(1), 'مركز أ', 'CNA', 'EG', 'EGP', 'UTC'), (pg_temp.ce(2), 'مركز بلا مشرف', 'CNB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  (pg_temp.aa(1), 'مدير', 'cn.admin', 'staff'), (pg_temp.aa(2), 'مشرفة أ', 'cn.sup', 'staff'),
  (pg_temp.aa(3), 'معلمة الحلقة', 'cn.t1', 'staff'), (pg_temp.aa(4), 'البديلة', 'cn.t2', 'staff'),
  (pg_temp.aa(5), 'معلمة ب', 'cn.t3', 'staff'), (pg_temp.aa(6), 'طالبة', 'cn.s1', 'student'),
  (pg_temp.aa(7), 'طالبة ب', 'cn.s2', 'student');
insert into public.user_global_roles (user_id, role) values (pg_temp.aa(1), 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  (pg_temp.aa(2), pg_temp.ce(1), 'center_supervisor', current_date - 30), (pg_temp.aa(3), pg_temp.ce(1), 'teacher', current_date - 30),
  (pg_temp.aa(4), pg_temp.ce(1), 'teacher', current_date - 30), (pg_temp.aa(5), pg_temp.ce(2), 'teacher', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  (pg_temp.ci(1), pg_temp.ce(1), 'حلقة فيها طلاب', 'hifz'), (pg_temp.ci(2), pg_temp.ce(1), 'حلقة فارغة', 'hifz'),
  (pg_temp.ci(3), pg_temp.ce(1), 'دورة فيها طلاب', 'course'), (pg_temp.ci(4), pg_temp.ce(1), 'دورة منتهية', 'course'),
  (pg_temp.ci(5), pg_temp.ce(1), 'حلقة موقوفة', 'hifz'), (pg_temp.ci(6), pg_temp.ce(2), 'حلقة ب', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  select pg_temp.ci(n), pg_temp.aa(3), 'main', current_date - 20 from generate_series(1, 5) n;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  (pg_temp.ci(1), pg_temp.aa(4), 'assistant', current_date - 20), (pg_temp.ci(6), pg_temp.aa(5), 'main', current_date - 20);
insert into public.students (id, profile_id, home_center_id) values (pg_temp.st(1), pg_temp.aa(6), pg_temp.ce(1)), (pg_temp.st(2), pg_temp.aa(7), pg_temp.ce(2));
insert into public.enrollments (student_id, circle_id, start_date) select pg_temp.st(1), pg_temp.ci(n), current_date - 10 from unnest(array[1, 3, 4, 5]) n;
insert into public.enrollments (student_id, circle_id, start_date) values (pg_temp.st(2), pg_temp.ci(6), current_date - 10);
update public.circles set active = false where id = pg_temp.ci(5);
create or replace function private.finished_course_ids() returns setof uuid language sql stable security definer set search_path = ''
  as $$ select 'c1000000-0000-0000-0000-000000000004'::uuid $$;
select pg_temp.commit_now();

-- ======================= أ-3 الإشعار =======================
select pg_temp.login(pg_temp.aa(1));
set local role authenticated;
select lives_ok($$select public.end_circle_teacher(pg_temp.ci(1), pg_temp.aa(4))$$, 'إنهاء المساعد');
reset role;
select pg_temp.commit_now();
select is(pg_temp.lost(1), 0, 'خروج المساعد لا يُشعِر');

select pg_temp.login(pg_temp.aa(1));
set local role authenticated;
select lives_ok($$select public.assign_circle_teacher(pg_temp.ci(1), pg_temp.aa(4), 'main', current_date)$$, 'تبديل المعلم الرئيسي');
reset role;
select pg_temp.commit_now();
select is(pg_temp.lost(1), 0, 'التبديل في العملية نفسها لا يُشعِر');

set local role authenticated;
select lives_ok($$select public.end_circle_teacher(pg_temp.ci(1), pg_temp.aa(4))$$, 'إنهاء إسناد الرئيسي');
reset role;
select is(pg_temp.lost(1), 0, 'والفحص عند نهاية العملية لا قبلها');
select pg_temp.commit_now();
select is((select string_agg(user_id::text, ',') from public.notifications where kind = 'circle_no_teacher'), pg_temp.aa(2)::text, 'AC-TR4 إشعار واحد لمشرفة المركز');
select is((select title || '|' || body || '|' || link from public.notifications where kind = 'circle_no_teacher'),
  'حلقة بلا معلم|حلقة فيها طلاب · الطلاب: 1|/circles/' || pg_temp.ci(1), 'باسم الحلقة وعدد طلابها ورابطها');

-- نقل المعلمة تاركةً حلقاتها: الدورة وحدها فيها طلاب وقائمة
select pg_temp.next_tx();
set local role authenticated;
select lives_ok($$select public.remove_staff_from_center(pg_temp.aa(3), pg_temp.ce(1), jsonb_build_array(jsonb_build_object('circle_id', pg_temp.ci(3), 'teacher_id', null)))$$, 'الإزالة من المركز');
reset role;
select pg_temp.commit_now();
select is(pg_temp.lost(3), 1, 'AC-TR4 الدورة التي فيها طلاب تُشعِر بالإزالة');
select is((select title from public.notifications where entity_id = pg_temp.ci(3) and kind = 'circle_no_teacher'), 'دورة بلا معلم', 'وبنوعها');
select is(pg_temp.lost(2), 0, 'AC-TR4 لا إشعار لحلقة بلا طلاب');
select is(pg_temp.lost(4), 0, 'ولا لدورة منتهية');
select is(pg_temp.lost(5), 0, 'ولا لحلقة موقوفة');
select is(pg_temp.lost(1), 1, 'ولا يتكرر إشعار الأولى');

-- انتهاء الإسناد مباشرة في الجدول (كما يفعل حذف الحساب)، والمركز بلا مشرف: من يدير حلقاته
select pg_temp.next_tx();
select pg_temp.login(pg_temp.aa(3));
update public.circle_teachers set valid_to = current_date where circle_id = pg_temp.ci(6) and valid_to is null;
select pg_temp.commit_now();
select is((select string_agg(user_id::text, ',') from public.notifications where kind = 'circle_no_teacher' and entity_id = pg_temp.ci(6)), pg_temp.aa(1)::text,
  'مركز بلا مشرف: يصل من يدير حلقاته');

-- أُسند لها معلم ثم فقدته ثانية: إشعار جديد؛ وإن أُبلغ المشرف بها في نقل الحلقة نفسه فلا ثانٍ
insert into public.circle_teachers (circle_id, user_id, kind) values (pg_temp.ci(1), pg_temp.aa(4), 'main');
update public.circle_teachers set kind = 'assistant' where circle_id = pg_temp.ci(1) and valid_to is null;
select pg_temp.commit_now();
select is(pg_temp.lost(1), 2, 'فقدت معلمها ثانية (صار مساعداً): إشعار جديد');
select pg_temp.next_tx();
update public.circle_teachers set kind = 'main' where circle_id = pg_temp.ci(1) and valid_to is null;
select private.notify(pg_temp.aa(2), 'circle_transfer', 'نُقلت حلقة من مركزك', 'بقي فيها طلاب', null, 'circle', pg_temp.ci(1));
update public.circle_teachers set valid_to = current_date where circle_id = pg_temp.ci(1) and valid_to is null;
select pg_temp.commit_now();
select is(pg_temp.lost(1), 2, 'نقل الحلقة أبلغ المشرف بما بقي: لا إشعار ثانٍ');

-- ======================= أ-4 حلقته السابقة =======================
select pg_temp.next_tx();
select pg_temp.login(pg_temp.aa(3));
set local role authenticated;
select is(public.teacher_vacant_circles(), '[]'::jsonb, 'من ليس معلماً في المركز الآن لا يرى شيئاً');
select is(pg_temp.err($$select public.request_circle_return(pg_temp.ci(1))$$), 'forbidden', 'ولا يطلب');
reset role;
insert into public.center_memberships (user_id, center_id, role, valid_from) values (pg_temp.aa(3), pg_temp.ce(1), 'teacher', current_date);
set local role authenticated;
select is((select string_agg((x ->> 'name') || '|' || (x ->> 'students') || '|' || (x ->> 'center_id') || '|' || (x ->> 'requested'), ',') from jsonb_array_elements(public.teacher_vacant_circles()) x),
  'حلقة فيها طلاب|1|' || pg_temp.ce(1) || '|false', 'أ-4 حلقة التحفيظ السابقة التي فيها طلاب وبلا معلم وحدها');
select is(pg_temp.err($$select public.request_circle_return(pg_temp.ci(2))$$), 'invalid_state|circle_not_vacant', 'لا طلب لحلقة فارغة');
select is(pg_temp.err($$select public.request_circle_return('c1000000-0000-0000-0000-000000000009')$$), 'not_found', 'ولا لحلقة غير موجودة');
select lives_ok($$select public.request_circle_return(pg_temp.ci(1))$$, 'طلب إعادة الإسناد');
select lives_ok($$select public.request_circle_return(pg_temp.ci(1))$$, 'وتكراره لا يخطئ');
select is(public.teacher_vacant_circles() -> 0 ->> 'requested', 'true', 'ويظهر أنه طُلب');
reset role;
select is((select string_agg(user_id || '|' || title || '|' || body, ',') from public.notifications where kind = 'circle_return_request'),
  pg_temp.aa(2) || '|معلم يطلب إعادة حلقته|معلمة الحلقة · حلقة فيها طلاب', 'إشعار واحد للمشرفة باسم المعلمة والحلقة');
select is((select count(*)::int from public.circle_teachers where circle_id = pg_temp.ci(1) and valid_to is null), 0, 'والطلب لا يُسند شيئاً');

-- صار لها معلم
insert into public.circle_teachers (circle_id, user_id, kind) values (pg_temp.ci(1), pg_temp.aa(4), 'main');
set local role authenticated;
select is(public.teacher_vacant_circles(), '[]'::jsonb, 'صار لها معلم: لا تُعرض');
select is(pg_temp.err($$select public.request_circle_return(pg_temp.ci(1))$$), 'invalid_state|circle_not_vacant', 'ولا تُطلب');
reset role;
select ok(not has_function_privilege('anon', 'public.teacher_vacant_circles()', 'execute')
      and not has_function_privilege('anon', 'public.request_circle_return(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'private.notify_circle_supervisor(uuid,text,text,text)', 'execute'), 'الصلاحيات مغلقة');
select * from finish();
rollback;
