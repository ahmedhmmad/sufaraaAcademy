-- spec/101: الرصد الأسبوعي للحلقة أو الدورة.
-- الإنجاز (حفظ/مراجعة/تثبيت/قراءة) يُسجَّل في student_work نفسه بتاريخ نهاية الأسبوع، فتبقى الحسابات والتقارير واحدة.
-- الحضور الأسبوعي (عدد أيام الحضور والغياب) في weekly_attendance.

alter table public.circles
  add column recording_mode text not null default 'daily' check (recording_mode in ('daily', 'weekly')),
  add column recording_mode_since date;

create table public.weekly_attendance (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  week_start date not null,
  week_end date not null,
  days_present smallint not null check (days_present between 0 and 7),
  days_absent smallint not null check (days_absent between 0 and 7),
  note text check (char_length(note) <= 500),
  entered_by uuid not null,
  entered_at timestamptz not null default now(),
  client_op_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (week_end = week_start + 6),
  check (days_present + days_absent <= 7),
  unique (student_id, circle_id, week_end)
);
create index weekly_attendance_circle_idx on public.weekly_attendance (circle_id, week_end desc);
create unique index weekly_attendance_op on public.weekly_attendance (entered_by, client_op_id, student_id) where client_op_id is not null;
alter table public.weekly_attendance enable row level security;
alter table public.weekly_attendance force row level security;

create policy weekly_attendance_read on public.weekly_attendance for select to authenticated
  using (private.has_student_perm('attendance.read', student_id) or private.has_circle_perm('recitation.write', circle_id));

-- الطوابع والإصدار والتدقيق كبقية جداول العمل
create trigger weekly_attendance_stamp before insert or update on public.weekly_attendance
  for each row execute function private.stamp();
create trigger weekly_attendance_audit after insert or update or delete on public.weekly_attendance
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------- تغيير وضع الرصد
create function private.set_circle_recording_mode(p_circle uuid, p_mode text)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('circles.recording_mode', p_circle);
  if p_mode is null or p_mode not in ('daily', 'weekly') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('mode')));
  end if;
  if c.recording_mode <> p_mode then
    update public.circles set recording_mode = p_mode, recording_mode_since = private.center_today(c.center_id)
      where id = p_circle returning * into c;
  end if;
  return jsonb_build_object('circle_id', c.id, 'recording_mode', c.recording_mode, 'since', c.recording_mode_since);
end
$$;
create function public.set_circle_recording_mode(p_circle uuid, p_mode text)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_circle_recording_mode(p_circle, p_mode) $$;

-- ---------------------------------------------------------------- حالة الأسبوع: آخر تسجيل والموعد التالي
-- الموعد: يوم حر، بشرط مرور 7 أيام على آخر تسجيل (ق-2: يُعدَّل الأسبوع الأخير حتى موعد التالي).
create function private.circle_week_status(p_circle uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  v_today date;
  v_last date;
  v_due date;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  v_today := private.center_today(c.center_id);
  select max(week_end) into v_last from public.weekly_attendance where circle_id = p_circle;
  v_due := case when v_last is null then v_today else v_last + 7 end;
  return jsonb_build_object(
    'circle_id', c.id, 'recording_mode', c.recording_mode, 'since', c.recording_mode_since,
    'today', v_today, 'last_week_end', v_last, 'next_due', v_due,
    'due', c.recording_mode = 'weekly' and v_today >= v_due,
    'days_overdue', greatest(v_today - v_due, 0),
    -- أيام الحلقة في جدولها خلال الأسبوع الذي ينتهي اليوم (الحد الأعلى لمجموع الحضور والغياب)
    'scheduled_days', private.circle_scheduled_days(p_circle, v_today - 6, v_today));
end
$$;
create function public.circle_week_status(p_circle uuid)
returns jsonb language sql stable security invoker set search_path = ''
as $$ select private.circle_week_status(p_circle) $$;

create function private.circle_scheduled_days(p_circle uuid, p_from date, p_to date)
returns int language sql stable security definer set search_path = ''
as $$
  select count(*)::int from generate_series(p_from, p_to, interval '1 day') d
  where exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle
                and sl.weekday = extract(isodow from d)::smallint
                and sl.valid_from <= d::date and (sl.valid_to is null or sl.valid_to >= d::date))
    and not exists (select 1 from public.circle_cancellations x where x.circle_id = p_circle and x.work_date = d::date)
$$;

-- ---------------------------------------------------------------- تسجيل حضور الأسبوع
-- p_items: [{student_id, days_present, days_absent, note?, base_version?}]
create function private.record_weekly_attendance(p_circle uuid, p_week_end date, p_items jsonb, p_client_op_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  v_today date;
  v_end date;
  v_last date;
  v_max int;
  v_admin boolean;
  it jsonb;
  v_student uuid;
  v_p int;
  v_a int;
  v_base int;
  r public.weekly_attendance;
  v_out jsonb := '[]';
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('attendance.write', p_circle);
  if c.recording_mode <> 'weekly' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_weekly'));
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items')));
  end if;

  -- إعادة إرسال العملية نفسها (من التطبيق بعد العودة للاتصال): تُرجع ما سُجّل دون تطبيق جديد
  if p_client_op_id is not null and exists (
       select 1 from public.weekly_attendance a where a.entered_by = v_actor and a.client_op_id = p_client_op_id) then
    select coalesce(jsonb_agg(jsonb_build_object('student_id', a.student_id, 'days_present', a.days_present,
                                                 'days_absent', a.days_absent, 'version', a.version)), '[]'), min(a.week_end)
      into v_out, v_end
      from public.weekly_attendance a where a.entered_by = v_actor and a.client_op_id = p_client_op_id;
    return jsonb_build_object('circle_id', p_circle, 'week_end', v_end, 'count', jsonb_array_length(v_out),
                              'items', v_out, 'duplicate', true);
  end if;

  v_today := private.center_today(c.center_id);
  v_end := coalesce(p_week_end, v_today);
  if v_end > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('week_end')));
  end if;
  v_admin := private.has_permission('work.record_past_day', c.center_id);
  -- المعلم يسجّل الأسبوع المنتهي اليوم (أو يرفع ما حفظه دون اتصال خلال نافذة التسجيل المتأخر)
  if v_end < v_today and v_today - v_end > private.teacher_backdate_days(c.center_id) and not v_admin then
    perform private.require_perm('work.record_past_day', c.center_id);
  end if;

  -- بين التسجيل والتسجيل أسبوع: لا أسبوع جديد قبل مرور 7 أيام على السابق (الأسبوع نفسه يُعدَّل)
  select max(week_end) into v_last from public.weekly_attendance where circle_id = p_circle and week_end <> v_end;
  if v_last is not null and v_end > v_last and v_end - v_last < 7 and not v_admin then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'week_too_soon', 'next_due', v_last + 7));
  end if;
  -- تعديل أسبوع سابق بعد حلول موعد التالي: للإدارة فقط (ق-2)
  if v_last is not null and v_end < v_last and not v_admin then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'week_locked'));
  end if;
  if exists (select 1 from public.weekly_attendance where circle_id = p_circle and week_end = v_end)
     and v_today >= v_end + 7 and not v_admin then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'week_locked'));
  end if;

  v_max := private.circle_scheduled_days(p_circle, v_end - 6, v_end);
  if v_max = 0 then v_max := 7; end if;

  for it in select * from jsonb_array_elements(p_items) loop
    begin
      v_student := (it ->> 'student_id')::uuid;
      v_p := (it ->> 'days_present')::int;
      v_a := (it ->> 'days_absent')::int;
      v_base := nullif(it ->> 'base_version', '')::int;
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id', 'days_present', 'days_absent')));
    end;
    if v_p is null or v_a is null or v_p < 0 or v_a < 0 or v_p + v_a > v_max then
      perform private.raise_error('validation_failed',
        jsonb_build_object('fields', jsonb_build_array('days_present', 'days_absent'), 'student_id', v_student, 'max', v_max));
    end if;
    if not exists (select 1 from public.enrollments e where e.student_id = v_student and e.circle_id = p_circle
                   and e.start_date <= v_end and (e.end_date is null or e.end_date >= v_end - 6)) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_enrolled_on_date', 'student_id', v_student));
    end if;
    select * into r from public.weekly_attendance
      where student_id = v_student and circle_id = p_circle and week_end = v_end for update;
    if found then
      if v_base is not null and v_base <> r.version then
        perform private.raise_error('stale_version', jsonb_build_object('student_id', v_student, 'version', r.version));
      end if;
      update public.weekly_attendance
        set days_present = v_p, days_absent = v_a, note = nullif(btrim(it ->> 'note'), ''),
            entered_by = v_actor, entered_at = now(), client_op_id = p_client_op_id
        where id = r.id returning * into r;
    else
      insert into public.weekly_attendance (student_id, circle_id, center_id, week_start, week_end, days_present, days_absent,
                                            note, entered_by, client_op_id)
      values (v_student, p_circle, c.center_id, v_end - 6, v_end, v_p, v_a, nullif(btrim(it ->> 'note'), ''), v_actor, p_client_op_id)
      returning * into r;
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('student_id', r.student_id, 'days_present', r.days_present,
                                                           'days_absent', r.days_absent, 'version', r.version));
  end loop;
  return jsonb_build_object('circle_id', p_circle, 'week_end', v_end, 'count', jsonb_array_length(v_out),
                            'items', v_out, 'duplicate', false);
end
$$;
create function public.record_weekly_attendance(p_circle uuid, p_items jsonb, p_week_end date default null, p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.record_weekly_attendance(p_circle, p_week_end, p_items, p_client_op_id) $$;

revoke all on function
  private.set_circle_recording_mode(uuid, text), public.set_circle_recording_mode(uuid, text),
  private.circle_week_status(uuid), public.circle_week_status(uuid),
  private.circle_scheduled_days(uuid, date, date),
  private.record_weekly_attendance(uuid, date, jsonb, uuid), public.record_weekly_attendance(uuid, jsonb, date, uuid)
  from public, anon, authenticated;
grant execute on function
  private.set_circle_recording_mode(uuid, text), public.set_circle_recording_mode(uuid, text),
  private.circle_week_status(uuid), public.circle_week_status(uuid),
  private.circle_scheduled_days(uuid, date, date),
  private.record_weekly_attendance(uuid, date, jsonb, uuid), public.record_weekly_attendance(uuid, jsonb, date, uuid)
  to authenticated;
grant select on public.weekly_attendance to authenticated;

-- erase_student (D233): يمسح الحضور الأسبوعي أيضاً. الباقي كما في 20261201000301
create or replace function private.erase_student(p_student uuid) returns jsonb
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
  delete from public.weekly_attendance where student_id = s.id;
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
