-- D303 م-3 (spec/135): حلقات المعلم عند نقله وإزالته وعودته
begin;
select plan(38);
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
create function pg_temp.main_of(n int) returns uuid language sql security definer as $$
  select user_id from public.circle_teachers where circle_id = pg_temp.ci(n) and kind = 'main' and valid_to is null $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  (pg_temp.ce(1), 'مركز أ', 'SMA', 'EG', 'EGP', 'UTC'), (pg_temp.ce(2), 'مركز ب', 'SMB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  (pg_temp.aa(1), 'مدير', 'sm.admin', 'staff'), (pg_temp.aa(2), 'مشرف أ', 'sm.sup', 'staff'),
  (pg_temp.aa(3), 'معلمة الحلقة', 'sm.t1', 'staff'), (pg_temp.aa(4), 'البديلة', 'sm.t2', 'staff'),
  (pg_temp.aa(5), 'معلمة ب', 'sm.t3', 'staff'), (pg_temp.aa(6), 'طالبة', 'sm.s1', 'student');
insert into public.user_global_roles (user_id, role) values (pg_temp.aa(1), 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  (pg_temp.aa(2), pg_temp.ce(1), 'center_supervisor', current_date - 30), (pg_temp.aa(3), pg_temp.ce(1), 'teacher', current_date - 30),
  (pg_temp.aa(4), pg_temp.ce(1), 'teacher', current_date - 30), (pg_temp.aa(5), pg_temp.ce(2), 'teacher', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  (pg_temp.ci(1), pg_temp.ce(1), 'حلقة فيها طلاب', 'hifz'), (pg_temp.ci(2), pg_temp.ce(1), 'حلقة فارغة', 'hifz'),
  (pg_temp.ci(3), pg_temp.ce(1), 'دورة فيها طلاب', 'course'), (pg_temp.ci(4), pg_temp.ce(1), 'حلقة تساعد فيها', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  (pg_temp.ci(1), pg_temp.aa(3), 'main', current_date - 20), (pg_temp.ci(2), pg_temp.aa(3), 'main', current_date - 20),
  (pg_temp.ci(3), pg_temp.aa(3), 'main', current_date - 20), (pg_temp.ci(4), pg_temp.aa(3), 'assistant', current_date - 20),
  (pg_temp.ci(4), pg_temp.aa(4), 'main', current_date - 20);
insert into public.students (id, profile_id, home_center_id) values ('51000000-0000-0000-0000-000000000001', pg_temp.aa(6), pg_temp.ce(1));
insert into public.enrollments (student_id, circle_id, start_date) select '51000000-0000-0000-0000-000000000001', pg_temp.ci(n), current_date - 10 from unnest(array[1, 3]) n;

-- ======================= المعاينة =======================
select pg_temp.login(pg_temp.aa(1));
set local role authenticated;
create temp table pv as select public.staff_move_preview(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2)) as j;
select is((select jsonb_array_length(j -> 'leaving') from pv), 4, 'كل حلقاته ودوراته في المركز');
select is((select string_agg(x ->> 'name', '|' order by x ->> 'name') from pv, jsonb_array_elements(j -> 'leaving') x where (x ->> 'needs_choice')::boolean),
  'حلقة فيها طلاب|دورة فيها طلاب', 'والاختيار يلزم لما فيه طلاب ويبقى بلا رئيسي، لا للفارغة ولا لما يساعد فيها');
select is((select j -> 'leaving' -> 0 ->> 'students' from pv), '1', 'بعدد الطلاب');
select is((select string_agg(x ->> 'name', '|' order by x ->> 'name') from pv, jsonb_array_elements(j -> 'teachers') x), 'البديلة', 'والبدلاء معلمو المركز سواه');
select is((select j -> 'returning' from pv), '[]'::jsonb, 'ولا حلقات سابقة في مركز لم تعمل فيه');

-- ======================= النقل: اختيار صريح =======================
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2))$$), 'invalid_state|staff_circles_need_choice', 'AC-TR1 لا نقل بلا اختيار');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), jsonb_build_array(jsonb_build_object('circle_id', pg_temp.ci(1), 'teacher_id', null)))$$),
  'invalid_state|staff_circles_need_choice', 'ولا باختيار لبعضها');
create function pg_temp.ch(p1 uuid, p3 uuid) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('circle_id', pg_temp.ci(1), 'teacher_id', p1), jsonb_build_object('circle_id', pg_temp.ci(3), 'teacher_id', p3)) $$;
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), pg_temp.ch(pg_temp.aa(5), null))$$),
  'invalid_state|user_is_not_teacher_in_circle_center', 'البديل من معلمي المركز');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), pg_temp.ch(pg_temp.aa(3), null))$$),
  'invalid_state|user_is_not_teacher_in_circle_center', 'وليس المنقول نفسه');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), pg_temp.ch(null, null) || jsonb_build_array(jsonb_build_object('circle_id', pg_temp.ci(4), 'teacher_id', pg_temp.aa(4))))$$),
  'invalid_state|staff_circles_changed', 'ولا بديل لحلقة لها معلم رئيسي غيره');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), pg_temp.ch(null, null) || pg_temp.ch(null, null))$$),
  'invalid_state|staff_circles_changed', 'ولا اختيار مكرر');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), '{}'::jsonb)$$), 'validation_failed', 'والاختيارات مصفوفة');
select is(pg_temp.main_of(1), pg_temp.aa(3), 'المحاولات المرفوضة لا تغيّر شيئاً');

select lives_ok($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2), pg_temp.ch(null, pg_temp.aa(4)))$$, 'النقل بعد الاختيار');
reset role;
select is(pg_temp.main_of(3), pg_temp.aa(4), 'AC-TR1 البديلة صارت رئيسية في العملية نفسها');
select is(pg_temp.main_of(1), null, 'والأخرى بلا معلم باختيار صريح');
select is((select count(*)::int from public.circle_teachers where user_id = pg_temp.aa(3) and valid_to is null), 0, 'وانتهت كل إسناداتها');
select is((select jsonb_array_length(l.meta -> 'circles') || '|' || (select x ->> 'teacher_id' from jsonb_array_elements(l.meta -> 'circles') x where x ->> 'circle_id' = pg_temp.ci(3)::text)
             from audit.audit_log l where l.action = 'staff_transferred'), '4|' || pg_temp.aa(4), 'أ-5 السجل بالحلقات والبديل');

-- ======================= العودة =======================
select pg_temp.login(pg_temp.aa(1));
set local role authenticated;
create temp table rt as select public.staff_move_preview(pg_temp.aa(3), pg_temp.ce(2), pg_temp.ce(1)) as j;
select is((select string_agg(x ->> 'name', '|' order by x ->> 'name') from rt, jsonb_array_elements(j -> 'returning') x where (x ->> 'can_restore')::boolean),
  'حلقة فارغة|حلقة فيها طلاب', 'AC-TR2 حلقاته السابقة التي بلا معلم تُعرض للاسترجاع');
select is((select x ->> 'main_teacher' from rt, jsonb_array_elements(j -> 'returning') x where not (x ->> 'can_restore')::boolean), 'البديلة', 'AC-TR3 وما صار لها معلم للعلم فقط');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(2), pg_temp.ce(1), null, array[pg_temp.ci(3)])$$), 'invalid_state|circle_has_main_teacher', 'AC-TR3 ولا تُسترجع');
select is(pg_temp.err($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(2), pg_temp.ce(1), null, array[pg_temp.ci(4)])$$), 'invalid_state|staff_circles_changed', 'ولا ما لم تكن معلمته الرئيسية');
select lives_ok($$select public.transfer_staff(pg_temp.aa(3), pg_temp.ce(2), pg_temp.ce(1), null, array[pg_temp.ci(1)])$$, 'العودة مع استرجاع واحدة');
select pg_temp.login(pg_temp.aa(3));
select is((select count(*)::int from public.enrollments where circle_id = pg_temp.ci(1)), 1, 'AC-TR2 فترى طلابها فوراً');
reset role;
select is((select valid_from from public.circle_teachers where circle_id = pg_temp.ci(1) and valid_to is null), current_date, 'من تاريخ العودة');
select is(pg_temp.main_of(2), null, 'وما لم يُختر لا يُسترجع');
select is(pg_temp.main_of(3), pg_temp.aa(4), 'AC-TR3 ومعلمة الدورة لم تتغير');

-- ======================= الإزالة ثم الإضافة: مشرف المركز =======================
select pg_temp.login(pg_temp.aa(2));
set local role authenticated;
select is(pg_temp.err($$select public.remove_staff_from_center(pg_temp.aa(3), pg_temp.ce(1))$$), 'invalid_state|staff_circles_need_choice', 'الإزالة كذلك بلا اختيار لا تتم');
select lives_ok($$select public.remove_staff_from_center(pg_temp.aa(3), pg_temp.ce(1), jsonb_build_array(jsonb_build_object('circle_id', pg_temp.ci(1), 'teacher_id', null)))$$, 'والاختيار يكفي');
select is((select string_agg(x ->> 'name', '|' order by x ->> 'name') from jsonb_array_elements(public.staff_move_preview(pg_temp.aa(3), null, pg_temp.ce(1)) -> 'returning') x where (x ->> 'can_restore')::boolean),
  'حلقة فارغة|حلقة فيها طلاب', 'وعند إضافته ثانية تُعرض حلقته التي خرج منها، والتي لم تُسترجع من قبل');
select is(pg_temp.err($$select public.add_staff_to_center(pg_temp.aa(3), pg_temp.ce(1), 'center_supervisor')$$), 'validation_failed', 'لا يُعيَّن المشرف من هنا');
select lives_ok($$select public.add_staff_to_center(pg_temp.aa(3), pg_temp.ce(1), 'teacher', array[pg_temp.ci(1)])$$, 'الإضافة مع الاسترجاع');
reset role;
select is(pg_temp.main_of(1), pg_temp.aa(3), 'عاد معلمها الرئيسي');
select is((select l.meta -> 'circles' -> 0 ->> 'circle_id' from audit.audit_log l where l.action = 'staff_removed_from_center'), pg_temp.ci(1)::text, 'أ-5 وسجل الإزالة بالحلقة');

-- ======================= الصلاحيات =======================
select pg_temp.login(pg_temp.aa(4));
set local role authenticated;
select ok(pg_temp.err($$select public.staff_move_preview(pg_temp.aa(3), pg_temp.ce(1), null)$$) like 'forbidden%', 'المعلم لا يعاين');
select ok(pg_temp.err($$select public.add_staff_to_center(pg_temp.aa(3), pg_temp.ce(2), 'teacher')$$) like 'forbidden%', 'ولا يضيف');
select pg_temp.login(pg_temp.aa(2));
select ok(pg_temp.err($$select public.staff_move_preview(pg_temp.aa(3), pg_temp.ce(1), pg_temp.ce(2))$$) like 'forbidden%', 'ومشرف المركز لا يعاين مركزاً غير مركزه');
reset role;
select ok(not has_function_privilege('authenticated', 'private.move_staff(uuid,uuid,uuid,jsonb,uuid[],boolean)', 'execute')
  and not has_function_privilege('authenticated', 'private.transfer_staff(uuid,uuid,uuid)', 'execute'), 'والمسار بلا إلزام داخلي وحده');

select * from finish();
rollback;
