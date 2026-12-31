-- D300 (spec/132): التسجيل والنقل داخل المركز بلا موافقة، وبين المراكز بموافقة المشرفَين.
-- للطالب حلقة تحفيظ واحدة في المركز، ومعها أي عدد من الدورات: الدورة لا تُنهي تسجيلاً، والحلقة لا تُنهي إلا حلقة تحفيظ.
-- يعدّل D130 وD154 وD186.

create or replace function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n'); v_old text := replace(p_old, E'\r\n', E'\n');
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'spec/132: موضع الاستبدال في % غير متوقع: %', p_fn, p_old;
  end if;
  execute replace(v_def, v_old, replace(p_new, E'\r\n', E'\n'));
end $$;

-- ================================================================ (1) حلقة التحفيظ الواحدة في المركز
-- طلب نقل بلا حلقة مصدر: طالب مركز آخر ليست له حلقة تحفيظ الآن
alter table public.transfer_requests drop constraint transfer_requests_kind_shape;
alter table public.transfer_requests add constraint transfer_requests_kind_shape check (
  case kind
    when 'join' then from_enrollment_id is null and from_circle_id is null and program is null and to_center_id <> center_id
    else (from_enrollment_id is null) = (from_circle_id is null) and (from_enrollment_id is not null or to_center_id <> center_id)
  end);

-- إشعار النقل المباشر: مشرف المركز ومعلمو الحلقتين، عدا من نفّذه
create function private.notify_center_move(p_request uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests; v_me uuid := (select auth.uid()); v_name text; v_from text; v_to text;
begin
  select * into r from public.transfer_requests where id = p_request;
  select p.full_name into v_name from public.profiles p join public.students s on s.profile_id = p.id where s.id = r.student_id;
  select name into v_from from public.circles where id = r.from_circle_id;
  select name into v_to from public.circles where id = r.to_circle_id;
  perform private.notify_center_managers(r.to_center_id, v_me, 'نُقل طالب داخل المركز', v_name || ': ' || v_from || ' ← ' || v_to, '/students/' || r.student_id || '?tab=info', r.id);
  perform private.notify(t.user_id, 'transfer_request', case when t.circle_id = r.to_circle_id then 'انضم طالب إلى حلقتك بالنقل' else 'انتقل طالب من حلقتك' end,
                         v_name || ': ' || v_from || ' ← ' || v_to, case when t.circle_id = r.to_circle_id then '/students/' || r.student_id || '?tab=info' else '/students?transfers=1' end,
                         'transfer_request', r.id)
    from (select distinct on (ct.user_id) ct.user_id, ct.circle_id from public.circle_teachers ct
           where ct.circle_id in (r.from_circle_id, r.to_circle_id) and ct.valid_to is null and ct.user_id is distinct from v_me
           order by ct.user_id, (ct.circle_id = r.to_circle_id) desc) t;
end
$$;

-- يُنهي حلقات التحفيظ الأخرى للطالب في المركز (الدورات لا تُمس)، ويسقط طلب نقله القائم، ويسجّل النقل في سجل الطلبات
create function private.leave_center_hifz(p_student uuid, p_to_circle uuid, p_program text) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare e record; c public.circles; v_me uuid := (select auth.uid()); v_id uuid; v_any boolean := false;
begin
  select * into c from public.circles where id = p_to_circle;
  for e in select x.id, x.circle_id from public.enrollments x join public.circles ci on ci.id = x.circle_id
            where x.student_id = p_student and x.status = 'active' and ci.type = 'hifz' and x.center_id = c.center_id and x.circle_id <> c.id
            order by x.created_at desc for update of x loop
    v_any := true;
    update public.enrollments set status = 'transferred', end_date = greatest(start_date, current_date) where id = e.id;
    update public.transfer_requests set status = 'void', decided_at = now(), decision_note = 'نُقل الطالب داخل المركز قبل الاعتماد'
     where from_enrollment_id = e.id and kind = 'transfer' and status in ('pending', 'pending_target');
    if v_me is not null then
      insert into public.transfer_requests (student_id, from_enrollment_id, from_circle_id, to_circle_id, center_id, to_center_id, program, reason, status,
                                            requested_by, from_decided_by, from_decided_at, decided_by, decided_at)
      values (p_student, e.id, e.circle_id, c.id, c.center_id, c.center_id, p_program, 'تسجيل مباشر في حلقة أخرى بالمركز', 'approved', v_me, v_me, now(), v_me, now())
      returning id into v_id;
      perform private.notify_center_move(v_id);
    end if;
  end loop;
  return v_any;
end
$$;

select pg_temp.patch('private.enroll_student(uuid,uuid,date,uuid,text)',
  '  e public.enrollments;
begin',
  '  e public.enrollments;
  v_moved boolean := false;
begin');
select pg_temp.patch('private.enroll_student(uuid,uuid,date,uuid,text)',
  '  -- D147/D186: معلم الحلقة يسجّل فيها طالباً من مركزها ليس له تسجيل نشط في أي حلقة (جديد أو منتهٍ تسجيله)؛
  -- ومن في حلقة نشطة يُنقل بطلب نقل (D154)
', '  -- D300: معلم الحلقة أو الدورة يسجّل فيها أي طالب نشط من مركزها بلا موافقة
');
select pg_temp.patch('private.enroll_student(uuid,uuid,date,uuid,text)',
  ' and s.status = ''active'')
          and (c.type = ''course'' or not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = ''active''))) then',
  ' and s.status = ''active'')) then');
select pg_temp.patch('private.enroll_student(uuid,uuid,date,uuid,text)',
  '    if found then return to_jsonb(e); end if;
  end if;
',
  '    if found then return to_jsonb(e); end if;
  end if;
  -- D300: للطالب حلقة تحفيظ واحدة في المركز، فتسجيله في أخرى ينقله إليها؛ ودوراته باقية
  if c.type = ''hifz'' then
    perform 1 from public.students where id = p_student for update;
    if not exists (select 1 from public.enrollments x where x.student_id = p_student and x.circle_id = c.id and x.status = ''active'') then
      v_moved := private.leave_center_hifz(p_student, c.id, p_program);
    end if;
  end if;
');
select pg_temp.patch('private.enroll_student(uuid,uuid,date,uuid,text)',
  'coalesce(p_start_date, current_date)', 'case when v_moved then current_date else coalesce(p_start_date, current_date) end');

-- النقل المباشر للمشرف: بين حلقتي تحفيظ أو بين دورتين، والنقل إلى مركز آخر يُنهي حلقة التحفيظ وحدها
select pg_temp.patch('private.transfer_student(uuid,uuid,uuid,uuid,integer)',
  'where student_id = s.id and status = ''active'';',
  'where student_id = s.id and status = ''active'' and exists (select 1 from public.circles hc where hc.id = enrollments.circle_id and hc.type = ''hifz'');');
select pg_temp.patch('private.transfer_student(uuid,uuid,uuid,uuid,integer)',
  '      select * into oc from public.circles where id = e.circle_id;
',
  '      select * into oc from public.circles where id = e.circle_id;
      if exists (select 1 from public.circles tc where tc.id = p_to_circle and tc.type <> oc.type) then
        perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''transfer_kind_mismatch''));
      end if;
');

-- تسجيل من كشف المعلم (D225): الدورة لا تسحب الطالب من دورة أخرى
select pg_temp.patch('private.teacher_sheet_enroll_existing(uuid,uuid,date,text,boolean)',
  '  -- النقل من حلقة من النوع نفسه فقط (تحفيظ إلى تحفيظ، دورة إلى دورة)؛ والدورة تبقى مع الحلقة (طلب المالك)
  if exists (',
  '  -- النقل بين حلقات التحفيظ وحدها؛ والدورات تجتمع معها ومع بعضها (D300)
  if c.type <> ''course'' and exists (');

-- ملف نموذج الطلاب: تسجيل الطالب في دورة لا يمنع تسجيله في حلقة، ولا العكس
select pg_temp.patch('private.students_form_run(jsonb,boolean,text,text,integer)',
  'elsif exists (select 1 from public.enrollments e2 where e2.student_id = v_student.id and e2.status = ''active'') then',
  'elsif v_circle.type = ''hifz'' and exists (select 1 from public.enrollments e2 join public.circles c2 on c2.id = e2.circle_id
                                                    where e2.student_id = v_student.id and e2.status = ''active'' and c2.type = ''hifz'') then');

-- ================================================================ (2) طلب النقل
create or replace function private.transfer_request_execute(p_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests; s public.students; e public.enrollments; fc public.circles; tc public.circles; v_new uuid; v_name text;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if r.kind = 'join' then perform private.course_join_execute(p_id); return; end if;
  -- المصرَّح له تحقّق منه المستدعي (request_student_transfer أو decide_transfer_request)
  select * into s from public.students where id = r.student_id for update;
  if s.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_is_not_active')); end if;
  if s.home_center_id <> r.center_id and r.from_enrollment_id is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_center_changed'));
  end if;
  if r.from_enrollment_id is not null then
    select * into e from public.enrollments where id = r.from_enrollment_id;
    if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
    select * into fc from public.circles where id = e.circle_id;
  end if;
  select * into tc from public.circles where id = r.to_circle_id;
  if not tc.active or tc.archived_at is not null or tc.center_id <> r.to_center_id then perform private.raise_error('not_found'); end if;
  if fc.type <> tc.type then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'transfer_kind_mismatch')); end if;
  if exists (select 1 from public.enrollments x where x.student_id = s.id and x.circle_id = tc.id and x.status = 'active') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled'));
  end if;

  if r.to_center_id = r.center_id then
    update public.enrollments set status = 'transferred', end_date = greatest(start_date, current_date) where id = e.id;
    if tc.type = 'hifz' then perform private.leave_center_hifz(s.id, tc.id, r.program); end if;
  else
    if not exists (select 1 from public.centers where id = r.to_center_id and active) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
    end if;
    -- D300: ينتقل بحلقة التحفيظ وحدها، وتبقى دوراته كلها
    update public.enrollments set status = 'transferred', end_date = greatest(start_date, current_date)
     where student_id = s.id and status = 'active' and exists (select 1 from public.circles hc where hc.id = enrollments.circle_id and hc.type = 'hifz');
    update public.students set home_center_id = r.to_center_id where id = s.id;
  end if;
  insert into public.enrollments (student_id, circle_id, center_id, start_date) values (s.id, tc.id, tc.center_id, current_date) returning id into v_new;
  if r.program is not null then
    update public.enrollments set program = r.program where id = v_new and program is distinct from r.program;
  end if;
  if r.to_center_id <> r.center_id and r.from_circle_id is not null then
    select p.full_name into v_name from public.profiles p where p.id = s.profile_id;
    perform private.notify(t.user_id, 'transfer_request', 'انتقل طالب من حلقتك إلى مركز آخر', v_name || ': ' || fc.name || ' ← ' || tc.name, '/students?transfers=1', 'transfer_request', r.id)
      from public.circle_teachers t where t.circle_id = r.from_circle_id and t.valid_to is null
       and t.user_id is distinct from (select auth.uid()) and t.user_id is distinct from r.requested_by;
  end if;
end
$$;

-- داخل المركز ينفَّذ فوراً لمعلم الحلقة، والسبب اختياري
select pg_temp.patch('private.request_student_transfer(uuid,uuid,text,text)',
  '  if tc.id = fc.id then', '  if tc.type <> fc.type then perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''transfer_kind_mismatch'')); end if;
  if fc.type = ''course'' and tc.center_id <> fc.center_id then
    perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''course_transfer_same_center''));
  end if;
  if tc.id = fc.id then');
select pg_temp.patch('private.request_student_transfer(uuid,uuid,text,text)',
  'btrim(coalesce(p_reason, '''')), v_me)',
  'case when tc.center_id = fc.center_id then coalesce(nullif(btrim(p_reason), ''''), ''نقل داخل المركز'') else btrim(coalesce(p_reason, '''')) end, v_me)');
select pg_temp.patch('private.request_student_transfer(uuid,uuid,text,text)',
  '  -- موافقة مقدّم الطلب تُحتسب في الخطوة التي يملكها
  if v_from and (tc.center_id = fc.center_id or v_to) then',
  '  -- داخل المركز بلا موافقة (D300)؛ وبين المراكز تُحتسب موافقة مقدّم الطلب في الخطوة التي يملكها
  if tc.center_id = fc.center_id or (v_from and v_to) then');
select pg_temp.patch('private.request_student_transfer(uuid,uuid,text,text)',
  'decided_by = v_me, decided_at = now() where id = r.id returning * into r;
    return to_jsonb(r);',
  'decided_by = v_me, decided_at = now() where id = r.id returning * into r;
    if tc.center_id = fc.center_id then perform private.notify_center_move(r.id); end if;
    return to_jsonb(r);');

select pg_temp.patch('private.decide_transfer_request(uuid,boolean,text)',
  'v_from := case when v_join then', 'v_from := case when v_join or r.from_circle_id is null then');
select pg_temp.patch('private.decide_transfer_request(uuid,boolean,text)',
  'if not v_join and not exists', 'if r.from_enrollment_id is not null and not exists');

-- الوجهات من نوع الحلقة نفسه؛ والدورة داخل مركزها
select pg_temp.patch('private.transfer_destinations(uuid)', 'and c.id <> fc.id))', 'and c.id <> fc.id and c.type = fc.type))');
select pg_temp.patch('private.transfer_destinations(uuid)', 'from public.centers ce where ce.active)', 'from public.centers ce where ce.active and (fc.type = ''hifz'' or ce.id = fc.center_id))');
select pg_temp.patch('private.transfer_targets(uuid)', 'and c.id <> fc.id)', 'and c.id <> fc.id and c.type = fc.type)');

-- معلم حلقة التحفيظ يطلب طالباً من مركز آخر: نقل كامل بموافقة مشرف مركزه ثم مشرف المركز المستقبِل
create function private.request_hifz_transfer_in(p_circle uuid, p_student uuid, p_program text, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_me uuid := (select auth.uid()); c public.circles; s record; e record; r public.transfer_requests;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('students.teacher_edit', p_circle);
  if c.type <> 'hifz' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_hifz')); end if;
  if not c.active or c.archived_at is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_not_active')); end if;
  if p_program is not null and not (p_program = any (c.programs)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  select st.id, st.status, st.home_center_id, p.full_name, p.gender into s
    from public.students st join public.profiles p on p.id = st.profile_id where st.id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if s.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_is_not_active')); end if;
  if s.home_center_id is null or s.home_center_id = c.center_id then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_in_center'));
  end if;
  if c.gender <> 'mixed' and s.gender is not null and s.gender <> c.gender then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'gender_mismatch'));
  end if;
  select x.id, x.circle_id into e from public.enrollments x join public.circles ci on ci.id = x.circle_id
   where x.student_id = s.id and x.status = 'active' and ci.type = 'hifz' and x.center_id = s.home_center_id order by x.created_at desc limit 1;
  begin
    insert into public.transfer_requests (student_id, from_enrollment_id, from_circle_id, to_circle_id, center_id, to_center_id, program, reason, requested_by)
    values (s.id, e.id, e.circle_id, c.id, s.home_center_id, c.center_id, p_program, btrim(coalesce(p_reason, '')), v_me) returning * into r;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('reason', 'transfer_request_pending'));
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end;
  perform private.notify(u, 'transfer_request', 'طلب نقل طالب إلى مركز آخر ينتظر اعتمادك', s.full_name || ' ← ' || c.name, '/students?transfers=1', 'transfer_request', r.id)
     from private.center_turn_users(r.center_id, 'hifz', null) u where u is distinct from v_me;
  return jsonb_build_object('id', r.id, 'status', r.status);
end
$$;
create function public.request_hifz_transfer_in(p_circle uuid, p_student uuid, p_program text default null, p_reason text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.request_hifz_transfer_in(p_circle, p_student, p_program, p_reason) $$;

-- ================================================================ (3) البحث
-- بالاسم لحلقة التحفيظ أيضاً، ومعه حلقة الطالب الحالية ليراها المعلم قبل النقل. وللدورة: الاسم والجنس وحدهما كما كان
select pg_temp.patch('private.course_center_students(uuid,text)',
  '  if c.type <> ''course'' then
    perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''circle_not_course''));
  end if;
', '');
select pg_temp.patch('private.course_center_students(uuid,text)',
  '  -- الاسم والجنس وحدهما: لا هوية ولا جوال ولا حلقة
  select coalesce(jsonb_agg(jsonb_build_object(''id'', x.id, ''full_name'', x.full_name, ''gender'', x.gender) order',
  '  -- الدورة: الاسم والجنس وحدهما؛ وحلقة التحفيظ: معهما اسم حلقته الحالية. ولا هوية ولا جوال
  select coalesce(jsonb_agg(jsonb_build_object(''id'', x.id, ''full_name'', x.full_name, ''gender'', x.gender)
                            || case when c.type = ''hifz'' then jsonb_build_object(''current_circle'', private.center_hifz_circle(x.id, c.center_id)) else ''{}''::jsonb end order');

create or replace function private.center_hifz_circle(p_student uuid, p_center uuid) returns text
language sql stable security definer set search_path = '' as $$
  select string_agg(ci.name, '، ' order by ci.name) from public.enrollments e join public.circles ci on ci.id = e.circle_id
   where e.student_id = p_student and e.status = 'active' and ci.type = 'hifz' and e.center_id = p_center
$$;

-- بالهوية: طالب المركز يُعاد ولو كان في حلقة، وطالب المركز الآخر يُعاد باسم مركزه لطلب نقله
select pg_temp.patch('private.teacher_find_student(uuid,text,text)',
  '    if c.type <> ''course'' then return jsonb_build_object(''found'', false); end if;
', '');
select pg_temp.patch('private.teacher_find_student(uuid,text,text)',
  '    if exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = ''active'') then
      return jsonb_build_object(''found'', false, ''reason'', ''already_in_circle'');
    end if;
    if exists (select 1 from public.transfer_requests r where r.kind = ''join''',
  '    if c.type = ''hifz'' then
      if exists (select 1 from public.transfer_requests r where r.kind = ''transfer'' and r.student_id = s.id and r.status in (''pending'', ''pending_target'')) then
        return jsonb_build_object(''found'', false, ''reason'', ''transfer_request_pending'');
      end if;
      return jsonb_build_object(''found'', false, ''reason'', ''other_center_transfer'', ''transfer'', jsonb_build_object(
        ''id'', s.id, ''full_name'', s.full_name, ''gender'', s.gender, ''center'', s.center));
    end if;
    if exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = ''active'') then
      return jsonb_build_object(''found'', false, ''reason'', ''already_in_circle'');
    end if;
    if exists (select 1 from public.transfer_requests r where r.kind = ''join''');
select pg_temp.patch('private.teacher_find_student(uuid,text,text)',
  '  if exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = ''active'') then
    return jsonb_build_object(''found'', false, ''reason'',
      case when exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = ''active'')
           then ''already_in_circle'' else ''in_other_circle'' end);
  end if;',
  '  if exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = ''active'') then
    return jsonb_build_object(''found'', false, ''reason'', ''already_in_circle'');
  end if;');
select pg_temp.patch('private.teacher_find_student(uuid,text,text)',
  'where e.student_id = s.id order by e.end_date desc nulls last limit 1;',
  'where e.student_id = s.id and ci.type = ''hifz'' order by (e.status = ''active'') desc, e.end_date desc nulls last limit 1;');
select pg_temp.patch('private.teacher_find_student(uuid,text,text)',
  '''last_circle'', v_last.name, ''ended_on'', v_last.end_date));',
  '''last_circle'', v_last.name, ''ended_on'', v_last.end_date, ''current_circle'', private.center_hifz_circle(s.id, c.center_id)));');

-- ================================================================ الامتيازات
revoke all on function private.notify_center_move(uuid), private.leave_center_hifz(uuid, uuid, text), private.center_hifz_circle(uuid, uuid)
  from public, anon, authenticated;
revoke all on function private.request_hifz_transfer_in(uuid, uuid, text, text), public.request_hifz_transfer_in(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function private.request_hifz_transfer_in(uuid, uuid, text, text), public.request_hifz_transfer_in(uuid, uuid, text, text) to authenticated;
notify pgrst, 'reload schema';
