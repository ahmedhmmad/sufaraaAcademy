-- spec/125 §5-6 و§5-9:
-- (1) معلم الدورة يضيف إلى دورته طالباً من مركزها بالهوية ولو كان في حلقة تحفيظ أو دورة أخرى.
-- (2) من له حلقة تحفيظ نشطة لا يعدّل معلمُ الدورة بياناته ولا خطته (يبقى ذلك لمعلم التحفيظ).

create function private.teacher_circle_may(p_circle uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select not exists (select 1 from public.circles c where c.id = p_circle and c.type = 'course')
      or not exists (select 1 from public.enrollments e join public.circles h on h.id = e.circle_id
                      where e.student_id = p_student and e.status = 'active' and h.type = 'hifz' and h.active)
$$;
revoke all on function private.teacher_circle_may(uuid, uuid) from public, anon, authenticated;
-- has_student_perm_for لـ security definer فلا يلزم منح

do $patch$
declare v_def text; v_new text;
begin
  -- البحث: في الدورة يُستثنى المسجَّل فيها وحدها، ولا يُعرض غير الاسم والجنس
  v_def := pg_get_functiondef('private.teacher_find_student(uuid,text,text)'::regprocedure);
  v_new := replace(v_def, 'if exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = ''active'') then',
    'if c.type = ''course'' then
    if exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = ''active'') then
      return jsonb_build_object(''found'', false, ''reason'', ''already_in_circle'');
    end if;
    if s.status <> ''active'' then return jsonb_build_object(''found'', false, ''reason'', ''student_inactive''); end if;
    return jsonb_build_object(''found'', true, ''student'', jsonb_build_object(
      ''id'', s.id, ''full_name'', s.full_name, ''gender'', s.gender, ''last_circle'', null, ''ended_on'', null));
  end if;

  if exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = ''active'') then');
  if v_new = v_def then raise exception 'patch teacher_find_student'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.enroll_student(uuid,uuid,date,uuid,text)'::regprocedure);
  v_new := replace(v_def, 'and not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = ''active'')) then',
    'and (c.type = ''course'' or not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = ''active''))) then');
  if v_new = v_def then raise exception 'patch enroll_student'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.has_student_perm_for(uuid,text,uuid,text)'::regprocedure);
  v_new := replace(v_def, 'where e.student_id = s.id and e.status = ''active'' and private.teaches_circle_for(p_actor, e.circle_id)))',
    'where e.student_id = s.id and e.status = ''active'' and private.teaches_circle_for(p_actor, e.circle_id)
                and (p_perm not in (''students.edit'', ''students.edit_progress'', ''students.edit_approved'', ''students.teacher_edit'', ''students.reset_password'', ''plans.manage'', ''juz.confirm_completion'')
                     or private.teacher_circle_may(e.circle_id, s.id))))');
  if v_new = v_def then raise exception 'patch has_student_perm_for'; end if;
  execute v_new;
end
$patch$;
