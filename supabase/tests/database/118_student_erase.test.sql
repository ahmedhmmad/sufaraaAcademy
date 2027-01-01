-- spec/94: مسح الطالب نهائياً بطلبه (students.erase): مدير النظام وحده، بسبب ومَن طلب وكتابة الاسم؛
-- يُحذف كل ما يخصه، ويبقى «بديل» بلا اسم إن كانت له شهادة صادرة أو مكافأة معتمدة؛ وتُحجب قيم التدقيق؛ واختبار تغطية المراجع.
begin;
select plan(26);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;
-- المسار الكامل: تفويض بحساب المدير ثم المطالبة والإنهاء (كما يفعل الخادم بعد حذف حساب Auth)
create function pg_temp.erase(p_student uuid, p_name text, p_key uuid) returns jsonb language plpgsql as $$
declare
  v_payload jsonb;
  v_auth jsonb;
begin
  v_payload := jsonb_build_object('student_id', p_student, 'user_id', (select profile_id from public.students where id = p_student),
                                  'reason', 'طلب ولي الأمر كتابياً', 'requested_by', 'guardian', 'confirm_name', p_name);
  perform pg_temp.login('a0000000-0000-0000-0000-000000000001');
  set local role authenticated;
  v_auth := public.authorize_admin_action('students.erase', null, v_payload, p_key);
  reset role;
  perform private.claim_admin_intent((v_auth ->> 'intent_id')::uuid, 'a0000000-0000-0000-0000-000000000001', v_payload);
  return private.finish_admin_intent((v_auth ->> 'intent_id')::uuid, '{}'::jsonb);
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone, birth_date) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'secretary.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'زيد المسحوب', 'student.a', 'student', '+201000000011', '2015-01-01'),
  ('a0000000-0000-0000-0000-000000000012', 'عمرو الباقي', 'student.b', 'student', null, null),
  ('a0000000-0000-0000-0000-000000000013', 'بكر المكافأ', 'student.c', 'student', null, null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي أمر زيد', 'guardian.a', 'guardian', null, null);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 20);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 20),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 20),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', current_date - 20);
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
select s, 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date - 1, 'present', 'a0000000-0000-0000-0000-000000000003'
  from unnest(array['51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000003']::uuid[]) s;
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters)
select s, 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
       'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date - 1, 'review', 1
  from unnest(array['51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002']::uuid[]) s;
insert into public.student_rewards (student_id, center_id, reason, amount, currency, status, proposed_by) values
  ('51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'مكافأة ختم', 50, 'EGP', 'paid', 'a0000000-0000-0000-0000-000000000001'),
  ('51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'مقترحة', 20, 'EGP', 'proposed', 'a0000000-0000-0000-0000-000000000001');

-- ---------------------------------------------------------------- الصلاحية والتحقق
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000002'::uuid, 'aal2', 'students.erase', null,
  '{"student_id":"51000000-0000-0000-0000-000000000001","user_id":"a0000000-0000-0000-0000-000000000011","reason":"طلب","requested_by":"guardian","confirm_name":"زيد المسحوب"}'::jsonb),
  'forbidden:students.erase', 'السكرتير لا يمسح');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal2', 'students.erase', null,
  '{"student_id":"51000000-0000-0000-0000-000000000001","user_id":"a0000000-0000-0000-0000-000000000011","reason":"طلب","requested_by":"guardian","confirm_name":"زيد"}'::jsonb),
  'validation:confirm_name', 'الاسم المكتوب يجب أن يطابق');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal2', 'students.erase', null,
  '{"student_id":"51000000-0000-0000-0000-000000000001","user_id":"a0000000-0000-0000-0000-000000000011","reason":"","requested_by":"guardian","confirm_name":"زيد المسحوب"}'::jsonb),
  'validation:reason', 'السبب إلزامي');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal2', 'students.erase', null,
  '{"student_id":"51000000-0000-0000-0000-000000000001","user_id":"a0000000-0000-0000-0000-000000000012","reason":"طلب ولي الأمر","requested_by":"guardian","confirm_name":"زيد المسحوب"}'::jsonb),
  'validation:user_id', 'حساب Auth المحذوف هو حساب الطالب نفسه');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal2', 'users.disable', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"سبب كافٍ"}'::jsonb), null, 'بقية العمليات تُفوَّض للأصل');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.student_erase_preview('51000000-0000-0000-0000-000000000001')$$),
  'forbidden|student_erase_admin_only', 'المعاينة للمدير وحده');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.student_erase_preview('51000000-0000-0000-0000-000000000001') ->> 'attendance')::int, 1, 'المعاينة تعدّ الحضور');
select is(jsonb_array_length(public.student_erase_preview('51000000-0000-0000-0000-000000000001') -> 'orphan_guardians'), 1,
  'وتذكر ولي الأمر الذي لن يبقى له ابن');
reset role;

-- ---------------------------------------------------------------- مسح طالب بلا استثناءات: لا يبقى منه شيء
select is((pg_temp.erase('51000000-0000-0000-0000-000000000001', 'زيد المسحوب', '20000000-0000-0000-0000-000000000001') ->> 'stub_kept')::boolean,
  false, 'مُسح بلا بديل');
select is((select count(*)::int from public.students where id = '51000000-0000-0000-0000-000000000001'), 0, 'صف الطالب حُذف');
select is((select count(*)::int from public.profiles where id = 'a0000000-0000-0000-0000-000000000011'), 0, 'وملفه');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'وتسجيلاته');
select is((select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'وحضوره');
select is((select count(*)::int from public.student_work where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'وأعماله');
select is((select count(*)::int from public.guardian_students where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'وربطه بولي أمره');
select is((select count(*)::int from public.profiles where id = 'a0000000-0000-0000-0000-000000000021'), 1, 'وولي الأمر لا يُحذف تلقائياً');
select is((select count(*)::int from public.student_attendance), 2, 'وسجلات غيره باقية');
select is((select count(*)::int from audit.audit_values v join audit.audit_log a on a.id = v.audit_id and a.at = v.at
            where v.redacted_at is null and (v.old::text like '%زيد المسحوب%' or v.new::text like '%زيد المسحوب%')), 0,
  'اسمه لم يبقَ في قيم التدقيق');
select is((select count(*)::int from audit.audit_log where action = 'student_erased' and entity_id = '51000000-0000-0000-0000-000000000001'
            and meta ->> 'reason' = 'طلب ولي الأمر كتابياً' and meta::text not like '%زيد%'), 1, 'سطر تدقيق بالسبب بلا اسم');
select is((select count(*)::int from private.admin_intents where operation = 'students.erase' and payload ? 'confirm_name'), 0,
  'الاسم المكتوب للتأكيد لا يبقى في النية');

-- ---------------------------------------------------------------- مسح طالب له مكافأة مدفوعة: بديل بلا اسم
select is((pg_temp.erase('51000000-0000-0000-0000-000000000003', 'بكر المكافأ', '20000000-0000-0000-0000-000000000002') ->> 'stub_kept')::boolean,
  true, 'له مكافأة مدفوعة: يبقى بديل');
select ok((select p.full_name = 'طالب محذوف' and p.username is null and p.phone is null and p.pseudonymized_at is not null and not p.active
             and s.status = 'left'
             from public.students s join public.profiles p on p.id = s.profile_id where s.id = '51000000-0000-0000-0000-000000000003'),
  'البديل بلا اسم ولا بيانات، وخارج القوائم');
select is((select count(*)::int from public.student_rewards where student_id = '51000000-0000-0000-0000-000000000003'), 1,
  'المكافأة المدفوعة باقية والمقترحة حُذفت');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal2', 'students.erase', null,
  '{"student_id":"51000000-0000-0000-0000-000000000003","user_id":"a0000000-0000-0000-0000-000000000013","reason":"طلب ثان","requested_by":"guardian","confirm_name":"طالب محذوف"}'::jsonb),
  'forbidden:already_erased', 'لا يُمسح مرتين');

-- ---------------------------------------------------------------- تغطية المراجع: أي جدول جديد يشير إلى الطالب يجب أن يُذكر في erase_student
select is(
  (select coalesce(string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ' order by 1), '')
     from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f' and c.confrelid in ('public.students'::regclass, 'public.enrollments'::regclass, 'public.student_work'::regclass)
      and (c.conrelid::regclass::text || '.' || a.attname) not in (
        'guardian_students.student_id', 'enrollments.student_id', 'student_work.student_id', 'student_progress.student_id',
        'student_juz_completions.student_id', 'student_attendance.student_id', 'weekly_attendance.student_id', 'exam_candidates.student_id', 'exam_results.student_id',
        'student_details.student_id', 'monthly_report_rows.student_id', 'course_grades.student_id', 'course_results.student_id',
        'course_feedback.student_id', 'certificates.student_id', 'student_rewards.student_id', 'student_program_progress.student_id',
        'enrollment_program_log.student_id', 'transfer_requests.student_id', 'activity_honorees.student_id', 'student_month_plans.student_id',
        'guardian_wa_queue.student_id', 'student_position_marks.student_id', 'private.learning_bookings.student_id',
        'private.learning_applications.student_id', 'enrollment_program_log.enrollment_id', 'transfer_requests.from_enrollment_id',
        'private.learning_subscription_periods.enrollment_id', 'private.learning_bookings.enrollment_id', 'student_work.fulfills_id',
        'student_work_revisions.work_id', 'private.circle_deleted_enrollments.enrollment_id',
        -- D237: تُحذف تتابعياً مع التسجيل والطالب، وقيم تدقيقها تُحجب بـ student_id
        'enrollment_program_periods.enrollment_id', 'enrollment_program_periods.student_id',
        -- D243: سجل حالة التسجيل يُحذف تتابعياً مع التسجيل والطالب
        'enrollment_state_log.enrollment_id', 'enrollment_state_log.student_id',
        -- D250: اختبارات البرامج تُحذف تتابعياً، و«التسجيل الذي أنهاه النجاح» يُحذف مع course_results قبل التسجيلات
        'program_exam_results.enrollment_id', 'program_exam_results.student_id', 'course_results.passed_enrollment_id',
        -- spec/107: يُفرَّغ (on delete set null)، وصفوف المختبَر نفسها تُمسح مع exam_candidates.student_id
        'exam_candidates.enrollment_id')),
  '', 'كل مرجع إلى الطالب أو تسجيلاته أو أعماله مغطى في erase_student');
-- مراجع ملفه (profiles) التي قد تخص طالباً: المغطاة في erase_student، وغيرها خاص بالموظفين (يُراجع عند الإضافة)
select is(
  (select coalesce(string_agg(c.conrelid::regclass::text || '.' || a.attname, ', ' order by 1), '')
     from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f' and c.confrelid = 'public.profiles'::regclass
      and (c.conrelid::regclass::text || '.' || a.attname) not in (
        -- مغطاة في erase_student
        'students.profile_id', 'consents.subject_id', 'consents.given_by', 'notifications.user_id', 'devices.user_id',
        'user_signals.user_id', 'user_permission_grants.user_id', 'user_permission_denials.user_id', 'user_screen_overrides.user_id',
        'center_memberships.user_id', 'letter_recipients.user_id', 'private.learning_whatsapp_preferences.profile_id',
        -- للموظفين والمنفِّذين فقط (لا يكون فيها طالب)
        'user_global_roles.user_id', 'circle_teachers.user_id', 'guardian_students.guardian_id', 'teacher_attendance.user_id',
        'student_work.teacher_id', 'exams.approved_by', 'exams.examiner_id', 'staff_details.user_id', 'signatories.user_id',
        'certificates.approved_by', 'employee_advances.user_id', 'employee_compensation.user_id', 'payroll_items.user_id',
        'pay_lines.user_id', 'center_group_amirs.user_id', 'letter_signers.user_id', 'letter_recipients.wa_sent_by',
        'user_signatures.user_id', 'user_signatures.disabled_by', 'transfer_requests.from_decided_by', 'transfer_requests.requested_by',
        'transfer_requests.decided_by', 'private.sync_ops.user_id', 'sync_rejections.user_id', 'sync_rejections.handled_by',
        'circle_activities.teacher_done_by', 'circle_activities.decided_by', 'circle_activities.supervisor_done_by',
        'guardian_wa_queue.requested_by', 'private.learning_slots.teacher_id', 'private.learning_teams_hosts.teacher_id',
        'private.learning_meeting_hosts.teacher_id', 'finance_voucher_reversals.reversed_by', 'finance_academy_transfers.entered_by',
        'finance_academy_transfer_reversals.reversed_by', 'finance_academy_receipt_reversals.reversed_by',
        'private.rakeeza_settings.key_set_by', 'private.rakeeza_runs.started_by', 'private.rakeeza_conflicts.resolved_by',
        -- spec/107: لجنة الاختبار واعتماد مشرف المركز
        'exam_committee.user_id', 'certificates.center_approved_by', 'exams.center_approved_by', 'certificate_versions.replaced_by',
        -- spec/118: معاينة «عرض ك» للموظفين وحدهم
        'private.view_as_sessions.admin_id', 'private.view_as_sessions.target_id',
        -- spec/121: واتساب الطاقم (المشغّل يقصره على الموظفين)
        'staff_wa_queue.user_id', 'monthly_report_reminders.user_id',
        -- spec/125: طلب الدورة من المعلم (موظف)
        'course_requests.teacher_id',
        -- spec/131: رسائل الواتساب (المستخدم فيها عامل؛ ورسائل أولياء الأمور بـstudent_ids وتمحوها erase_student)
        'wa_templates.updated_by', 'wa_campaigns.created_by', 'wa_messages.user_id')),
  '', 'كل مرجع إلى ملف المستخدم مصنَّف (يُمسح مع الطالب أو خاص بالموظفين)');

select * from finish();
rollback;
