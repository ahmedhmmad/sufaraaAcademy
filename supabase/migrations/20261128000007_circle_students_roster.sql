-- D194 (spec/82): كشف بيانات طلاب الحلقة لكل من يقرأ تقاريرها (reports.export). الهوية تُفك في خادم التطبيق (D29)،
-- فهذه الدالة لا ترجعها بل ترجع profile_id، ودالة service_role الثانية تعيد الفحص بالفاعل وتسجّل قراءة جماعية واحدة.

create function private.circle_students_roster(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_month date := date_trunc('month', current_date)::date;
begin
  if not private.has_circle_perm('reports.export', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.export'));
  end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'name') from (
      select jsonb_build_object(
        'student_id', s.id, 'profile_id', s.profile_id, 'name', p.full_name,
        'program', coalesce((select h.name from public.hifz_programs h where h.code = e.program),
                            (select pg.name from public.programs pg where pg.id = e.course_program_id)),
        'national_id_last4', p.national_id_last4,
        'birth_date', p.birth_date, 'guardian_phone', d.guardian_phone,
        'memorized_juz', d.memorized_juz, 'completed_quran', coalesce(sp.completed_quran, false),
        'joined_at', coalesce(d.joined_at, e.start_date),
        'direction', sp.direction, 'last_idx', private.student_last_idx(s.id),
        'plan_quarters', private.student_plan_for(s.id, v_month),
        'ahkam_courses', coalesce(to_jsonb(d.ahkam_courses), '[]'::jsonb), 'other_courses', coalesce(d.other_courses, false),
        'enrolled_courses', coalesce((select jsonb_agg(c2.name order by c2.name)
                                        from public.enrollments e2 join public.circles c2 on c2.id = e2.circle_id
                                       where e2.student_id = s.id and e2.status = 'active' and c2.type = 'course' and c2.id <> p_circle), '[]'::jsonb)
      ) x
      from public.enrollments e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      left join public.student_details d on d.student_id = s.id
      left join public.student_progress sp on sp.student_id = s.id
      where e.circle_id = p_circle and e.status = 'active'
    ) t), '[]'::jsonb);
end
$$;

create function public.circle_students_roster(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circle_students_roster(p_circle) $$;

-- قراءة جماعية للهويات المشفرة (service_role): الفاعل يقرأ الحلقة، وتُسجَّل قراءة واحدة (الحلقة وعدد الطلاب)
create function private.fetch_circle_national_ids(p_actor uuid, p_circle uuid) returns table (person uuid, token text)
language plpgsql security definer set search_path = ''
as $$
declare v_n int;
begin
  if p_actor is null or not private.actor_ok(p_actor) then perform private.raise_error('forbidden'); end if;
  perform private.act_as(p_actor);
  if not private.has_circle_perm('reports.export', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.export'));
  end if;
  select count(*) into v_n from public.enrollments e where e.circle_id = p_circle and e.status = 'active';
  perform audit.log('national_id_bulk_read', 'circles', p_circle::text, null, null, jsonb_build_object('students', v_n));
  return query
    select s.profile_id, convert_from(p.national_id_enc, 'UTF8')
      from public.enrollments e join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
     where e.circle_id = p_circle and e.status = 'active' and p.national_id_enc is not null;
end
$$;

create function public.admin_fetch_circle_national_ids(p_actor uuid, p_circle uuid) returns table (person uuid, token text)
language sql security invoker set search_path = '' as $$ select * from private.fetch_circle_national_ids(p_actor, p_circle) $$;

revoke all on function private.circle_students_roster(uuid), private.fetch_circle_national_ids(uuid, uuid),
  public.circle_students_roster(uuid), public.admin_fetch_circle_national_ids(uuid, uuid) from public, anon, authenticated;
grant execute on function private.circle_students_roster(uuid), public.circle_students_roster(uuid) to authenticated;
grant execute on function private.fetch_circle_national_ids(uuid, uuid), public.admin_fetch_circle_national_ids(uuid, uuid) to service_role;
