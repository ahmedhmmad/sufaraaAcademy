-- D295 (يعدّل D75): إلغاء اعتماد التقرير الشهري بسبب مكتوب، ولا اعتماد قبل نهاية الشهر،
-- وأرقام التقرير تُحدَّث من السجلات عند إلغاء الاعتماد وعند الاعتماد.
alter table public.monthly_reports
  add column reopened_at timestamptz,
  add column reopened_by uuid,
  add column reopen_reason text check (char_length(reopen_reason) between 3 and 500),
  add constraint monthly_reports_reopen_check check ((reopened_at is null) = (reopen_reason is null));

create function private.month_ended(p_center uuid, p_period date) returns boolean
language sql stable security definer set search_path = ''
as $$ select private.center_today(p_center) >= (date_trunc('month', p_period) + interval '1 month')::date $$;

-- أرقام الصفوف من السجلات (كان داخل build_monthly_report). لا يحذف صفاً ولا يمس الملاحظات ولا بيانات ملف الشهر.
create function private.refresh_monthly_report_rows(p_report uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  r public.monthly_reports;
  v_end date;
begin
  select * into r from public.monthly_reports where id = p_report;
  v_end := (r.period + interval '1 month')::date;
  insert into public.monthly_report_rows (report_id, student_id, new_quarters, review_quarters, attendance_days, completed_quran)
  select r.id, e.student_id,
    coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = r.circle_id
              and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= r.period and w.work_date < v_end), 0),
    coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = r.circle_id
              and w.kind = 'review' and w.voided_at is null and w.work_date >= r.period and w.work_date < v_end), 0),
    (select count(*) from public.student_attendance a where a.student_id = e.student_id and a.circle_id = r.circle_id
       and a.status in ('present', 'late') and a.work_date >= r.period and a.work_date < v_end)
     + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = e.student_id
          and wa.circle_id = r.circle_id and wa.week_end >= r.period and wa.week_end < v_end),
    private.student_completed_quran(e.student_id)
  from (select distinct x.student_id from public.enrollments x
         where x.circle_id = r.circle_id and x.start_date < v_end and (x.end_date is null or x.end_date >= r.period)) e
  on conflict (report_id, student_id) do update set
    new_quarters = excluded.new_quarters, review_quarters = excluded.review_quarters,
    attendance_days = excluded.attendance_days, completed_quran = excluded.completed_quran;
end
$$;

create or replace function private.build_monthly_report(p_circle uuid, p_period date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  r public.monthly_reports;
  v_start date;
  v_end date;
  v_teacher uuid := (select auth.uid());
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  if p_period is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period'))); end if;
  v_start := date_trunc('month', p_period)::date;
  v_end := (v_start + interval '1 month')::date;

  -- الإنشاء أولاً بلا تعارض (طلبان متزامنان: أحدهما ينشئ، والآخر ينتظره ثم يحدّث المسودة نفسها)
  insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
  values (p_circle, c.center_id, coalesce(
            (select ct.user_id from public.circle_teachers ct where ct.circle_id = p_circle and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
            v_teacher), v_start)
  on conflict (circle_id, period) do nothing;
  select * into r from public.monthly_reports where circle_id = p_circle and period = v_start for update;
  if r.status = 'approved' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved'));
  end if;

  perform private.refresh_monthly_report_rows(r.id);
  delete from public.monthly_report_rows rr where rr.report_id = r.id
    and not exists (select 1 from public.enrollments e where e.student_id = rr.student_id and e.circle_id = p_circle
                    and e.start_date < v_end and (e.end_date is null or e.end_date >= v_start));
  return private.get_monthly_report(r.id);
end
$$;

create or replace function private.approve_monthly_report(p_report uuid, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', r.center_id);
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_already_approved')); end if;
  perform private.check_version(p_expected, r.version);
  if not private.month_ended(r.center_id, r.period) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_month_not_ended'));
  end if;
  -- ما سُجّل بعد إعداد المسودة يدخل التقرير قبل تثبيته
  perform private.refresh_monthly_report_rows(p_report);
  update public.monthly_reports set status = 'approved', approved_by = (select auth.uid()), approved_at = now()
  where id = p_report;
  return private.get_monthly_report(p_report);
end
$$;

-- لمن يعتمد التقرير نفسه. لقطة الفعاليات تُؤخذ من جديد عند الاعتماد التالي.
create function private.unapprove_monthly_report(p_report uuid, p_reason text, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', r.center_id);
  if r.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_not_approved')); end if;
  perform private.check_version(p_expected, r.version);
  if char_length(btrim(coalesce(p_reason, ''))) not between 3 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  update public.monthly_reports set status = 'draft', approved_by = null, approved_at = null, activities = null,
    reopened_at = now(), reopened_by = (select auth.uid()), reopen_reason = btrim(p_reason)
  where id = p_report;
  perform private.refresh_monthly_report_rows(p_report);
  return private.get_monthly_report(p_report);
end
$$;

do $patch$
declare
  v_def text := pg_get_functiondef('private.get_monthly_report(uuid)'::regprocedure);
  v_old text := '''can_manage'', private.has_permission(''circles.manage'', r.center_id),';
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'D295: get_monthly_report تغيّرت';
  end if;
  execute replace(v_def, v_old, v_old || ' ''month_ended'', private.month_ended(r.center_id, r.period),');
end
$patch$;

create function public.unapprove_monthly_report(p_report uuid, p_reason text, p_expected int default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.unapprove_monthly_report(p_report, p_reason, p_expected) $$;

revoke all on function private.month_ended(uuid, date), private.refresh_monthly_report_rows(uuid) from public, anon, authenticated;
revoke all on function private.unapprove_monthly_report(uuid, text, int), public.unapprove_monthly_report(uuid, text, int) from public, anon;
grant execute on function private.unapprove_monthly_report(uuid, text, int), public.unapprove_monthly_report(uuid, text, int) to authenticated;
