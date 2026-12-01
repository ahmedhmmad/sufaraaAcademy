-- spec/95: الحذف الجماعي للحلقات والدورات لمدير النظام (امتداد D233).
-- ثلاث عمليات جماعية تُنفَّذ كلها أو لا شيء، وكل واحدة تعيد استعمال العملية المفردة بقواعدها:
--   soft_delete_circles: حذف ناعم بسبب واحد للجميع،
--   restore_deleted_circles: استعادة من «المحذوفات»،
--   purge_deleted_circles: حذف نهائي للمحذوفة فقط (تُرفض الدفعة كلها إن كانت لإحداها شهادة صادرة).
-- و«المحذوفات» تُعلِّم ما له شهادة صادرة، لتمنع الواجهة اختياره للحذف النهائي.

create function private.bulk_circle_ids(p_circles uuid[]) returns uuid[]
language plpgsql stable set search_path = ''
as $$
declare v uuid[];
begin
  select coalesce(array_agg(distinct x), '{}') into v from unnest(coalesce(p_circles, '{}')) x where x is not null;
  if cardinality(v) = 0 or cardinality(v) > 200 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('circles')));
  end if;
  return v;
end
$$;
revoke all on function private.bulk_circle_ids(uuid[]) from public, anon, authenticated;

create function private.require_circle_delete_admin() returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'admin', 'reason', 'circle_delete_admin_only'));
  end if;
end
$$;
revoke all on function private.require_circle_delete_admin() from public, anon, authenticated;

create function private.soft_delete_circles(p_circles uuid[], p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_ids uuid[];
  v_id uuid;
  v_out jsonb;
  v_n int := 0;
  v_ended int := 0;
begin
  perform private.require_circle_delete_admin();
  v_ids := private.bulk_circle_ids(p_circles);
  foreach v_id in array v_ids loop
    v_out := private.soft_delete_circle(v_id, p_reason);
    v_n := v_n + 1;
    v_ended := v_ended + coalesce((v_out ->> 'ended_enrollments')::int, 0);
  end loop;
  return jsonb_build_object('deleted', v_n, 'ended_enrollments', v_ended);
end
$$;

create function private.restore_deleted_circles(p_circles uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_ids uuid[];
  v_id uuid;
  v_out jsonb;
  v_n int := 0;
  v_back int := 0;
  v_skipped int := 0;
begin
  perform private.require_circle_delete_admin();
  v_ids := private.bulk_circle_ids(p_circles);
  foreach v_id in array v_ids loop
    v_out := private.restore_deleted_circle(v_id);
    v_n := v_n + 1;
    v_back := v_back + coalesce((v_out ->> 'restored_enrollments')::int, 0);
    v_skipped := v_skipped + coalesce((v_out ->> 'skipped_enrollments')::int, 0);
  end loop;
  return jsonb_build_object('restored', v_n, 'restored_enrollments', v_back, 'skipped_enrollments', v_skipped);
end
$$;

create function private.purge_deleted_circles(p_circles uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_ids uuid[];
  v_id uuid;
  v_name text;
  v_n int := 0;
begin
  perform private.require_circle_delete_admin();
  v_ids := private.bulk_circle_ids(p_circles);
  -- الحذف النهائي الجماعي للمحذوفة فقط: لا يمحو حلقة قائمة بخطأ في الاختيار
  select name into v_name from public.circles where id = any (v_ids) and deleted_at is null limit 1;
  if found then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_deleted', 'name', v_name));
  end if;
  foreach v_id in array v_ids loop
    perform private.delete_circle(v_id, true);
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('purged', v_n);
end
$$;

create function public.soft_delete_circles(p_circles uuid[], p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.soft_delete_circles(p_circles, p_reason) $$;
create function public.restore_deleted_circles(p_circles uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.restore_deleted_circles(p_circles) $$;
create function public.purge_deleted_circles(p_circles uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.purge_deleted_circles(p_circles) $$;
revoke all on function private.soft_delete_circles(uuid[], text), public.soft_delete_circles(uuid[], text),
  private.restore_deleted_circles(uuid[]), public.restore_deleted_circles(uuid[]),
  private.purge_deleted_circles(uuid[]), public.purge_deleted_circles(uuid[]) from public, anon;
grant execute on function private.soft_delete_circles(uuid[], text), public.soft_delete_circles(uuid[], text),
  private.restore_deleted_circles(uuid[]), public.restore_deleted_circles(uuid[]),
  private.purge_deleted_circles(uuid[]), public.purge_deleted_circles(uuid[]) to authenticated;

-- المحذوفات: ومعها علامة الشهادة الصادرة (نفس شرط delete_circle) لتُستثنى من الحذف النهائي في الواجهة
create or replace function private.deleted_circles() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.require_circle_delete_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id, 'name', c.name, 'type', c.type, 'center', ce.name, 'deleted_at', c.deleted_at,
      'deleted_by', p.full_name, 'reason', c.delete_reason,
      'students', (select count(*) from private.circle_deleted_enrollments d where d.circle_id = c.id),
      'attendance', (select count(*) from public.student_attendance a where a.circle_id = c.id),
      'work', (select count(*) from public.student_work w where w.circle_id = c.id),
      'reports', (select count(*) from public.monthly_reports m where m.circle_id = c.id),
      'exams', (select count(*) from public.exams x where x.circle_id = c.id
                  or x.course_id in (select co.id from public.courses co where co.circle_id = c.id)),
      'has_certificates', exists (
        select 1 from public.certificates cert
         where cert.related_entity_id in (select co.id from public.courses co where co.circle_id = c.id)
            or cert.related_entity_id in (select x.id from public.exams x where x.circle_id = c.id
                                            or x.course_id in (select co.id from public.courses co where co.circle_id = c.id))
            or cert.related_entity_id in (select er.id from public.exam_results er join public.exams x on x.id = er.exam_id
                                           where x.circle_id = c.id
                                              or x.course_id in (select co.id from public.courses co where co.circle_id = c.id)))
    ) order by c.deleted_at desc)
    from public.circles c
    join public.centers ce on ce.id = c.center_id
    left join public.profiles p on p.id = c.deleted_by
    where c.deleted_at is not null), '[]'::jsonb);
end
$$;
