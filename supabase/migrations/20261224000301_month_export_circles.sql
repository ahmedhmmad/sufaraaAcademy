-- D284 (spec/122): حلقات «تصدير التقارير» لشهر بعينه: النشطة كلها، ومعها الموقوفة (المؤرشفة) التي لها بيانات في ذلك الشهر.
-- المحذوفة (D233) لا تظهر. والصلاحية reports.export كما في list_exportable_circles، التي تبقى كما هي لتطبيق المعلم.
-- has_data: عمل أو حضور أو أسبوع دورة أو فعالية أو صفوف تقرير شهري في الشهر؛ وبلا بيانات تُذكر في فهرس الملف المجمَّع ولا يُطبع تقريرها.
create function private.month_export_circles(p_period date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_from date := date_trunc('month', p_period)::date;
  v_to date;
  v_all boolean;
begin
  if p_period is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_all := private.has_permission('reports.export', null);
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', x.id, 'name', x.name, 'type', x.type, 'center_id', x.center_id, 'center', x.center,
             'teacher', (select p.full_name from public.profiles p where p.id = private.circle_month_main_teacher(x.id, v_from, v_to)),
             'active', x.active, 'has_data', x.has_data)
           order by x.center, x.type, x.name, x.id), '[]'::jsonb)
    from (
      select c.id, c.name, c.type, c.center_id, ce.name as center, c.active,
             exists (select 1 from public.student_work w where w.circle_id = c.id and w.voided_at is null and w.work_date between v_from and v_to)
             or exists (select 1 from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_to)
             or exists (select 1 from public.weekly_attendance wa where wa.circle_id = c.id and wa.week_end between v_from and v_to)
             or exists (select 1 from public.course_week_records cw where cw.circle_id = c.id and cw.week_end between v_from and v_to)
             or exists (select 1 from public.circle_day_activities da where da.circle_id = c.id and da.work_date between v_from and v_to)
             or exists (select 1 from public.monthly_reports r join public.monthly_report_rows rr on rr.report_id = r.id
                         where r.circle_id = c.id and r.period = v_from) as has_data
      from public.circles c
      join public.centers ce on ce.id = c.center_id
      where c.deleted_at is null and (v_all or private.has_circle_perm('reports.export', c.id))
    ) x
    where x.active or x.has_data);
end
$$;

create function public.month_export_circles(p_period date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.month_export_circles(p_period) $$;

revoke all on function private.month_export_circles(date), public.month_export_circles(date) from public, anon;
grant execute on function private.month_export_circles(date), public.month_export_circles(date) to authenticated;
