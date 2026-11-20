-- D141 (spec/55): أنشطة الحلقة. المعلم يُعِدّ ويرسل، ومشرف المركز وحده يعتمد بعد إشعار، ثم يقرّ المعلم بالتنفيذ بعد الموعد
-- ويؤكد المشرف، فتدخل تقرير الحلقة الشهري (ولقطتها تثبت عند اعتماده). مع منع تعارض المهام والنطاق والإصدار.
begin;
select plan(28);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم الحلقة', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب غريب', 'student.two', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة البقرة', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة ثانية', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000b', current_date - 400);

create temp table t (k text primary key, v jsonb);
grant all on t to authenticated;

set local role authenticated;
-- 1) المعلم يُعِدّ فعالية تكريم ويضيف المكرَّمين
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
insert into t values ('a', public.save_activity(null, 'c1000000-0000-0000-0000-00000000000a', 'honor', 'حفل تكريم الحفاظ', 'في المسجد', current_date + 2));
select is((select v ->> 'status' from t where k = 'a'), 'draft', 'المعلم يُعِدّ فعالية لحلقته (مسودة)');
select is(pg_temp.err($$ select public.save_activity(null, 'c1000000-0000-0000-0000-00000000000a', 'trip', 'رحلة', null, current_date - 1) $$),
  'validation_failed', 'تاريخ مضى مرفوض');
select is(pg_temp.err($$ select public.save_activity(null, 'c1000000-0000-0000-0000-00000000000b', 'trip', 'رحلة', null, current_date + 1) $$),
  'forbidden', 'معلم لا يُعِدّ فعالية لحلقة غيره');
select is(pg_temp.err(format($$ select public.set_activity_honorees(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","reason":"أتمّ جزء عم"}]', 1) $$,
  (select v ->> 'id' from t where k = 'a'))), 'validation_failed', 'مكرَّم من خارج الحلقة مرفوض');
update t set v = public.set_activity_honorees((v ->> 'id')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","reason":"أتمّ حفظ القرآن"}]', 1) where k = 'a';
select is((select jsonb_array_length(v -> 'honorees') from t where k = 'a'), 1, 'المكرَّم وسببه يُحفظان');
select is(pg_temp.err(format($$ select public.submit_activity(%L, 1) $$, (select v ->> 'id' from t where k = 'a'))), 'stale_version', 'إصدار قديم مرفوض');

-- 2) الإرسال يُخطِر مشرف المركز وحده
update t set v = public.submit_activity((v ->> 'id')::uuid, (v ->> 'version')::int) where k = 'a';
select is((select v ->> 'status' from t where k = 'a'), 'submitted', 'أُرسلت للاعتماد');
reset role;
select is((select count(*)::int from public.notifications where kind = 'activity_submitted' and user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'وصل مشرف المركز إشعار');
select is((select count(*)::int from public.notifications where kind = 'activity_submitted' and user_id <> 'a0000000-0000-0000-0000-000000000002'), 0,
  'لا إشعار لغير مشرف المركز (ولا لمشرف مركز آخر ولا للمدير)');
set local role authenticated;

-- 3) الاعتماد: لمشرف المركز وحده
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err(format($$ select public.decide_activity(%L, 'approve', null, %s) $$, (select v ->> 'id' from t where k = 'a'), (select v ->> 'version' from t where k = 'a'))),
  'forbidden', 'المعلم لا يعتمد');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.err(format($$ select public.decide_activity(%L, 'approve', null, %s) $$, (select v ->> 'id' from t where k = 'a'), (select v ->> 'version' from t where k = 'a'))),
  'not_found', 'مشرف مركز آخر لا يراها ولا يعتمدها');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select ok((public.get_activity((select (v ->> 'id')::uuid from t where k = 'a')) -> 'can' ->> 'decide')::boolean = false, 'المدير يطّلع ولا يعتمد (الاعتماد على مستوى الحلقة للمشرف)');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is(pg_temp.err(format($$ select public.decide_activity(%L, 'return', '', %s) $$, (select v ->> 'id' from t where k = 'a'), (select v ->> 'version' from t where k = 'a'))),
  'validation_failed', 'الإعادة بلا ملاحظة مرفوضة');
update t set v = public.decide_activity((v ->> 'id')::uuid, 'approve', null, (v ->> 'version')::int) where k = 'a';
select is((select v ->> 'status' from t where k = 'a'), 'approved', 'المشرف يعتمد');

-- 4) الإقرار بالتنفيذ: لا قبل الموعد، ثم المعلم يقرّ والمشرف يؤكد
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err(format($$ select public.report_activity_done(%L, 'تم', 20, %s) $$, (select v ->> 'id' from t where k = 'a'), (select v ->> 'version' from t where k = 'a'))),
  'invalid_state', 'لا إقرار قبل موعد الفعالية');
reset role;
update public.circle_activities set date = current_date - 1 where id = (select (v ->> 'id')::uuid from t where k = 'a');
update t set v = jsonb_set(v, '{version}', to_jsonb((select version from public.circle_activities where id = (t.v ->> 'id')::uuid))) where k = 'a';
select is(private.activity_reminder_tick(), 1, 'تذكير المعلم بعد مرور الموعد بلا إقرار');
select is(private.activity_reminder_tick(), 0, 'التذكير مرة واحدة');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
update t set v = public.report_activity_done((v ->> 'id')::uuid, 'حضر الأهالي وكُرِّم الطالب', 35, (v ->> 'version')::int) where k = 'a';
select is((select v ->> 'status' from t where k = 'a'), 'done_teacher', 'المعلم يقرّ بالتنفيذ');
select is(pg_temp.err(format($$ select public.confirm_activity_done(%L, %s) $$, (select v ->> 'id' from t where k = 'a'), (select v ->> 'version' from t where k = 'a'))),
  'forbidden', 'المعلم لا يؤكد بدل المشرف');
select is((public.circle_month_activities('c1000000-0000-0000-0000-00000000000a', current_date - 1)), '[]'::jsonb, 'قبل تأكيد المشرف لا تدخل التقرير');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
update t set v = public.confirm_activity_done((v ->> 'id')::uuid, (v ->> 'version')::int) where k = 'a';
select is((select v ->> 'status' from t where k = 'a'), 'done', 'المشرف يؤكد التنفيذ');
select is(public.circle_month_activities('c1000000-0000-0000-0000-00000000000a', current_date - 1) -> 0 -> 'honorees' -> 0 ->> 'reason', 'أتمّ حفظ القرآن',
  'الفعالية ومكرَّموها في تقرير الشهر');

-- 5) المشرف يُعِدّ فعالية فتُعتمد عند الإرسال (لا يعتمد غيره ما أعدّه)
insert into t values ('b', public.save_activity(null, 'c1000000-0000-0000-0000-00000000000a', 'competition', 'مسابقة التجويد', null, current_date + 3));
update t set v = public.submit_activity((v ->> 'id')::uuid, (v ->> 'version')::int) where k = 'b';
select is((select v ->> 'status' from t where k = 'b'), 'approved', 'ما أعدّه المشرف يُعتمد عند إرساله');

-- 6) لقطة التقرير المعتمد لا تتغير بعد اعتماده
reset role;
insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
values ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', date_trunc('month', current_date - 1)::date);
update public.monthly_reports set status = 'approved', approved_at = now() where circle_id = 'c1000000-0000-0000-0000-00000000000a';
select is(jsonb_array_length((select activities from public.monthly_reports where circle_id = 'c1000000-0000-0000-0000-00000000000a')), 1, 'الاعتماد يحفظ لقطة فعاليات الشهر');
update public.circle_activities set date = current_date - 1, status = 'done' where id = (select (v ->> 'id')::uuid from t where k = 'b');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(jsonb_array_length(public.circle_month_activities('c1000000-0000-0000-0000-00000000000a', current_date - 1)), 1,
  'فعالية لاحقة لا تغيّر تقريراً معتمداً');

-- 7) القراءة بالنطاق، وبانتظار إجرائي
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(jsonb_array_length(public.list_activities('c1000000-0000-0000-0000-00000000000a')), 0, 'معلم حلقة أخرى لا يرى فعالياتها');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
insert into t values ('c', public.save_activity(null, 'c1000000-0000-0000-0000-00000000000a', 'lecture', 'درس في آداب الحفظ', null, current_date + 1));
update t set v = public.submit_activity((v ->> 'id')::uuid, (v ->> 'version')::int) where k = 'c';
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select ok(public.list_activities(null) @> jsonb_build_array(jsonb_build_object('id', (select v ->> 'id' from t where k = 'c'))), 'تظهر في «بانتظار إجرائي» للمشرف');

select ok(exists (select 1 from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = 'activity' and x ->> 'link' = '/activities/' || (select v ->> 'id' from t where k = 'c')), 'وفي قائمة «بانتظار إجرائي» العامة (والعداد)');

select * from finish();
rollback;
