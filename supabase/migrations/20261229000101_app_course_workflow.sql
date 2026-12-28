-- spec/130 (D296): سير عمل الدورة في تطبيق المعلم.
-- (1) اختيار طالب المركز بالاسم. (2) ضم طالب من مركز آخر بموافقة المركزين، ويبقى في مركزه وحلقته.
-- (3) اختبار الدورة بلا اعتماد إنشاء ولا جدولة. (4) أسبوع الدورة عبر المزامنة.

-- أداة الترقيع المؤقتة: تستبدل موضعاً واحداً بعينه، وتفشل إن تغيّر نص الدالة
create function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n'); v_old text := replace(p_old, E'\r\n', E'\n');
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'spec/130: موضع الاستبدال في % غير متوقع: %', p_fn, p_old;
  end if;
  execute replace(v_def, v_old, replace(p_new, E'\r\n', E'\n'));
end $$;

-- ================================================================ (1) طلاب المركز بالاسم
create function private.course_center_students(p_circle uuid, p_query text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare c public.circles; v_words text[]; v_rows jsonb;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('students.teacher_edit', p_circle);
  if c.type <> 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_course'));
  end if;
  v_words := array_remove(string_to_array(private.norm_ar_name(left(coalesce(p_query, ''), 100)), ' '), '');
  -- الاسم والجنس وحدهما: لا هوية ولا جوال ولا حلقة
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'full_name', x.full_name, 'gender', x.gender) order by x.full_name, x.id), '[]')
    into v_rows
    from (select s.id, p.full_name, p.gender
            from public.students s join public.profiles p on p.id = s.profile_id
           where s.home_center_id = c.center_id and s.status = 'active'
             and (c.gender = 'mixed' or p.gender is null or p.gender = c.gender)
             and not exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = c.id and e.status = 'active')
             and not exists (select 1 from unnest(v_words) w where position(w in private.norm_ar_name(p.full_name)) = 0)
           order by p.full_name, s.id limit 51) x;
  return jsonb_build_object('items', case when jsonb_array_length(v_rows) > 50 then v_rows - 50 else v_rows end, 'more', jsonb_array_length(v_rows) > 50);
end
$$;
create function public.course_center_students(p_circle uuid, p_query text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.course_center_students(p_circle, p_query) $$;

-- تسجيل المختارين دفعة واحدة؛ والمسجَّل فيها أصلاً يُتخطى فلا تفشل إعادة الإرسال
create function private.enroll_course_students(p_circle uuid, p_students uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles; v_s uuid; v_n int := 0;
begin
  select * into c from public.circles where id = p_circle for no key update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('students.teacher_edit', p_circle);
  if c.type <> 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_course'));
  end if;
  if coalesce(cardinality(p_students), 0) not between 1 and 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('students')));
  end if;
  for v_s in select distinct u from unnest(p_students) u where u is not null loop
    if exists (select 1 from public.enrollments e where e.student_id = v_s and e.circle_id = p_circle and e.status = 'active') then continue; end if;
    perform private.enroll_student(v_s, p_circle, null, null, null);
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('enrolled', v_n);
end
$$;
create function public.enroll_course_students(p_circle uuid, p_students uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.enroll_course_students(p_circle, p_students) $$;

-- ================================================================ (2) الضم من مركز آخر
alter table public.transfer_requests
  add column kind text not null default 'transfer' check (kind in ('transfer', 'join')),
  alter column from_enrollment_id drop not null,
  alter column from_circle_id drop not null,
  add constraint transfer_requests_kind_shape check (
    case kind when 'join' then from_enrollment_id is null and from_circle_id is null and program is null and to_center_id <> center_id
              else from_enrollment_id is not null and from_circle_id is not null end);
-- نقل واحد قائم للطالب كما كان، وضم واحد قائم له إلى كل دورة
drop index public.transfer_requests_one_pending;
create unique index transfer_requests_one_pending on public.transfer_requests (student_id)
  where status in ('pending', 'pending_target') and kind = 'transfer';
create unique index transfer_requests_one_join on public.transfer_requests (student_id, to_circle_id)
  where status in ('pending', 'pending_target') and kind = 'join';

-- صاحب الخطوة الحالية: النقل كما كان، والضم لمركز الطالب ثم لقسم الدورات في مركز الدورة
create function private.transfer_step_ok(t public.transfer_requests) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case when t.kind = 'join'
    then private.has_permission('enrollments.manage', case t.status when 'pending' then t.center_id else t.to_center_id end,
                                case t.status when 'pending' then 'hifz' else 'course' end)
    else private.has_permission('enrollments.manage', case t.status when 'pending' then t.center_id else t.to_center_id end) end
$$;

create function private.request_course_join(p_circle uuid, p_student uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  c public.circles;
  s record;
  r public.transfer_requests;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('students.teacher_edit', p_circle);
  if c.type <> 'course' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_course')); end if;
  if not c.active or c.archived_at is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_not_active')); end if;
  select st.id, st.status, st.home_center_id, p.full_name, p.gender into s
    from public.students st join public.profiles p on p.id = st.profile_id where st.id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if s.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_is_not_active')); end if;
  if s.home_center_id is null or s.home_center_id = c.center_id then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_in_same_center'));
  end if;
  if exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled'));
  end if;
  if c.gender <> 'mixed' and s.gender is not null and s.gender <> c.gender then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'gender_mismatch'));
  end if;
  begin
    insert into public.transfer_requests (kind, student_id, to_circle_id, center_id, to_center_id, reason, requested_by)
    values ('join', s.id, c.id, s.home_center_id, c.center_id, btrim(coalesce(p_reason, '')), v_me) returning * into r;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('reason', 'join_request_pending'));
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end;
  perform private.notify(u, 'transfer_request', 'طلب ضم طالب من مركزك إلى دورة ينتظر موافقتك', s.full_name || ' ← ' || c.name, '/students?transfers=1', 'transfer_request', r.id)
     from private.center_turn_users(r.center_id, 'hifz', null) u where u is distinct from v_me;
  return to_jsonb(r);
end
$$;
create function public.request_course_join(p_circle uuid, p_student uuid, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.request_course_join(p_circle, p_student, p_reason) $$;

-- التنفيذ: تسجيل واحد يُضاف، ولا يُمس مركز الطالب ولا تسجيلاته
create function private.course_join_execute(p_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests; c public.circles;
begin
  select * into r from public.transfer_requests where id = p_id and kind = 'join' and status in ('pending', 'pending_target') for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into c from public.circles where id = r.to_circle_id for no key update;
  if not c.active or c.archived_at is not null or c.center_id <> r.to_center_id then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_not_active'));
  end if;
  if exists (select 1 from public.enrollments e where e.student_id = r.student_id and e.circle_id = r.to_circle_id and e.status = 'active') then return; end if;
  perform set_config('app.course_join', r.id::text, true);
  insert into public.enrollments (student_id, circle_id, center_id, start_date) values (r.student_id, c.id, c.center_id, private.center_today(c.center_id));
  perform set_config('app.course_join', '', true);
end
$$;

-- التسجيل بين المراكز: بصلاحيته، أو بتنفيذ طلب الضم نفسه لهذا الطالب وهذه الدورة
select pg_temp.patch('private.enrollments_check()',
  'if s.home_center_id <> c.center_id and not private.has_permission(''enrollments.cross_center'', c.center_id) then',
  'if s.home_center_id <> c.center_id and not private.has_permission(''enrollments.cross_center'', c.center_id)
       and not exists (select 1 from public.transfer_requests r where r.id::text = current_setting(''app.course_join'', true) and r.kind = ''join''
                         and r.student_id = new.student_id and r.to_circle_id = new.circle_id) then');

select pg_temp.patch('private.transfer_request_execute(uuid)',
  'select * into e from public.enrollments where id = r.from_enrollment_id;',
  'if r.kind = ''join'' then perform private.course_join_execute(p_id); return; end if;
  select * into e from public.enrollments where id = r.from_enrollment_id;');
-- نقل الطالب من مركزه لا ينهي دورة انضم إليها في مركز آخر
select pg_temp.patch('private.transfer_request_execute(uuid)',
  'where student_id = s.id and status = ''active'';',
  'where student_id = s.id and status = ''active''
       and not exists (select 1 from public.circles jc where jc.id = enrollments.circle_id and jc.type = ''course'' and jc.center_id <> r.center_id);');
-- ومعلم الدورة لا ينقل طالباً ليس من مركزها
select pg_temp.patch('private.request_student_transfer(uuid,uuid,text,text)',
  'select * into fc from public.circles where id = e.circle_id;',
  'select * into fc from public.circles where id = e.circle_id;
  if fc.type = ''course'' and exists (select 1 from public.students hs where hs.id = e.student_id and hs.home_center_id <> fc.center_id) then
    perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''student_from_other_center''));
  end if;');

create or replace function private.decide_transfer_request(p_id uuid, p_approve boolean, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.transfer_requests;
  v_me uuid := (select auth.uid());
  v_name text;
  v_to text;
  v_from text;
  v_join boolean;
  v_target public.transfer_requests;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status not in ('pending', 'pending_target') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'transfer_request_closed')); end if;
  -- الخطوة الأولى لمن يدير التسجيل في مركز الطالب، والثانية لمن يديره في المركز المستقبِل
  if not private.transfer_step_ok(r) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage'));
  end if;
  v_join := r.kind = 'join';
  select p.full_name into v_name from public.profiles p join public.students s on s.profile_id = p.id where s.id = r.student_id;
  v_from := case when v_join then (select name from public.centers where id = r.center_id) else (select name from public.circles where id = r.from_circle_id) end;
  select name into v_to from public.circles where id = r.to_circle_id;

  if not coalesce(p_approve, false) then
    if char_length(btrim(coalesce(p_note, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note'))); end if;
    update public.transfer_requests set status = 'rejected', decided_by = v_me, decided_at = now(), decision_note = btrim(p_note) where id = p_id returning * into r;
    perform private.notify(r.requested_by, 'transfer_request', case when v_join then 'رُفض طلب الضم' else 'رُفض طلب النقل' end, v_name || ': ' || btrim(p_note), '/students?transfers=1', 'transfer_request', r.id);
    return to_jsonb(r);
  end if;

  -- بين المراكز: موافقة المركز الحالي تنقل الطلب إلى المستقبِل، ومن يدير المركزين ينفّذه
  v_target := r;
  v_target.status := 'pending_target';
  if r.status = 'pending' and r.to_center_id <> r.center_id and not private.transfer_step_ok(v_target) then
    if not v_join and not exists (select 1 from public.enrollments where id = r.from_enrollment_id and status = 'active') then
      update public.transfer_requests set status = 'void', decided_by = v_me, decided_at = now(), decision_note = 'انتهى التسجيل قبل الاعتماد' where id = p_id;
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended'));
    end if;
    update public.transfer_requests set status = 'pending_target', from_decided_by = v_me, from_decided_at = now(),
           decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id returning * into r;
    if v_join then
      perform private.notify(u, 'transfer_request', 'طلب ضم طالب من مركز آخر إلى دورة ينتظر موافقتك', v_name || ': ' || v_from || ' ← ' || v_to, '/students?transfers=1', 'transfer_request', r.id)
         from private.center_turn_users(r.to_center_id, 'course', null) u where u is distinct from v_me;
      perform private.notify(r.requested_by, 'transfer_request', 'وافق مركز الطالب على الضم، وينتظر مشرف مركز الدورة', v_name, '/students?transfers=1', 'transfer_request', r.id);
    else
      perform private.notify_center_managers(r.to_center_id, v_me, 'طلب نقل طالب إلى مركزك ينتظر اعتمادك', v_name || ': ' || v_from || ' ← ' || v_to, '/students?transfers=1', r.id);
      perform private.notify(r.requested_by, 'transfer_request', 'وافق مشرف المركز على النقل، وينتظر المركز المستقبِل', v_name, '/students?transfers=1', 'transfer_request', r.id);
    end if;
    return to_jsonb(r);
  end if;

  perform private.transfer_request_execute(p_id);
  update public.transfer_requests set status = 'approved', decided_by = v_me, decided_at = now(),
         from_decided_by = coalesce(from_decided_by, v_me), from_decided_at = coalesce(from_decided_at, now()),
         decision_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), decision_note) where id = p_id returning * into r;
  perform private.notify(r.requested_by, 'transfer_request', case when v_join then 'انضم الطالب إلى دورتك' else 'اعتُمد طلب النقل' end,
                         v_name || ': ' || v_from || ' ← ' || v_to, '/students?transfers=1', 'transfer_request', r.id);
  perform private.notify(t.user_id, 'transfer_request', case when v_join then 'انضم طالب من مركز آخر إلى دورتك' else 'انضم طالب إلى حلقتك بالنقل' end,
                         v_name, '/students/' || r.student_id || '?tab=info', 'transfer_request', r.id)
    from public.circle_teachers t where t.circle_id = r.to_circle_id and t.valid_to is null and t.user_id <> r.requested_by;
  return to_jsonb(r);
end
$$;

-- «من» في الضم اسم مركز الطالب، فلا تتعطل نسخ التطبيق السابقة
create or replace function private.transfer_request_json(t public.transfer_requests) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', t.id, 'kind', t.kind, 'status', t.status, 'student_id', t.student_id, 'student', sp.full_name,
      'from', coalesce(fc.name, fce.name), 'to', tc.name, 'from_center', fce.name, 'to_center', tce.name, 'cross_center', t.to_center_id <> t.center_id,
      'program', h.name, 'reason', t.reason, 'requested_by', rq.full_name, 'requested_at', t.requested_at,
      'from_decided_by', fd.full_name, 'from_decided_at', t.from_decided_at, 'decided_by', dc.full_name, 'decided_at', t.decided_at, 'note', t.decision_note,
      'mine', t.requested_by = (select auth.uid()),
      'can_decide', t.requested_by is distinct from (select auth.uid())
        and t.status in ('pending', 'pending_target') and private.transfer_step_ok(t))
  from public.circles tc, public.centers fce, public.centers tce, public.students s, public.profiles sp
  left join public.circles fc on fc.id = t.from_circle_id
  left join public.hifz_programs h on h.code = t.program
  left join public.profiles rq on rq.id = t.requested_by
  left join public.profiles fd on fd.id = t.from_decided_by
  left join public.profiles dc on dc.id = t.decided_by
  where tc.id = t.to_circle_id and fce.id = t.center_id and tce.id = t.to_center_id
    and s.id = t.student_id and sp.id = s.profile_id
$$;
select pg_temp.patch('private.my_transfer_requests()',
  'or (t.status = ''pending'' and private.has_permission(''enrollments.manage'', t.center_id))
    or (t.status = ''pending_target'' and private.has_permission(''enrollments.manage'', t.to_center_id))',
  'or (t.status in (''pending'', ''pending_target'') and private.transfer_step_ok(t))');

select pg_temp.patch('private.my_pending_actions()', '''طلب نقل: '' || p.full_name', 'case t.kind when ''join'' then ''طلب ضم إلى دورة: '' else ''طلب نقل: '' end || p.full_name');
select pg_temp.patch('private.my_pending_actions()', '''detail'', fc.name || '' ← '' || tc.name', '''detail'', coalesce(fc.name, (select hc.name from public.centers hc where hc.id = t.center_id)) || '' ← '' || tc.name');
select pg_temp.patch('private.my_pending_actions()', 'case when t.status = ''pending'' then ''/students/''', 'case when t.status = ''pending'' and t.kind = ''transfer'' then ''/students/''');
select pg_temp.patch('private.my_pending_actions()', 'join public.circles fc on fc.id = t.from_circle_id join public.circles tc', 'left join public.circles fc on fc.id = t.from_circle_id join public.circles tc');
select pg_temp.patch('private.my_pending_actions()', 'private.has_permission(''enrollments.manage'', case t.status when ''pending'' then t.center_id else t.to_center_id end)', 'private.transfer_step_ok(t)');
select pg_temp.patch('private.my_pending_actions()', 'case fc.type when ''course'' then ''course'' else ''hifz'' end, t.requested_by)',
  'case when fc.type = ''course'' or (t.kind = ''join'' and t.status = ''pending_target'') then ''course'' else ''hifz'' end, t.requested_by)');

-- البحث بالهوية في الدورة: طالب المركز الآخر يظهر بالمطابقة التامة وحدها، ليُطلب ضمه
select pg_temp.patch('private.teacher_find_student(uuid,text,text)',
  'if not found then return jsonb_build_object(''found'', false); end if;',
  'if not found then
    if c.type <> ''course'' then return jsonb_build_object(''found'', false); end if;
    select st.id, st.status, p.full_name, p.gender, ce.name as center into s
      from public.students st join public.profiles p on p.id = st.profile_id join public.centers ce on ce.id = st.home_center_id
     where st.home_center_id <> c.center_id and st.status = ''active''
       and ((p_hash is not null and p.national_id_hash = p_hash) or (nullif(btrim(p_username), '''') is not null and p.username = btrim(p_username)))
     limit 1;
    if not found then return jsonb_build_object(''found'', false); end if;
    if exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = ''active'') then
      return jsonb_build_object(''found'', false, ''reason'', ''already_in_circle'');
    end if;
    if exists (select 1 from public.transfer_requests r where r.kind = ''join'' and r.student_id = s.id and r.to_circle_id = p_circle and r.status in (''pending'', ''pending_target'')) then
      return jsonb_build_object(''found'', false, ''reason'', ''join_request_pending'');
    end if;
    return jsonb_build_object(''found'', false, ''reason'', ''other_center'', ''student'', jsonb_build_object(
      ''id'', s.id, ''full_name'', s.full_name, ''gender'', s.gender, ''center'', s.center));
  end if;');

-- مشرف مركز الدورة يقرأ من انضم إليها ما دام مسجَّلاً فيها، ولا يعدّله
select pg_temp.patch('private.has_student_perm_for(uuid,text,uuid,text)',
  'or private.has_permission_for(p_actor, p_perm, s.home_center_id, p_aal)',
  'or private.has_permission_for(p_actor, p_perm, s.home_center_id, p_aal)
      or (p_perm in (''students.read'', ''attendance.read'', ''recitation.read'') and exists (
            select 1 from public.enrollments e join public.circles c on c.id = e.circle_id
             where e.student_id = s.id and e.status = ''active'' and c.type = ''course'' and c.center_id is distinct from s.home_center_id
               and private.has_permission_for(p_actor, p_perm, c.center_id, p_aal)))');
select pg_temp.patch('private.readable_student_ids(text)',
  'or s.id in (select e.student_id from public.enrollments e where e.status=''active'' and e.circle_id in (select circle_id from teaching))',
  'or s.id in (select e.student_id from public.enrollments e where e.status=''active'' and e.circle_id in (select circle_id from teaching))
    or (p_perm in (''students.read'', ''attendance.read'', ''recitation.read'') and s.id in (
          select e.student_id from public.enrollments e join public.circles c on c.id=e.circle_id
           where e.status=''active'' and c.type=''course'' and c.center_id in (select id from home_centers)))');

-- شهادة الدورة يطلبها من يملك الطلب في مركز الطالب، أو في مركز الدورة المسجَّل فيها
select pg_temp.patch('private.request_certificate(uuid,uuid,uuid,text,uuid)',
  'if not private.has_permission(''certificates.request'', s.home_center_id) then',
  'if not private.has_permission(''certificates.request'', s.home_center_id)
     and not (t.kind = ''course_completion'' and exists (
           select 1 from public.courses co join public.circles ci on ci.id = co.circle_id join public.enrollments en on en.circle_id = ci.id
            where co.id = p_related and en.student_id = s.id and en.status <> ''transferred''
              and private.has_permission(''certificates.request'', ci.center_id))) then');

-- ================================================================ (3) اختبار الدورة بلا اعتماد إنشاء
-- منشئه المعلم يعدّله ويلغيه قبل بدء الرصد
create function private.course_exam_owner(e public.exams) returns boolean
language sql stable security definer set search_path = ''
as $$
  select e.kind like 'course%' and e.circle_id is not null and e.status in ('pending_approval', 'draft', 'scheduled')
     and e.created_by = (select auth.uid()) and private.actor_ok((select auth.uid())) and private.teaches_circle_for((select auth.uid()), e.circle_id)
$$;

select pg_temp.patch('private.create_course_exam(uuid,text,text,uuid,uuid[],text[],timestamptz,uuid,jsonb)',
  'where en.circle_id = p_circle and en.status = ''active'';',
  'where en.circle_id = p_circle and en.status = ''active'';
  if cardinality(v_students) = 0 then perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''no_candidates'')); end if;');
select pg_temp.patch('private.create_course_exam(uuid,text,text,uuid,uuid[],text[],timestamptz,uuid,jsonb)',
  'where circle_id = p_circle), p_scheduled_at,', 'where circle_id = p_circle), coalesce(p_scheduled_at, now()),');
select pg_temp.patch('private.create_course_exam(uuid,text,text,uuid,uuid[],text[],timestamptz,uuid,jsonb)',
  'case when v_direct then ''draft'' else ''pending_approval'' end', '''scheduled''');
select pg_temp.patch('private.create_course_exam(uuid,text,text,uuid,uuid[],text[],timestamptz,uuid,jsonb)',
  '-- المختبِر يُشعَر من exam_notify، وبقية الأعضاء هنا؛ ومن ينتظر اعتماد إنشائه يُشعَر أعضاؤه بعده
  if v_direct then
    for v_u in select m.user_id from public.exam_committee m where m.exam_id = e.id and m.user_id not in (v_actor, e.examiner_id) loop
      perform private.notify(v_u, ''exam_assigned'', ''أُضفت إلى لجنة اختبار'', e.title, ''/exams/'' || e.id, ''exam'', e.id);
    end loop;
  end if;',
  '-- المختبِر يُشعَر من exam_notify، وبقية الأعضاء هنا
  for v_u in select m.user_id from public.exam_committee m where m.exam_id = e.id and m.user_id not in (v_actor, e.examiner_id) loop
    perform private.notify(v_u, ''exam_assigned'', ''أُضفت إلى لجنة اختبار'', e.title, ''/exams/'' || e.id, ''exam'', e.id);
  end loop;');

select pg_temp.patch('private.set_course_exam_items(uuid,jsonb,int)',
  'or (e.status = ''pending_approval'' and e.created_by = v_actor and private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, e.circle_id))', 'or private.course_exam_owner(e)');
select pg_temp.patch('private.set_course_exam_committee(uuid,uuid[],text[],int)',
  'or (e.status = ''pending_approval'' and e.created_by = v_actor and private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, e.circle_id))', 'or private.course_exam_owner(e)');

select pg_temp.patch('private.set_exam_status(uuid,text,timestamptz,int)',
  'if not (private.has_permission(''exams.create'', e.center_id, private.exam_qualifier(e.kind))',
  'if not (private.has_permission(''exams.create'', e.center_id, private.exam_qualifier(e.kind))
          or (p_status in (''scheduled'', ''cancelled'') and private.course_exam_owner(e))');
select pg_temp.patch('private.set_exam_status(uuid,text,timestamptz,int)',
  '(''draft'', ''cancelled''), (''reopened'', ''scoring''));',
  '(''draft'', ''cancelled''), (''reopened'', ''scoring''))
          or (e.kind like ''course%'' and (e.status, p_status) = (''scheduled'', ''cancelled''));');

-- المختبَرون: منشئ الاختبار يحدّثهم من طلاب دورته، والمنضم من مركز آخر واحد منهم
select pg_temp.patch('private.set_exam_candidates(uuid,uuid[],int)',
  'perform private.require_perm(''exams.create'', e.center_id, private.exam_qualifier(e.kind));',
  'if not (private.course_exam_owner(e) and not exists (
             select 1 from unnest(p_candidates) s where not exists (select 1 from public.enrollments en where en.student_id = s and en.circle_id = e.circle_id and en.status = ''active''))) then
    perform private.require_perm(''exams.create'', e.center_id, private.exam_qualifier(e.kind));
  end if;');
select pg_temp.patch('private.set_exam_candidates(uuid,uuid[],int)',
  'st.id = s and st.home_center_id = e.center_id and st.status = ''active'')',
  'st.id = s and st.status = ''active'' and (st.home_center_id = e.center_id
                        or (e.kind like ''course%'' and exists (select 1 from public.enrollments en where en.student_id = st.id and en.circle_id = e.circle_id and en.status = ''active''))))');

select pg_temp.patch('private.exam_notify()',
  'old.status = ''pending_approval'' and new.status = ''draft'' and new.kind like ''course%''',
  'old.status = ''pending_approval'' and new.status in (''draft'', ''scheduled'') and new.kind like ''course%''');

-- ما ينتظر اعتماد إنشائه الآن يصير جاهزاً للرصد، وتُشعَر لجنته
update public.exams e set status = 'scheduled', scheduled_at = coalesce(e.scheduled_at, now())
 where e.kind like 'course%' and e.status = 'pending_approval'
   and exists (select 1 from public.exam_candidates c where c.exam_id = e.id);

-- اختبارات دورات المعلم ولجانه بكل حالاتها (التطبيق)
create function private.my_course_exams() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
        'id', e.id, 'title', e.title, 'kind', e.kind, 'status', e.status, 'version', e.version, 'scheduled_at', e.scheduled_at,
        'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type), 'center', ce.name,
        'criteria', e.template_snapshot -> 'criteria', 'scheme', e.template_snapshot ->> 'scheme',
        'committee', (select coalesce(jsonb_agg(jsonb_build_object('user_id', p.id, 'name', p.full_name) order by p.full_name), '[]')
                        from public.exam_committee m join public.profiles p on p.id = m.user_id where m.exam_id = e.id),
        'external', to_jsonb(e.external_examiners),
        'candidates', (select count(*) from public.exam_candidates x where x.exam_id = e.id),
        'scored', (select count(*) from public.exam_results r where r.exam_id = e.id),
        'passed', (select count(*) from public.exam_results r where r.exam_id = e.id and r.passed),
        -- من سُجّل في الدورة بعد إنشاء الاختبار
        'late_students', (select count(*) from public.enrollments en where en.circle_id = e.circle_id and en.status = 'active'
                            and not exists (select 1 from public.exam_candidates x where x.exam_id = e.id and x.student_id = en.student_id)),
        'can_edit', private.course_exam_owner(e),
        'can_score', e.examiner_id = v_actor or private.is_exam_committee(e.id, e.center_id, v_actor))
      order by (e.status = 'approved'), coalesce(e.scheduled_at, e.created_at) desc, e.id)
      from (select x.* from public.exams x
             where x.kind like 'course%' and x.circle_id is not null and x.status <> 'cancelled'
               and (x.examiner_id = v_actor or private.teaches_circle_for(v_actor, x.circle_id) or private.is_exam_committee(x.id, x.center_id, v_actor))
             order by (x.status = 'approved'), x.created_at desc limit 100) x0
      join public.exams e on e.id = x0.id
      join public.circles c on c.id = e.circle_id join public.centers ce on ce.id = e.center_id), '[]'::jsonb);
end
$$;
create function public.my_course_exams() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_course_exams() $$;

-- ================================================================ (4) أسبوع الدورة عبر المزامنة
select pg_temp.patch('private.sync_dispatch(text,jsonb)',
  'when ''exam_scores.submit'' then',
  'when ''course_week.record'' then
      return private.record_course_week((p ->> ''p_circle'')::uuid, (p ->> ''p_week_end'')::date, p ->> ''p_lessons'', (p ->> ''p_surah'')::int,
                                        (p ->> ''p_sessions'')::int, p -> ''p_items'', (p ->> ''p_base_version'')::int);
    when ''exam_scores.submit'' then');
select pg_temp.patch('private.sync_op_scope(text,jsonb)', 'elsif p_type = ''weekly_attendance.record'' then', 'elsif p_type in (''weekly_attendance.record'', ''course_week.record'') then');
select pg_temp.patch('private.teacher_offline_snapshot(uuid)',
  '''recording_mode'', c.recording_mode,',
  '''recording_mode'', c.recording_mode,
        ''course_week'', case when c.type = ''course'' and c.recording_mode = ''weekly'' then jsonb_build_object(
            ''has_surah'', private.circle_has_surah(c.id), ''next_due'', private.course_week_due(c.id),
            ''sessions_default'', least(7, greatest(1, private.circle_scheduled_days(c.id, v_today - 6, v_today))),
            ''last_surah'', (select jsonb_build_object(''surah'', w.current_surah, ''week_end'', w.week_end) from public.course_week_records w
                            where w.circle_id = c.id and w.current_surah is not null order by w.week_end desc limit 1),
            ''records'', (select coalesce(jsonb_agg(jsonb_build_object(''week_end'', w.week_end, ''lessons'', w.lessons, ''current_surah'', w.current_surah,
                               ''sessions_count'', w.sessions_count, ''version'', w.version) order by w.week_end), ''[]'')
                          from public.course_week_records w where w.circle_id = c.id and w.week_end >= v_from)) end,');

-- ================================================================ الامتيازات
revoke all on function private.transfer_step_ok(public.transfer_requests), private.course_join_execute(uuid), private.course_exam_owner(public.exams)
  from public, anon, authenticated;
revoke all on function private.course_center_students(uuid, text), public.course_center_students(uuid, text),
  private.enroll_course_students(uuid, uuid[]), public.enroll_course_students(uuid, uuid[]),
  private.request_course_join(uuid, uuid, text), public.request_course_join(uuid, uuid, text),
  private.my_course_exams(), public.my_course_exams() from public, anon, authenticated;
grant execute on function private.course_center_students(uuid, text), public.course_center_students(uuid, text),
  private.enroll_course_students(uuid, uuid[]), public.enroll_course_students(uuid, uuid[]),
  private.request_course_join(uuid, uuid, text), public.request_course_join(uuid, uuid, text),
  private.my_course_exams(), public.my_course_exams() to authenticated;
notify pgrst, 'reload schema';
