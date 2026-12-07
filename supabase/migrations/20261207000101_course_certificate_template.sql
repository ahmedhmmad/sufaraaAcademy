-- spec/104: قالب شهادة إتمام الدورة بالنص المعتمد.
-- (1) لقطة الشهادة تحفظ جنس الطالب ومكان ميلاده عند الطلب (لصيغ المذكر والمؤنث و«المولود في …»)، فلا يتغير ما صدر؛
-- (2) ترتيب التوقيعات لشهادة الدورة وحدها من اليمين: المعلم، ثم مشرف قسم الدورات، ثم مشرف المركز، ثم باقي المختارين (مدير الأكاديمية)؛
--     وباقي الأنواع على ترتيب D93 كما هو؛ (3) نص قالب «إتمام دورة» النشط بالنص المعتمد.

create or replace function private.certificate_eligibility(p_kind text, p_student uuid, p_related uuid, p_justification text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v jsonb; v_juz int;
begin
  if p_kind = 'course_completion' then
    select jsonb_build_object('related_type', case when e.id = p_related then 'exam' else 'course' end,
                              'course', coalesce(co.title, e.title), 'grade', x.grade, 'score', x.total) into v
      from public.exam_results x join public.exams e on e.id = x.exam_id left join public.courses co on co.id = e.course_id
     where (e.course_id = p_related or (e.id = p_related and e.course_id is null))
       and x.student_id = p_student and e.kind = 'course_final' and e.status = 'approved' and x.passed
     order by x.total desc limit 1;
  elsif p_kind in ('juz_pass', 'khatm') then
    select jsonb_build_object('related_type', 'exam', 'exam', e.title, 'grade', x.grade, 'score', x.total,
                              'juz', (select a.juz from ref.ayahs a where a.idx = e.scope_start_idx)) into v
      from public.exam_results x join public.exams e on e.id = x.exam_id
     where x.exam_id = p_related and x.student_id = p_student and e.status = 'approved' and x.passed
       and e.kind = case p_kind when 'khatm' then 'khatm' else 'juz_test' end;
    if v is not null and p_kind = 'khatm' then
      select count(distinct juz) into v_juz from public.student_juz_completions where student_id = p_student;
      if v_juz < 30 then v := null; end if;
    end if;
  else
    if char_length(btrim(coalesce(p_justification, ''))) < 3 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('justification'), 'reason', 'justification_required'));
    end if;
    v := jsonb_build_object('related_type', null, 'reason', btrim(p_justification));
  end if;
  if v is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_eligible')); end if;
  return v || coalesce((select jsonb_build_object('gender', p.gender, 'birth_place', s.birth_place)
                          from public.students s join public.profiles p on p.id = s.profile_id where s.id = p_student), '{}'::jsonb);
end
$$;

-- الطلبات التي لم تصدر بعد تأخذ الجنس ومكان الميلاد الآن؛ الصادرة لا تُمس
update public.certificates c
   set data_snapshot = c.data_snapshot || jsonb_build_object('gender', p.gender, 'birth_place', s.birth_place)
  from public.students s join public.profiles p on p.id = s.profile_id
 where s.id = c.student_id and c.status in ('pending_signatures', 'rendering');

create or replace function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with k as (select (c.template_snapshot ->> 'kind') = 'course_completion' as course from public.certificates c where c.id = p_cert)
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name, 'honorific', p.honorific) order by g.rank), '[]'::jsonb)
    from (
      select distinct on (x.id) x.id, x.user_id, x.title, x.rank from (
        -- المختارون: في شهادة الدورة مشرف قسم الدورات (2) قبل غيره (4، مدير الأكاديمية آخراً)
        select s.id, s.user_id, s.title,
               case when not coalesce((select course from k), false) then 1
                    when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'courses_supervisor') then 2
                    else 4 end as rank
          from public.signatories s where s.active and s.id = any (coalesce(p_signatories, '{}'))
        union all
        select s.id, s.user_id, s.title, case when coalesce((select course from k), false) then 3 else 2 end
          from public.signatories s join public.certificates c on c.id = p_cert
          join public.center_memberships m on m.user_id = s.user_id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
         where s.active and coalesce(p_supervisor, false)
        union all
        -- المعلم: يمين شهادة الدورة (1)، وآخر غيرها كما في D93 (3)
        select s.id, s.user_id, s.title, case when coalesce((select course from k), false) then 1 else 3 end
          from public.signatories s join public.certificates c on c.id = p_cert
          join public.exams e on e.id = c.related_entity_id or (c.related_entity_type = 'course' and e.course_id = c.related_entity_id)
          join public.circle_teachers t on t.circle_id = e.circle_id and t.user_id = s.user_id and t.kind = 'main' and t.valid_to is null
         where s.active and coalesce(p_teacher, false)
      ) x order by x.id, x.rank
    ) g join public.profiles p on p.id = g.user_id
$$;

-- نص قالب «إتمام دورة» النشط بالنص المعتمد (يبقى قابلاً للتعديل من إعدادات الشهادات)
update public.certificate_templates
   set body = 'تشهد أكاديمية سفراء القرآن بأن {student_word} {student} و{born} في {birth_place} قد {completed} دورة {course} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.'
 where kind = 'course_completion' and active;
