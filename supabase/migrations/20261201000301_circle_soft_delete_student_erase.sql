-- spec/94 (بطلب المالك 2026-12-01، يعدّل D113 وD115 وspec/08 §6):
--   1) حذف ناعم للحلقة أو الدورة لمدير النظام وحده، بطلابها أو بدونهم: تُنهى تسجيلاتها النشطة (وتُحفظ قائمتها للاستعادة)،
--      وتبقى سجلاتها كلها في القاعدة، وتختفي من القوائم (active=false وarchived_at كالأرشفة، وdeleted_at يخرجها من الأرشيف).
--      ومن «المحذوفات»: استعادة (تعود موقوفة مؤرشفة بتسجيلاتها) أو حذف نهائي (delete_circle القائمة بالقسر).
--   2) إيقاف الحلقة بطلابها لمدير النظام: التسجيلات تبقى كما هي (مجمّدة).
--   3) مسح الطالب نهائياً بطلبه (students.erase، مدير النظام وحده، عبر admin_intents لحذف حساب Auth):
--      يُحذف كل ما يخصه، وتبقى الشهادات الصادرة والمكافآت المعتمدة/المدفوعة بلا اسمه (صف بديل «طالب محذوف»)،
--      وتُحجب قيم التدقيق الخاصة به (D197)، وتُعلَّم روابط الركيزة «متخطاة» كي لا تعيده المزامنة.

-- ================================================================ 1) الحذف الناعم للحلقة
alter table public.circles
  add column deleted_at timestamptz,
  add column deleted_by uuid,
  add column delete_reason text check (char_length(delete_reason) <= 500),
  add constraint circles_deleted_is_archived check (deleted_at is null or (archived_at is not null and not active));

-- التسجيلات التي أنهاها الحذف الناعم: تُعاد كما كانت عند الاستعادة
create table private.circle_deleted_enrollments (
  circle_id uuid not null references public.circles (id) on delete cascade,
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  primary key (circle_id, enrollment_id)
);
revoke all on private.circle_deleted_enrollments from public, anon, authenticated;

create function private.soft_delete_circle(p_circle uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_n int;
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'admin', 'reason', 'circle_delete_admin_only'));
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  if c.deleted_at is not null then return to_jsonb(c); end if;

  insert into private.circle_deleted_enrollments (circle_id, enrollment_id)
  select c.id, e.id from public.enrollments e where e.circle_id = c.id and e.status = 'active';
  get diagnostics v_n = row_count;
  update public.enrollments set status = 'ended', end_date = greatest(start_date, current_date)
   where circle_id = c.id and status = 'active';

  update public.circles set active = false, archived_at = coalesce(archived_at, now()),
         deleted_at = now(), deleted_by = (select auth.uid()), delete_reason = btrim(p_reason)
   where id = c.id returning * into c;
  return to_jsonb(c) || jsonb_build_object('ended_enrollments', v_n);
end
$$;

create function private.restore_deleted_circle(p_circle uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_back int := 0;
  v_skipped int := 0;
  r record;
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'admin', 'reason', 'circle_delete_admin_only'));
  end if;
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  if c.deleted_at is null then return to_jsonb(c); end if;

  -- تعود موقوفة مؤرشفة؛ والمدير يعيد تفعيلها من الأرشيف إن أراد
  update public.circles set deleted_at = null, deleted_by = null, delete_reason = null where id = c.id returning * into c;
  for r in
    select e.id, e.student_id, s.status as student_status
      from private.circle_deleted_enrollments d
      join public.enrollments e on e.id = d.enrollment_id
      join public.students s on s.id = e.student_id
     where d.circle_id = c.id and e.status = 'ended'
  loop
    if r.student_status = 'active'
       and not exists (select 1 from public.enrollments x where x.student_id = r.student_id and x.circle_id = c.id and x.status = 'active') then
      update public.enrollments set status = 'active', end_date = null where id = r.id;
      v_back := v_back + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;
  delete from private.circle_deleted_enrollments where circle_id = c.id;
  return to_jsonb(c) || jsonb_build_object('restored_enrollments', v_back, 'skipped_enrollments', v_skipped);
end
$$;

-- المحذوفات: للمدير وحده، بعدد ما بقي محفوظاً من سجلاتها
create function private.deleted_circles() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'admin', 'reason', 'circle_delete_admin_only'));
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id, 'name', c.name, 'type', c.type, 'center', ce.name, 'deleted_at', c.deleted_at,
      'deleted_by', p.full_name, 'reason', c.delete_reason,
      'students', (select count(*) from private.circle_deleted_enrollments d where d.circle_id = c.id),
      'attendance', (select count(*) from public.student_attendance a where a.circle_id = c.id),
      'work', (select count(*) from public.student_work w where w.circle_id = c.id),
      'reports', (select count(*) from public.monthly_reports m where m.circle_id = c.id),
      'exams', (select count(*) from public.exams x where x.circle_id = c.id
                  or x.course_id in (select co.id from public.courses co where co.circle_id = c.id))
    ) order by c.deleted_at desc)
    from public.circles c
    join public.centers ce on ce.id = c.center_id
    left join public.profiles p on p.id = c.deleted_by
    where c.deleted_at is not null), '[]'::jsonb);
end
$$;

create function public.soft_delete_circle(p_circle uuid, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.soft_delete_circle(p_circle, p_reason) $$;
create function public.restore_deleted_circle(p_circle uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.restore_deleted_circle(p_circle) $$;
create function public.deleted_circles() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.deleted_circles() $$;
revoke all on function private.soft_delete_circle(uuid, text), public.soft_delete_circle(uuid, text),
  private.restore_deleted_circle(uuid), public.restore_deleted_circle(uuid),
  private.deleted_circles(), public.deleted_circles() from public, anon;
grant execute on function private.soft_delete_circle(uuid, text), public.soft_delete_circle(uuid, text),
  private.restore_deleted_circle(uuid), public.restore_deleted_circle(uuid),
  private.deleted_circles(), public.deleted_circles() to authenticated;

-- المحذوفة لا تُستعاد من الأرشيف ولا تُفعَّل من نموذج التعديل: من «المحذوفات» وحدها
alter function private.archive_circle(uuid, boolean) rename to archive_circle_base;
create function private.archive_circle(p_circle uuid, p_archive boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from public.circles where id = p_circle and deleted_at is not null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_deleted'));
  end if;
  return private.archive_circle_base(p_circle, p_archive);
end
$$;
revoke all on function private.archive_circle_base(uuid, boolean) from public, anon, authenticated;
revoke all on function private.archive_circle(uuid, boolean) from public, anon;
grant execute on function private.archive_circle(uuid, boolean) to authenticated;

-- ================================================================ 2) إيقاف الحلقة بطلابها (المدير) + منع تفعيل المحذوفة
create or replace function private.upsert_circle(
  p_id uuid, p_center uuid, p_name text, p_type text, p_gender text, p_level text,
  p_schedule jsonb, p_capacity int, p_active boolean, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  if p_id is null then
    if p_type not in ('hifz', 'course') or p_center is null then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('center', 'type')));
    end if;
    if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
    -- الإنشاء الحر (بلا برنامج) للأدوار العامة فقط؛ مشرف المركز ينشئ من البرامج المسموحة لمركزه (create_circle_from_program)
    if not private.has_permission('circles.manage', null, p_type) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage', 'reason', 'circle_requires_program'));
    end if;
    begin
      insert into public.circles (center_id, name, type, gender, level, schedule, capacity, active)
      values (p_center, btrim(p_name), p_type, coalesce(p_gender, 'mixed'), nullif(btrim(p_level), ''),
              coalesce(p_schedule, '{}'::jsonb), p_capacity, coalesce(p_active, true))
      returning * into c;
    exception
      when unique_violation then
        perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
      when check_violation or not_null_violation then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity')));
    end;
    return to_jsonb(c);
  end if;

  select * into c from public.circles where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  perform private.check_version(p_expected_version, c.version);
  if c.deleted_at is not null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_deleted'));
  end if;
  if (p_center is not null and p_center <> c.center_id) or (p_type is not null and p_type <> c.type) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_center_and_type_are_immutable'));
  end if;
  -- إيقاف الحلقة يتطلب إنهاء تسجيلاتها أولاً (لا يضيع طالب بصمت)؛ ومدير النظام يوقفها بطلابها فتبقى تسجيلاتهم مجمّدة (spec/94)
  if p_active is false and c.active and not private.is_system_admin()
     and exists (select 1 from public.enrollments e where e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_active_enrollments'));
  end if;
  -- خفض السعة تحت عدد المسجلين مرفوض
  if p_capacity is not null and p_capacity < (select count(*) from public.enrollments e where e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'capacity_below_active_enrollments'));
  end if;
  begin
    update public.circles set
      name = coalesce(btrim(p_name), name),
      gender = coalesce(p_gender, gender),
      level = case when p_level is null then level else nullif(btrim(p_level), '') end,
      schedule = coalesce(p_schedule, schedule),
      capacity = coalesce(p_capacity, capacity),
      active = coalesce(p_active, active),
      archived_at = case when p_active is false and active then now() when p_active is true then null else archived_at end
    where id = p_id returning * into c;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity')));
  end;
  return to_jsonb(c);
end
$$;

-- ================================================================ 3) مسح الطالب نهائياً بطلبه
-- ما سيُمسح وما سيُستثنى، قبل التأكيد (للمدير وحده)
create function private.student_erase_preview(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  s public.students;
  p public.profiles;
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.erase', 'reason', 'student_erase_admin_only'));
  end if;
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  select * into p from public.profiles where id = s.profile_id;
  return jsonb_build_object(
    'student_id', s.id, 'name', p.full_name, 'erased', p.pseudonymized_at is not null,
    'enrollments', (select count(*) from public.enrollments where student_id = s.id),
    'attendance', (select count(*) from public.student_attendance where student_id = s.id),
    'work', (select count(*) from public.student_work where student_id = s.id),
    'exams', (select count(*) from public.exam_results where student_id = s.id),
    'course_results', (select count(*) from public.course_results where student_id = s.id),
    'report_rows', (select count(*) from public.monthly_report_rows where student_id = s.id),
    'kept_certificates', (select count(*) from public.certificates where student_id = s.id and status in ('issued', 'revoked')),
    'kept_rewards', (select count(*) from public.student_rewards where student_id = s.id and status in ('approved', 'paid')),
    -- أولياء أمر لن يبقى لهم ابن بعد المسح: يُعرض على المدير حذف حساباتهم (D166) ولا تُحذف تلقائياً
    'orphan_guardians', coalesce((
      select jsonb_agg(jsonb_build_object('user_id', g.guardian_id, 'name', gp.full_name))
        from public.guardian_students g join public.profiles gp on gp.id = g.guardian_id
       where g.student_id = s.id and gp.account_kind = 'guardian' and gp.archived_at is null
         and not exists (select 1 from public.guardian_students o where o.guardian_id = g.guardian_id and o.student_id <> s.id)), '[]'::jsonb));
end
$$;
create function public.student_erase_preview(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.student_erase_preview(p_student) $$;
revoke all on function private.student_erase_preview(uuid), public.student_erase_preview(uuid) from public, anon;
grant execute on function private.student_erase_preview(uuid), public.student_erase_preview(uuid) to authenticated;

-- حجب قيم التدقيق لكل ما يخص الطالب (D197): بمعرفه أو معرف ملفه في الصف، أو صفاً من صفوفه المحذوفة
create function private.redact_student_audit(p_student uuid, p_profile uuid, p_ids text[]) returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_n int;
  k text[] := array[p_student::text, p_profile::text];
begin
  perform set_config('audit.values_maintenance', 'on', true);
  update audit.audit_values v set
    old = (select jsonb_object_agg(x, to_jsonb('محجوب'::text)) from jsonb_object_keys(v.old) x),
    new = (select jsonb_object_agg(x, to_jsonb('محجوب'::text)) from jsonb_object_keys(v.new) x),
    redacted_at = now()
  from audit.audit_log a
  where a.id = v.audit_id and a.at = v.at and v.redacted_at is null
    and (a.entity_id = any (k) or a.entity_id = any (p_ids)
         or coalesce(v.old, '{}') ->> 'student_id' = p_student::text or coalesce(v.new, '{}') ->> 'student_id' = p_student::text
         or coalesce(v.old, '{}') ->> 'profile_id' = p_profile::text or coalesce(v.new, '{}') ->> 'profile_id' = p_profile::text
         or coalesce(v.old, '{}') ->> 'subject_id' = p_profile::text or coalesce(v.new, '{}') ->> 'subject_id' = p_profile::text
         or coalesce(v.old, '{}') ->> 'user_id' = p_profile::text or coalesce(v.new, '{}') ->> 'user_id' = p_profile::text);
  get diagnostics v_n = row_count;
  perform set_config('audit.values_maintenance', 'off', true);
  return v_n;
end
$$;
revoke all on function private.redact_student_audit(uuid, uuid, text[]) from public, anon, authenticated;

-- المسح نفسه (يُستدعى من finish_admin_intent بعد حذف حساب Auth)
create function private.erase_student(p_student uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_profile uuid;
  v_enr uuid[];
  v_att uuid[];
  v_work uuid[];
  v_ids text[];
  v_kept_cert int;
  v_kept_reward int;
  v_stub boolean;
  v_redacted int;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  v_profile := s.profile_id;

  select coalesce(array_agg(id), '{}') into v_enr from public.enrollments where student_id = s.id;
  select coalesce(array_agg(id), '{}') into v_att from public.student_attendance where student_id = s.id;
  select coalesce(array_agg(id), '{}') into v_work from public.student_work where student_id = s.id;

  -- الركيزة: لا تعيده المزامنة (الرابط «متخطى» بلا بيانات)، وتعارضاته تُحذف
  update private.rakeeza_links set status = 'skipped', sufraa_id = null, data = jsonb_build_object('erased', true), updated_at = now()
   where (kind = 'student' and sufraa_id = s.id)
      or (kind = 'enrollment' and sufraa_id = any (v_enr))
      or (kind = 'attendance' and sufraa_id = any (v_att));
  delete from private.rakeeza_conflicts where sufraa_id = s.id or sufraa_id = any (v_att);

  -- التعلّم
  delete from private.learning_whatsapp_jobs where student_id = s.id;
  delete from private.learning_subscription_periods where enrollment_id = any (v_enr);
  delete from private.learning_bookings where student_id = s.id or enrollment_id = any (v_enr);
  delete from private.learning_applications where student_id = s.id;
  delete from private.learning_whatsapp_preferences where profile_id = v_profile;

  -- السجلات التعليمية
  delete from public.transfer_requests where student_id = s.id or from_enrollment_id = any (v_enr);
  delete from public.enrollment_program_log where student_id = s.id or enrollment_id = any (v_enr);
  update public.student_work set fulfills_id = null where fulfills_id = any (v_work) and student_id <> s.id;
  update public.student_work set fulfills_id = null where student_id = s.id and fulfills_id is not null;
  delete from public.student_work_revisions where student_id = s.id or work_id = any (v_work);
  delete from public.student_work where student_id = s.id;
  delete from public.student_attendance where student_id = s.id;
  delete from public.student_progress where student_id = s.id;
  delete from public.student_program_progress where student_id = s.id;
  delete from public.student_juz_completions where student_id = s.id;
  delete from public.student_position_marks where student_id = s.id;
  delete from public.student_month_plans where student_id = s.id;
  delete from public.exam_results where student_id = s.id;
  delete from public.exam_candidates where student_id = s.id;
  delete from public.course_grades where student_id = s.id;
  delete from public.course_results where student_id = s.id;
  delete from public.course_feedback where student_id = s.id;
  delete from public.monthly_report_rows where student_id = s.id;
  delete from public.activity_honorees where student_id = s.id;
  delete from public.enrollments where student_id = s.id;

  -- الأهل والتواصل والبيانات الشخصية
  delete from public.guardian_wa_queue where student_id = s.id;
  delete from public.guardian_students where student_id = s.id;
  delete from public.student_details where student_id = s.id;
  delete from public.consents where subject_id = v_profile or given_by = v_profile;
  delete from public.notifications where user_id = v_profile;
  delete from public.devices where user_id = v_profile;
  delete from public.user_signals where user_id = v_profile;
  delete from public.user_permission_grants where user_id = v_profile;
  delete from public.user_permission_denials where user_id = v_profile;
  delete from public.user_screen_overrides where user_id = v_profile;
  delete from public.center_memberships where user_id = v_profile;
  delete from public.letter_recipients where user_id = v_profile;
  delete from public.student_import_review where resolution::text like '%' || s.id::text || '%' or resolution::text like '%' || v_profile::text || '%';

  -- الاستثناءان (spec/08): الشهادات الصادرة (والملغاة بعد صدورها) والمكافآت المعتمدة/المدفوعة تبقى بلا اسمه
  update public.certificates set replaces_id = null
   where replaces_id in (select id from public.certificates where student_id = s.id and status not in ('issued', 'revoked'));
  delete from public.certificates where student_id = s.id and status not in ('issued', 'revoked');
  update public.certificates set public_name_hidden = true where student_id = s.id;
  delete from public.student_rewards where student_id = s.id and status not in ('approved', 'paid');
  select count(*) into v_kept_cert from public.certificates where student_id = s.id;
  select count(*) into v_kept_reward from public.student_rewards where student_id = s.id;

  v_stub := v_kept_cert + v_kept_reward > 0;
  if not v_stub then
    begin
      delete from public.students where id = s.id;
      delete from public.profiles where id = v_profile;
    exception when foreign_key_violation then
      -- مرجع لم يُحسب له حساب: يبقى بديل بلا بيانات بدل أن يفشل المسح (واختبار التغطية يكشفه)
      v_stub := true;
    end;
  end if;
  if v_stub then
    update public.students set status = 'left', left_at = coalesce(left_at, current_date), initial_level = null,
           birth_place = null, pending_identity = false
     where id = s.id;
    update public.profiles set full_name = 'طالب محذوف', username = null, phone = null, email = null, gender = null,
           birth_date = null, national_id_enc = null, national_id_last4 = null, national_id_hash = null, photo_path = null,
           honorific = null, active = false, must_change_password = false,
           archived_at = coalesce(archived_at, now()), pseudonymized_at = now()
     where id = v_profile;
  end if;

  v_ids := array(select unnest(v_enr)::text union all select unnest(v_att)::text union all select unnest(v_work)::text);
  v_redacted := private.redact_student_audit(s.id, v_profile, v_ids);
  return jsonb_build_object('student_id', s.id, 'stub_kept', v_stub, 'kept_certificates', v_kept_cert,
                            'kept_rewards', v_kept_reward, 'redacted_audit_values', v_redacted);
end
$$;
revoke all on function private.erase_student(uuid) from public, anon, authenticated;

-- العملية الإدارية students.erase (بتغليف الدالتين القائمتين كما في D166)
alter table private.admin_intents drop constraint admin_intents_operation_check;
alter table private.admin_intents add constraint admin_intents_operation_check check (operation in (
  'users.create', 'users.disable', 'users.enable', 'users.reset_password', 'users.reset_mfa',
  'users.change_username', 'devices.revoke', 'users.delete', 'students.erase'));

alter function private.admin_op_check(uuid, text, text, uuid, jsonb) rename to admin_op_check_d229;
alter function private.finish_admin_intent(uuid, jsonb) rename to finish_admin_intent_d166;

create function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_student uuid;
  v_profile uuid;
begin
  if p_op <> 'students.erase' then
    return private.admin_op_check_d229(p_actor, p_aal, p_op, p_center, p_payload);
  end if;
  if not exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role = 'admin') then
    return 'forbidden:students.erase';
  end if;
  v_student := nullif(p_payload ->> 'student_id', '')::uuid;
  select profile_id into v_profile from public.students where id = v_student;
  if v_profile is null then return 'not_found'; end if;
  -- user_id = ملف الطالب = حساب Auth الذي يُحذف (يُحسب هنا لا من العميل)
  if (p_payload ->> 'user_id') is distinct from v_profile::text then return 'validation:user_id'; end if;
  if exists (select 1 from public.profiles where id = v_profile and pseudonymized_at is not null) then return 'forbidden:already_erased'; end if;
  if char_length(btrim(coalesce(p_payload ->> 'reason', ''))) < 3 then return 'validation:reason'; end if;
  if coalesce(p_payload ->> 'requested_by', '') not in ('student', 'guardian') then return 'validation:requested_by'; end if;
  if btrim(coalesce(p_payload ->> 'confirm_name', '')) is distinct from
     (select btrim(full_name) from public.profiles where id = v_profile) then
    return 'validation:confirm_name';
  end if;
  return null;
end
$$;

create function private.finish_admin_intent(p_intent uuid, p_result jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  v_student uuid;
  v_center uuid;
  v_out jsonb;
begin
  select * into v from private.admin_intents where id = p_intent for update;
  if not found or v.status <> 'executing' then
    perform private.raise_error('invalid_state');
  end if;
  if v.operation <> 'students.erase' then
    return private.finish_admin_intent_d166(p_intent, p_result);
  end if;
  perform private.act_as(v.actor_id);
  v_student := nullif(v.payload ->> 'student_id', '')::uuid;
  select home_center_id into v_center from public.students where id = v_student;
  v_out := private.erase_student(v_student);
  -- سطر تدقيق بلا اسم: السبب ومن طلب ومن نفّذ وما استُثني
  perform audit.log('student_erased', 'students', v_student::text, v_center, null,
                    jsonb_build_object('requested_by', v.payload ->> 'requested_by', 'reason', v.payload ->> 'reason')
                    || (v_out - 'student_id'));
  -- الاسم المكتوب للتأكيد لا يبقى في النية المحفوظة
  update private.admin_intents set status = 'succeeded', completed_at = now(), result = p_result || v_out,
         payload = payload - 'confirm_name'
   where id = p_intent;
  return p_result || v_out;
end
$$;

revoke all on function private.admin_op_check(uuid, text, text, uuid, jsonb), private.admin_op_check_d229(uuid, text, text, uuid, jsonb),
  private.finish_admin_intent(uuid, jsonb), private.finish_admin_intent_d166(uuid, jsonb) from public, anon, authenticated;
grant execute on function private.finish_admin_intent(uuid, jsonb), private.finish_admin_intent_d166(uuid, jsonb) to service_role;
