-- D264: (1) جنس الطالب وتاريخ ميلاده من ملفه عند الرسم إن غابا من لقطة الشهادة (شهادات البرامج لا تحفظ الجنس)،
-- فتصدر «الطالبة/المولودة/أتمّت» للأنثى وتُملأ {birth_date}؛
-- (2) قسم شهادة اختبار البرنامج بلا حلقة: «الدورات» إن كان الطالب مسجلاً في حلقة دورة باسم برنامج الشهادة (استثناء القراءة العربية)؛
-- (3) الموقّعون بأدوار الإدارة (مشرف الدورات ومدير الأكاديمية والمشرف العام) يظهرون تلقائياً في شهادة الدورة/اللجنة،
-- أما غيرهم من الموقّعين المسجَّلين فلا يظهرون إلا باختيار الموافق.
create or replace function private.certificate_render_data(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'verify_code', c.verify_code,
           'template', coalesce(c.reissue -> 'snapshot', c.template_snapshot), 'reissue', c.reissue is not null, 'issued_at', c.issued_at,
           'data', c.data_snapshot || jsonb_build_object('gender', coalesce(nullif(c.data_snapshot ->> 'gender', ''), p.gender), 'birth_date', p.birth_date),
           'student', p.full_name, 'center', ce.name, 'center_code', ce.code, 'created_at', c.created_at,
           'department', coalesce(
             (select ci.type from public.circles ci
               where ci.id = coalesce((select e.circle_id from public.exams e where c.related_entity_type = 'exam' and e.id = c.related_entity_id),
                                      (select k.circle_id from public.courses k where c.related_entity_type = 'course' and k.id = c.related_entity_id))),
             (select 'course' from public.enrollments en join public.circles ci on ci.id = en.circle_id
               where c.related_entity_type = 'exam' and en.student_id = c.student_id and en.status = 'active' and ci.type = 'course'
                 and nullif(c.data_snapshot ->> 'program', '') is not null
                 and replace(regexp_replace(ci.name, '(^|\s)ال', '\1', 'g'), ' ', '')
                     like '%' || replace(regexp_replace(c.data_snapshot ->> 'program', '(^|\s)ال', '\1', 'g'), ' ', '') || '%'
               limit 1)),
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
           exists (select 1 from private.certificate_committee(c.id)) as has_committee
      from public.certificates c where c.id = p_cert
  ), chain as (
    select s.id, s.user_id, s.title,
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
    select s.id, s.user_id, s.title,
           case when coalesce((select course or has_committee from k), false) then coalesce((select h.rank from chain h where h.id = s.id), 7) else 1 end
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
