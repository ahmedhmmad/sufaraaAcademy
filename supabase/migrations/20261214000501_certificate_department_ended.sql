-- D264 تتمة: تسجيل الطالب في حلقة الدورة ينتهي بإتمامها، فيُحتسب القسم من أي تسجيل (منتهٍ أو فعّال) لا الفعّال وحده.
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
               where c.related_entity_type = 'exam' and en.student_id = c.student_id and ci.type = 'course'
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
