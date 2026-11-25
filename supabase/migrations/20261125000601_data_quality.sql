-- D173 م-3 (spec/71): جودة البيانات — قائمة إعداد للإدارة، واكتمال بيانات الحفظ لكل حلقة، وتقارير المسودة ذات الأخطاء.
-- (آلية «نقطة الانطلاق بتاريخ» في المسودة الأولى من م-3 أُلغيت قبل النشر بطلب المالك؛ والحساب صار من الموضع بالصفحات، D174.)
create function private.data_quality_summary(p_period date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_period date := date_trunc('month', coalesce(p_period, current_date))::date;
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  return jsonb_build_object(
    'period', v_period,
    'circles_no_schedule', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'center', ce.name) order by ce.name, c.name), '[]')
      from public.circles c join public.centers ce on ce.id = c.center_id
      where c.active and not exists (select 1 from public.circle_schedule_slots s where s.circle_id = c.id and s.valid_to is null)),
    'circles_no_teacher', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'center', ce.name) order by ce.name, c.name), '[]')
      from public.circles c join public.centers ce on ce.id = c.center_id
      where c.active and not exists (select 1 from public.circle_teachers t where t.circle_id = c.id and t.valid_to is null)),
    'teachers_no_phone', (select coalesce(jsonb_agg(distinct jsonb_build_object('id', p.id, 'name', p.full_name)), '[]')
      from public.circle_teachers t join public.circles c on c.id = t.circle_id and c.active
      join public.profiles p on p.id = t.user_id left join public.staff_details sd on sd.user_id = p.id
      where t.valid_to is null and coalesce(nullif(sd.whatsapp, ''), p.phone) is null),
    'circles_missing_report', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'center', ce.name) order by ce.name, c.name), '[]')
      from public.circles c join public.centers ce on ce.id = c.center_id
      where c.active and exists (select 1 from public.enrollments e where e.circle_id = c.id and e.status = 'active')
        and not exists (select 1 from public.monthly_reports r where r.circle_id = c.id and r.period = v_period)),
    'no_program_by_circle', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'center', x.center, 'count', x.n) order by x.n desc), '[]')
      from (select c.id, c.name, ce.name center, count(*) n from public.enrollments e join public.circles c on c.id = e.circle_id and c.active and c.type = 'hifz'
              join public.centers ce on ce.id = c.center_id where e.status = 'active' and e.program is null group by 1, 2, 3) x),
    'duplicate_names', (select coalesce(jsonb_agg(jsonb_build_object('center', x.center, 'name', x.full_name, 'count', x.n) order by x.center, x.full_name), '[]')
      from (select ce.name center, p.full_name, count(*) n from public.students s join public.profiles p on p.id = s.profile_id and p.active
              join public.centers ce on ce.id = s.home_center_id group by 1, 2 having count(*) > 1) x),
    -- اكتمال بيانات الحفظ لكل حلقة تحفيظ: الاتجاه مضبوط وآخر موضع معروف
    'completeness_by_circle', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'center', x.center, 'total', x.total,
                                   'complete', x.complete, 'no_direction', x.no_dir, 'no_position', x.no_pos,
                                   'percent', round(100.0 * x.complete / greatest(x.total, 1))) order by round(100.0 * x.complete / greatest(x.total, 1)), x.name), '[]')
      from (select c.id, c.name, ce.name center, count(*) total,
                   count(*) filter (where sp.direction is not null and private.student_last_idx(e.student_id) is not null) complete,
                   count(*) filter (where sp.direction is null) no_dir,
                   count(*) filter (where private.student_last_idx(e.student_id) is null) no_pos
              from public.enrollments e join public.circles c on c.id = e.circle_id and c.active and c.type = 'hifz'
              join public.centers ce on ce.id = c.center_id left join public.student_progress sp on sp.student_id = e.student_id
             where e.status = 'active' group by 1, 2, 3) x),
    'draft_reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'circle', c.name, 'center', ce.name, 'period', r.period,
                        'notes', (select coalesce(jsonb_agg(jsonb_build_object('name', p.full_name, 'notes', rr.teacher_notes)), '[]')
                                  from public.monthly_report_rows rr join public.students s on s.id = rr.student_id join public.profiles p on p.id = s.profile_id
                                  where rr.report_id = r.id and nullif(trim(rr.teacher_notes), '') is not null))), '[]')
      from public.monthly_reports r join public.circles c on c.id = r.circle_id join public.centers ce on ce.id = c.center_id
      where r.status = 'draft'));
end
$$;
create function public.data_quality_summary(p_period date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.data_quality_summary(p_period) $$;
revoke all on function private.data_quality_summary(date), public.data_quality_summary(date) from public, anon;
grant execute on function private.data_quality_summary(date), public.data_quality_summary(date) to authenticated;
