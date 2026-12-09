-- D261: ترتيب توقيعات شهادة الدورة/اللجنة (طلب المالك 2026-12-09):
-- معلم الدورة، ثم أعضاء لجنة الاختبار، ثم مشرف الدورات، ثم مشرف المركز، ثم مدير الأكاديمية، ثم المشرف العام.
-- والمعلم يُضاف الآن مع اللجنة أيضاً. الشهادات الأخرى (بلا دورة ولا لجنة) كما كانت.
create or replace function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean, p_committee uuid[]) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with k as (
    select (c.template_snapshot ->> 'kind') = 'course_completion' as course,
           exists (select 1 from private.certificate_committee(c.id)) as has_committee
      from public.certificates c where c.id = p_cert
  ), x as (
    select null::uuid as id, m.user_id, 'عضو لجنة الاختبار'::text as title, 2 as rank
      from private.certificate_committee(p_cert) m
     where (select has_committee from k) and m.user_id = any (coalesce(p_committee, '{}'))
    union all
    select s.id, s.user_id, s.title,
           case when coalesce((select course or has_committee from k), false) then
                  case when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'courses_supervisor') then 3
                       when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'academy_director') then 5
                       when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'general_supervisor') then 6
                       else 7 end
                else 1 end
      from public.signatories s where s.active and s.id = any (coalesce(p_signatories, '{}'))
    union all
    select s.id, s.user_id, s.title, case when coalesce((select course or has_committee from k), false) then 4 else 2 end
      from public.signatories s join public.certificates c on c.id = p_cert
      join public.center_memberships m on m.user_id = s.user_id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
     where s.active and coalesce(p_supervisor, false)
    union all
    select s.id, s.user_id, s.title, case when coalesce((select course or has_committee from k), false) then 1 else 3 end
      from public.signatories s join public.certificates c on c.id = p_cert
      join public.exams e on e.id = c.related_entity_id or (c.related_entity_type = 'course' and e.course_id = c.related_entity_id)
      join public.circle_teachers t on t.circle_id = e.circle_id and t.user_id = s.user_id and t.kind = 'main' and t.valid_to is null
     where s.active and coalesce(p_teacher, false)
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name, 'honorific', p.honorific)
                            order by g.rank, p.full_name), '[]'::jsonb)
    from (select distinct on (x.user_id) x.* from x order by x.user_id, x.rank) g
    join public.profiles p on p.id = g.user_id
$$;
