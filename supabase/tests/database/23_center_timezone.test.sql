-- مراجعة 2026-10-31: سريان العضوية وتكليف المعلم بتاريخ المركز المحلي (الافتراض أ1)، لا بتاريخ الخادم (UTC).
-- مركزان في طرفي التوقيت: كيريتيماتي (UTC+14) وباغو باغو (UTC-11). في أي ساعة من اليوم يختلف تاريخ أحدهما على الأقل
-- عن تاريخ UTC، فتفشل هذه التأكيدات بالمقارنة القديمة (current_date) أياً كان وقت التشغيل.
begin;
select plan(10);

create function pg_temp.local_today(p_tz text) returns date language sql as $$ select (now() at time zone p_tz)::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone, settings) values
  ('c0000000-0000-0000-0000-00000000000e', 'مركز الشرق', 'CE', 'KI', 'AUD', 'Pacific/Kiritimati', '{"allow_supervisor_manage": true}'),
  ('c0000000-0000-0000-0000-00000000000f', 'مركز الغرب', 'CF', 'AS', 'USD', 'Pacific/Pago_Pago', '{"allow_supervisor_manage": true}');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000031', 'معلم الشرق', 'teacher.east', 'staff'),
  ('a0000000-0000-0000-0000-000000000032', 'معلم الغرب', 'teacher.west', 'staff'),
  ('a0000000-0000-0000-0000-000000000033', 'معلم انتهى أمس', 'teacher.ended', 'staff'),
  ('a0000000-0000-0000-0000-000000000034', 'معلم يبدأ غداً', 'teacher.soon', 'staff');
-- الشرق: تبدأ «اليوم» بتوقيته؛ الغرب: تنتهي «اليوم» بتوقيته، وأخرى انتهت أمس، وأخرى تبدأ غداً
insert into public.center_memberships (user_id, center_id, role, valid_from, valid_to) values
  ('a0000000-0000-0000-0000-000000000031', 'c0000000-0000-0000-0000-00000000000e', 'teacher', pg_temp.local_today('Pacific/Kiritimati'), null),
  ('a0000000-0000-0000-0000-000000000032', 'c0000000-0000-0000-0000-00000000000f', 'teacher', pg_temp.local_today('Pacific/Pago_Pago') - 30, pg_temp.local_today('Pacific/Pago_Pago')),
  ('a0000000-0000-0000-0000-000000000033', 'c0000000-0000-0000-0000-00000000000f', 'teacher', pg_temp.local_today('Pacific/Pago_Pago') - 30, pg_temp.local_today('Pacific/Pago_Pago') - 1),
  ('a0000000-0000-0000-0000-000000000034', 'c0000000-0000-0000-0000-00000000000f', 'teacher', pg_temp.local_today('Pacific/Pago_Pago') + 1, null);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000e', 'c0000000-0000-0000-0000-00000000000e', 'حلقة الشرق', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000f', 'c0000000-0000-0000-0000-00000000000f', 'حلقة الغرب', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from, valid_to) values
  ('c1000000-0000-0000-0000-00000000000e', 'a0000000-0000-0000-0000-000000000031', 'main', pg_temp.local_today('Pacific/Kiritimati'), null),
  ('c1000000-0000-0000-0000-00000000000f', 'a0000000-0000-0000-0000-000000000032', 'main', pg_temp.local_today('Pacific/Pago_Pago') - 30, pg_temp.local_today('Pacific/Pago_Pago'));

-- الصلاحية بالعضوية
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000031', 'centers.read', 'c0000000-0000-0000-0000-00000000000e', 'aal1'),
  'الشرق: العضوية التي تبدأ اليوم بتوقيت المركز سارية');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000032', 'centers.read', 'c0000000-0000-0000-0000-00000000000f', 'aal1'),
  'الغرب: العضوية التي تنتهي اليوم بتوقيت المركز ما زالت سارية');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000033', 'centers.read', 'c0000000-0000-0000-0000-00000000000f', 'aal1'),
  'والتي انتهت أمس بتوقيته لم تعد سارية');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000034', 'centers.read', 'c0000000-0000-0000-0000-00000000000f', 'aal1'),
  'والتي تبدأ غداً بتوقيته لم تبدأ بعد');

-- تكليف المعلم بالحلقة (نطاق O)
select ok(private.teaches_circle_for('a0000000-0000-0000-0000-000000000031', 'c1000000-0000-0000-0000-00000000000e'),
  'الشرق: تكليف يبدأ اليوم بتوقيت المركز يمنح نطاق الحلقة');
select ok(private.teaches_circle_for('a0000000-0000-0000-0000-000000000032', 'c1000000-0000-0000-0000-00000000000f'),
  'الغرب: تكليف ينتهي اليوم بتوقيت المركز ما زال يمنحه');

-- مراكز الطاقم (Admin API) والصلاحيات الفعلية (للعرض)
select ok(exists (select 1 from private.staff_center_ids('a0000000-0000-0000-0000-000000000031') c where c = 'c0000000-0000-0000-0000-00000000000e'),
  'staff_center_ids بتوقيت المركز (الشرق)');
select ok(not exists (select 1 from private.staff_center_ids('a0000000-0000-0000-0000-000000000033')),
  'ولا تضم عضوية انتهت أمس بتوقيته (الغرب)');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000031', 'role', 'authenticated')::text, true);
select ok(private.my_effective_permissions() @> jsonb_build_array(jsonb_build_object('permission', 'centers.read', 'center_id', 'c0000000-0000-0000-0000-00000000000e')),
  'الصلاحيات الفعلية للعرض بتوقيت المركز (الشرق)');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000034', 'role', 'authenticated')::text, true);
select is(private.my_effective_permissions(), '[]'::jsonb, 'ولا شيء لعضوية تبدأ غداً بتوقيت مركزها');

select * from finish();
rollback;
