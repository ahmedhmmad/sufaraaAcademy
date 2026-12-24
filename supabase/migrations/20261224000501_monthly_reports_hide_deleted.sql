-- تعديل D284 (طلب المالك 2026-12-24: أعداد التقارير غير مضبوطة): تقارير الحلقات والدورات المحذوفة (D233) لا تُعدّ
-- في قائمة التقارير الشهرية، كما لا تظهر الحلقة نفسها في بقية القوائم. التقرير باقٍ ويعود مع استعادة الحلقة.
create or replace function private.list_monthly_reports(p_center uuid, p_period date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'period', r.period, 'status', r.status, 'circle', c.name,
           'circle_id', c.id, 'center', ce.name, 'circle_type', c.type, 'students', (select count(*) from public.monthly_report_rows rr where rr.report_id = r.id))
           order by ce.name, c.name), '[]')
  from public.monthly_reports r
  join public.circles c on c.id = r.circle_id
  join public.centers ce on ce.id = r.center_id
  where c.deleted_at is null
    and (p_center is null or r.center_id = p_center)
    and (p_period is null or r.period = date_trunc('month', p_period)::date)
    and (private.has_permission('circles.manage', r.center_id) or private.has_circle_perm('recitation.write', r.circle_id))
$$;
