-- بيانات الحلقة المطلوبة (D67): تاريخ البداية، رابط جروب الحلقة، خطة رقمية، أوقات لكل يوم، ومؤشر إنجاز محسوب تلقائياً.
alter table public.circles
  add column start_date date,
  add column group_link text check (char_length(group_link) <= 500),
  add column plan_pages_per_day numeric(5, 2) check (plan_pages_per_day > 0 and plan_pages_per_day <= 100 and plan_pages_per_day * 4 = trunc(plan_pages_per_day * 4)),
  add column plan_juz_target smallint check (plan_juz_target between 1 and 30),
  add column plan_end_date date,
  add constraint circles_plan_dates_check check (plan_end_date is null or start_date is null or plan_end_date >= start_date);

alter table public.circle_schedule_slots
  add column start_time time,
  add column end_time time,
  add constraint circle_slot_time_check check ((start_time is null) = (end_time is null) and (start_time is null or end_time > start_time));

-- تفاصيل الحلقة: استبدال الدالة بنسخة أوسع (الوسائط الجديدة اختيارية)
drop function public.set_circle_details(uuid, text, text, text, text, text, text, text);
drop function private.set_circle_details(uuid, text, text, text, text, text, text, text);

create function private.set_circle_details(
  p_circle uuid, p_delivery_mode text, p_meeting_link text, p_location text, p_age_group text,
  p_curriculum text, p_schedule_note text, p_supervisor_name text,
  p_start_date date, p_group_link text, p_plan_pages_per_day numeric, p_plan_juz_target int, p_plan_end_date date
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_delivery_mode not in ('in_person', 'online', 'hybrid') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('delivery_mode')));
  end if;
  begin
    update public.circles set delivery_mode = p_delivery_mode, meeting_link = nullif(btrim(p_meeting_link), ''), location = nullif(btrim(p_location), ''),
      age_group = nullif(btrim(p_age_group), ''), curriculum = nullif(btrim(p_curriculum), ''), schedule_note = nullif(btrim(p_schedule_note), ''),
      supervisor_name = nullif(btrim(p_supervisor_name), ''), start_date = p_start_date, group_link = nullif(btrim(p_group_link), ''),
      plan_pages_per_day = p_plan_pages_per_day, plan_juz_target = p_plan_juz_target, plan_end_date = p_plan_end_date
    where id = p_circle returning * into c;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('meeting_link', 'location', 'age_group', 'curriculum', 'schedule_note', 'supervisor_name', 'group_link', 'plan_pages_per_day', 'plan_juz_target', 'plan_end_date')));
  end;
  return to_jsonb(c);
end
$$;
create function public.set_circle_details(
  p_circle uuid, p_delivery_mode text, p_meeting_link text default null, p_location text default null, p_age_group text default null,
  p_curriculum text default null, p_schedule_note text default null, p_supervisor_name text default null,
  p_start_date date default null, p_group_link text default null, p_plan_pages_per_day numeric default null, p_plan_juz_target int default null, p_plan_end_date date default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_circle_details(p_circle, p_delivery_mode, p_meeting_link, p_location, p_age_group, p_curriculum, p_schedule_note, p_supervisor_name, p_start_date, p_group_link, p_plan_pages_per_day, p_plan_juz_target, p_plan_end_date) $$;

-- أوقات الأيام المنعقدة: p_times = [{"weekday":6,"start":"09:30","end":"11:30"}, ...] تُطبَّق على الأيام الفعّالة؛ يوم بلا وقت يُترك فارغاً
create function private.set_circle_slot_times(p_circle uuid, p_times jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles; t jsonb;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_times is null or jsonb_typeof(p_times) <> 'array' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('times')));
  end if;
  update public.circle_schedule_slots set start_time = null, end_time = null where circle_id = p_circle and valid_to is null;
  for t in select * from jsonb_array_elements(p_times) loop
    begin
      update public.circle_schedule_slots set start_time = nullif(t ->> 'start', '')::time, end_time = nullif(t ->> 'end', '')::time
      where circle_id = p_circle and valid_to is null and weekday = (t ->> 'weekday')::int;
    exception when check_violation or invalid_text_representation or datatype_mismatch then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('times')));
    end;
  end loop;
  return jsonb_build_object('circle_id', p_circle);
end
$$;
create function public.set_circle_slot_times(p_circle uuid, p_times jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_circle_slot_times(p_circle, p_times) $$;

-- مؤشر الإنجاز (محسوب): حلقة التحفيظ = الصفحات المحفوظة فعلاً ÷ المتوقعة من الخطة؛ الدورة (أو بلا خطة) = نسبة الحضور
create function private.circle_achievement(p_circle uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_from date;
  v_today date;
  v_sessions int;
  v_enrolled int;
  v_att_total int;
  v_att_ok int;
  v_rate int;
  v_actual numeric;
  v_expected numeric;
  v_ind int;
  v_basis text;
begin
  select * into c from public.circles where id = p_circle;
  if not found or not private.has_circle_perm('circles.read', p_circle) then perform private.raise_error('not_found'); end if;
  v_today := private.center_today(c.center_id);
  v_from := least(coalesce(c.start_date, c.created_at::date), v_today);
  select count(*) into v_sessions
  from generate_series(v_from::timestamp, v_today::timestamp, interval '1 day') g
  where exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from g)::smallint
                and sl.valid_from <= g::date and (sl.valid_to is null or sl.valid_to >= g::date))
    and not exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = g::date);
  select count(*) into v_enrolled from public.enrollments e where e.circle_id = c.id and e.status = 'active';
  select count(*), count(*) filter (where status in ('present', 'late')) into v_att_total, v_att_ok
  from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_today;
  v_rate := case when v_att_total > 0 then round(v_att_ok * 100.0 / v_att_total) end;
  select coalesce(sum(quarters), 0) / 4.0 into v_actual from public.student_work w
  where w.circle_id = c.id and w.kind = 'new_memorization' and w.voided_at is null and w.work_date between v_from and v_today;

  if c.type = 'hifz' and c.plan_pages_per_day is not null then
    v_expected := c.plan_pages_per_day * v_sessions * v_enrolled;
    v_basis := 'plan';
  elsif c.type = 'hifz' and c.plan_juz_target is not null and c.start_date is not null and c.plan_end_date is not null and c.plan_end_date > c.start_date then
    v_expected := c.plan_juz_target * 20.0 * v_enrolled * greatest(0, least(1, (v_today - c.start_date)::numeric / (c.plan_end_date - c.start_date)));
    v_basis := 'plan';
  end if;
  if v_basis = 'plan' and v_expected > 0 then
    v_ind := least(100, round(v_actual * 100.0 / v_expected));
  elsif v_rate is not null then
    v_ind := v_rate;
    v_basis := 'attendance';
  else
    v_basis := null;
  end if;
  return jsonb_build_object('sessions', v_sessions, 'enrolled', v_enrolled, 'attendance_rate', v_rate, 'actual_pages', round(v_actual, 2),
                            'expected_pages', case when v_expected is null then null else round(v_expected, 2) end, 'indicator', v_ind, 'basis', v_basis);
end
$$;
create function public.circle_achievement(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circle_achievement(p_circle) $$;

revoke all on function private.set_circle_details(uuid, text, text, text, text, text, text, text, date, text, numeric, int, date),
  private.set_circle_slot_times(uuid, jsonb), private.circle_achievement(uuid) from public, anon;
grant execute on function private.set_circle_details(uuid, text, text, text, text, text, text, text, date, text, numeric, int, date),
  private.set_circle_slot_times(uuid, jsonb), private.circle_achievement(uuid) to authenticated;
revoke all on function public.set_circle_details(uuid, text, text, text, text, text, text, text, date, text, numeric, int, date),
  public.set_circle_slot_times(uuid, jsonb), public.circle_achievement(uuid) from public, anon;
grant execute on function public.set_circle_details(uuid, text, text, text, text, text, text, text, date, text, numeric, int, date),
  public.set_circle_slot_times(uuid, jsonb), public.circle_achievement(uuid) to authenticated;
