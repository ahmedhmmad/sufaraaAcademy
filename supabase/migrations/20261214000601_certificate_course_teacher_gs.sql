-- D265: (1) اسم الدورة في شهادة اختبار البرنامج ({course}) من حلقة الدورة المسجَّل بها الطالب؛
-- (2) معلم الدورة (المعلم الرئيسي لتلك الحلقة) يُضاف أولاً بمسمى «معلم الدورة» ولو لم يُسجَّل موقّعاً؛
-- (3) المشرف العام (أصحاب دور general_supervisor) يُضاف أخيراً بمسمى «المشرف العام» ولو لم يُسجَّل موقّعاً.
create or replace function private.certificate_circle(p_cert uuid) returns uuid
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select e.circle_id from public.exams e where c.related_entity_type = 'exam' and e.id = c.related_entity_id),
    (select k.circle_id from public.courses k where c.related_entity_type = 'course' and k.id = c.related_entity_id),
    (select ci.id from public.enrollments en join public.circles ci on ci.id = en.circle_id
      where c.related_entity_type = 'exam' and en.student_id = c.student_id and ci.type = 'course'
        and nullif(c.data_snapshot ->> 'program', '') is not null
        and replace(regexp_replace(ci.name, '(^|\s)ال', '\1', 'g'), ' ', '')
            like '%' || replace(regexp_replace(c.data_snapshot ->> 'program', '(^|\s)ال', '\1', 'g'), ' ', '') || '%'
      order by en.start_date desc limit 1))
    from public.certificates c where c.id = p_cert
$$;

create or replace function private.certificate_render_data(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'verify_code', c.verify_code,
           'template', coalesce(c.reissue -> 'snapshot', c.template_snapshot), 'reissue', c.reissue is not null, 'issued_at', c.issued_at,
           'data', c.data_snapshot || jsonb_build_object('gender', coalesce(nullif(c.data_snapshot ->> 'gender', ''), p.gender), 'birth_date', p.birth_date,
                     'course', coalesce(nullif(c.data_snapshot ->> 'course', ''),
                                        (select regexp_replace(ci.name, '^\s*دورة\s+', '') from public.circles ci where ci.id = private.certificate_circle(c.id) and ci.type = 'course'),
                                        nullif(c.data_snapshot ->> 'program', ''))),
           'student', p.full_name, 'center', ce.name, 'center_code', ce.code, 'created_at', c.created_at,
           'department', (select ci.type from public.circles ci where ci.id = private.certificate_circle(c.id)),
           'signatures', coalesce((select jsonb_agg(sg || jsonb_build_object('signature_key', private.signature_key_of((sg ->> 'user_id')::uuid), 'signed_at', c.approved_at) order by o)
                                     from jsonb_array_elements(coalesce(c.reissue -> 'snapshot', c.template_snapshot) -> 'signatories') with ordinality t(sg, o)), '[]'::jsonb))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.id = p_cert
$$;

create or replace function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean, p_committee uuid[]) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with k as (
    select (c.template_snapshot ->> 'kind') = 'course_completion' as course,
           exists (select 1 from private.certificate_committee(c.id)) as has_committee,
           private.certificate_circle(c.id) as circle_id
      from public.certificates c where c.id = p_cert
  ), chain as (
    select s.id, s.user_id,
           case when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'courses_supervisor') then 'مشرف قسم الدورات' else s.title end as title,
           case when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'courses_supervisor') then 3
                when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'academy_director') then 5
                when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'general_supervisor') then 6
                else null end as rank
      from public.signatories s where s.active
  ), x as (
    select null::uuid as id, m.user_id, 'عضو لجنة الاختبار'::text as title, 2 as rank
      from private.certificate_committee(p_cert) m
     where (select has_committee from k) and m.user_id = any (coalesce(p_committee, '{}'))
    union all
    select h.id, h.user_id, h.title, h.rank from chain h
     where h.rank is not null and coalesce((select course or has_committee from k), false)
    union all
    select null::uuid, r.user_id, 'المشرف العام'::text, 6
      from public.user_global_roles r join public.profiles gp on gp.id = r.user_id and gp.active
     where r.role = 'general_supervisor' and coalesce((select course or has_committee from k), false)
    union all
    select s.id, s.user_id, coalesce((select h.title from chain h where h.id = s.id and h.rank is not null), s.title),
           case when coalesce((select course or has_committee from k), false) then coalesce((select h.rank from chain h where h.id = s.id), 7) else 1 end
      from public.signatories s where s.active and s.id = any (coalesce(p_signatories, '{}'))
    union all
    select s.id, s.user_id, s.title, case when coalesce((select course or has_committee from k), false) then 4 else 2 end
      from public.signatories s join public.certificates c on c.id = p_cert
      join public.center_memberships m on m.user_id = s.user_id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
     where s.active and coalesce(p_supervisor, false)
    union all
    -- معلم الدورة: المعلم الرئيسي لحلقة الشهادة؛ بمسمى «معلم الدورة» (أو مسمى تسجيله موقّعاً)
    select s.id, t.user_id, case when coalesce((select course or has_committee from k), false) then 'معلم الدورة' else s.title end, case when coalesce((select course or has_committee from k), false) then 1 else 3 end
      from public.circle_teachers t
      left join public.signatories s on s.user_id = t.user_id and s.active
     where coalesce(p_teacher, false) and t.circle_id = (select circle_id from k) and t.kind = 'main' and t.valid_to is null
       and (s.id is not null or coalesce((select course or has_committee from k), false))
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name, 'honorific', p.honorific)
                            order by g.rank, p.full_name), '[]'::jsonb)
    from (select distinct on (x.user_id, case when x.rank in (3, 4) then x.rank else 0 end) x.* from x order by x.user_id, case when x.rank in (3, 4) then x.rank else 0 end, x.rank) g
    join public.profiles p on p.id = g.user_id
$$;

-- مشرف الدورات ومشرف المركز إن كانا شخصاً واحداً يظهر بالتوقيعين (حالة خاصة بقرار المالك)؛ وغيرهما لا يتكرر.
revoke all on function private.certificate_circle(uuid) from public, anon, authenticated;
grant execute on function private.certificate_circle(uuid) to service_role;
