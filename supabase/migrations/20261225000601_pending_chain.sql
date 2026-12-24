-- spec/126: «بانتظار إجرائي» بحسب مسار الاعتماد: المركز، ثم مدير القسم (خطوة جديدة لنتائج الاختبارات)، ثم الإدارة للشهادات.
-- البند يظهر عند صاحب الدور الحالي وحده، وإن خلا المستوى من حساب نشط انتقل إلى الذي يليه.

-- ---------------------------------------------------------------- الأدوار
-- صاحب الدور في خطوة «المركز»: مشرف المركز، وإلا مدير القسم، وإلا الإدارة
create function private.center_turn_users(p_center uuid, p_qualifier text, p_exclude uuid) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  with sup as (
    select distinct m.user_id from public.center_memberships m
     where m.center_id = p_center and m.role = 'center_supervisor' and m.active and private.actor_ok(m.user_id)
       and m.user_id is distinct from p_exclude),
  head as (
    select g.user_id from public.user_global_roles g
     where g.role = case p_qualifier when 'course' then 'courses_supervisor' else 'hifz_supervisor' end
       and private.actor_ok(g.user_id) and g.user_id is distinct from p_exclude)
  select user_id from sup
  union all select user_id from head where not exists (select 1 from sup)
  union all select distinct g.user_id from public.user_global_roles g
   where not exists (select 1 from sup) and not exists (select 1 from head)
     and g.role in ('admin', 'academy_director', 'general_supervisor', 'secretary') and private.actor_ok(g.user_id)
$$;

create function private.department_heads(p_qualifier text) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select g.user_id from public.user_global_roles g
   where g.role = case p_qualifier when 'course' then 'courses_supervisor' else 'hifz_supervisor' end and private.actor_ok(g.user_id)
$$;

-- خطوة المركز في شهادات البرامج: مشرف المركز، ومدير التحفيظ إن خلا المركز من مشرف
create function private.can_center_step(p_user uuid, p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.is_center_supervisor(p_user, p_center)
      or (private.actor_ok(p_user) and p_user in (select u from private.center_turn_users(p_center, 'hifz', null) u)
          and p_user in (select h from private.department_heads('hifz') h))
$$;

-- ---------------------------------------------------------------- الحالة الجديدة
alter table public.exams drop constraint exams_status_check;
alter table public.exams add constraint exams_status_check
  check (status in ('pending_approval', 'draft', 'scheduled', 'scoring', 'scored', 'pending_department', 'approved', 'reopened', 'cancelled'));
alter table public.exams
  add column center_approved_by uuid references public.profiles (id),
  add column center_approved_at timestamptz;
alter table public.certificates drop constraint certificates_status_check;
alter table public.certificates add constraint certificates_status_check
  check (status in ('pending_center', 'pending_department', 'pending_signatures', 'rendering', 'issued', 'rejected', 'revoked'));

-- كل موضع يعدّ الشهادة «معلّقة» يشمل المنتظِرة مدير القسم
do $patch$
declare
  r record;
  v_def text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('private', 'public') and p.prosrc like '%(''pending_center'', ''pending_signatures''%' loop
    v_def := pg_get_functiondef(r.oid);
    execute replace(v_def, '(''pending_center'', ''pending_signatures''', '(''pending_center'', ''pending_department'', ''pending_signatures''');
  end loop;

  -- صفحة الدورة: ليست خريجة قبل مدير القسم
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'private' and p.prosrc like '%c.status <> ''pending_center''%' and p.prosrc like '%exam_sum%' loop
    v_def := pg_get_functiondef(r.oid);
    v_def := replace(v_def, 'c.status <> ''pending_center''', 'c.status not in (''pending_center'', ''pending_department'')');
    execute replace(v_def, 'bool_or(status = ''scored'') as any_scored', 'bool_or(status in (''scored'', ''pending_department'')) as any_scored');
  end loop;

  -- خطوة المركز في الشهادات لمن يخلف المشرف الغائب
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'private' and p.proname in ('center_approve_certificates', 'center_reject_certificates', 'center_pending_certificates',
                                                          'certificate_detail', 'get_certificate') loop
    v_def := pg_get_functiondef(r.oid);
    v_def := replace(v_def, 'private.is_center_supervisor(v_actor, c.center_id)', 'private.can_center_step(v_actor, c.center_id)');
    execute replace(v_def, 'private.is_center_supervisor((select auth.uid()), c.center_id)', 'private.can_center_step((select auth.uid()), c.center_id)');
  end loop;

  v_def := pg_get_functiondef('private.center_approve_certificates(uuid[])'::regprocedure);
  if position('set status = ''pending_signatures'', center_approved_by' in v_def) = 0 then raise exception 'spec/126: center_approve_certificates تغيّرت'; end if;
  v_def := replace(v_def, 'set status = ''pending_signatures'', center_approved_by',
    'set status = case when exists (select 1 from private.department_heads(''hifz'')) then ''pending_department'' else ''pending_signatures'' end, center_approved_by');
  -- الإدارة لا تُشعَر إلا بما وصلها
  if position('from public.exams e where e.id = v_x;' in v_def) = 0 then raise exception 'spec/126: إشعار الإدارة تغيّر'; end if;
  execute replace(v_def, 'from public.exams e where e.id = v_x;', 'from public.exams e where e.id = v_x and e.status <> ''pending_department'';');
end
$patch$;

-- آخر قرار لمشرف المركز في كشف البرنامج: إلى مدير القسم إن بقي ناجحون ينتظرونه
create or replace function private.finish_program_exam_center(p_exam uuid) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from public.certificates where related_entity_type = 'exam' and related_entity_id = p_exam and status = 'pending_center') then
    return;
  end if;
  if exists (select 1 from public.certificates where related_entity_type = 'exam' and related_entity_id = p_exam and status = 'pending_department') then
    update public.exams set status = 'pending_department', center_approved_by = (select auth.uid()), center_approved_at = now()
     where id = p_exam and status = 'scored';
  else
    update public.exams set status = 'approved', approved_by = (select auth.uid()), approved_at = now() where id = p_exam and status = 'scored';
  end if;
end
$$;

-- ---------------------------------------------------------------- الاعتماد على خطوتين
create or replace function private.approve_exam(p_exam uuid, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
  v_q text;
  v_stands_as_head boolean;
  v_certs int := 0;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  v_q := private.exam_qualifier(e.kind);
  -- خطوة القسم لا تكفي فيها صلاحية المركز
  perform private.require_perm('exams.approve', case when e.status = 'pending_department' then null else e.center_id end, v_q);
  perform private.check_version(p_expected_version, e.version);
  if e.status not in ('scored', 'pending_department') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scored'));
  end if;
  if exists (select 1 from public.exam_candidates c where c.exam_id = e.id
             and not exists (select 1 from public.exam_results r where r.exam_id = e.id and r.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;

  if e.status = 'scored' then
    -- كشف البرنامج يعتمده مشرف المركز من صفحة الشهادات
    if e.kind = 'program_final' and exists (select 1 from public.certificates c
         where c.related_entity_type = 'exam' and c.related_entity_id = e.id and c.status = 'pending_center') then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_exam_center_step'));
    end if;
    -- مركز بلا مشرف ومعتمِده مدير القسم: خطوتاه واحدة
    v_stands_as_head := v_actor in (select h from private.department_heads(v_q) h)
                    and v_actor in (select u from private.center_turn_users(e.center_id, v_q, null) u);
    if exists (select 1 from private.department_heads(v_q)) and not v_stands_as_head then
      update public.exams set status = 'pending_department', center_approved_by = v_actor, center_approved_at = now()
       where id = e.id returning * into e;
      return to_jsonb(e);
    end if;
  end if;

  update public.exams set status = 'approved', approved_by = v_actor, approved_at = now() where id = e.id returning * into e;
  if e.kind = 'program_final' then
    update public.certificates set status = 'pending_signatures'
     where related_entity_type = 'exam' and related_entity_id = e.id and status = 'pending_department';
    get diagnostics v_certs = row_count;
    if v_certs > 0 then
      perform private.notify_permitted('certificates.approve', e.center_id, null, 'certificate_pending',
        'كشف شهادات بانتظار موافقتك', e.title || ' · اعتمده مدير القسم', '/certificates', 'exam', e.id);
    end if;
    return to_jsonb(e);
  end if;
  perform private.apply_course_final(e.id);
  if e.kind <> 'course_final' then return to_jsonb(e); end if;
  -- D280: أسماء اللجنة في كشف الدورة إن كان بلا أعضاء
  if e.course_id is not null and not exists (select 1 from public.course_committee_members m where m.course_id = e.course_id) then
    insert into public.course_committee_members (course_id, position, title, name)
    select e.course_id, row_number() over (order by x.o, x.name), 'أعضاء اللجنة', left(x.name, 120)
      from (select 1 as o, btrim(p.full_name) as name from public.exam_committee m join public.profiles p on p.id = m.user_id where m.exam_id = e.id
            union all select 2, n from unnest(e.external_examiners) n) x;
  end if;
  return to_jsonb(e) || jsonb_build_object('certificates', private.request_course_certificates_on_approval(e.id));
end
$$;

-- خطوة إلى الوراء مع سبب: مدير القسم إلى مشرف المركز، ومشرف المركز إلى الرصد
create function private.return_exam(p_exam uuid, p_reason text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
  v_q text;
  v_to uuid[];
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  v_q := private.exam_qualifier(e.kind);
  perform private.require_perm('exams.approve', case when e.status = 'pending_department' then null else e.center_id end, v_q);
  perform private.check_version(p_expected_version, e.version);
  if not (e.status = 'pending_department' or (e.status = 'scored' and e.kind <> 'program_final')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_returnable'));
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) not between 3 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;

  if e.status = 'pending_department' then
    select array_agg(u) into v_to from private.center_turn_users(e.center_id, v_q, null) u;
    update public.certificates set status = 'pending_center', center_approved_by = null, center_approved_at = null
     where related_entity_type = 'exam' and related_entity_id = e.id and status = 'pending_department';
    update public.exams set status = 'scored', center_approved_by = null, center_approved_at = null where id = e.id returning * into e;
  else
    v_to := array[e.examiner_id];
    update public.exams set status = 'reopened' where id = e.id returning * into e;
  end if;
  perform private.notify(u, 'exam_returned', 'أُعيد إليك اختبار', e.title || ' · ' || btrim(p_reason), '/exams/' || e.id, 'exam', e.id)
     from unnest(v_to) u where u is distinct from v_actor;
  return to_jsonb(e);
end
$$;
create function public.return_exam(p_exam uuid, p_reason text, p_expected_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.return_exam(p_exam, p_reason, p_expected_version) $$;

-- ---------------------------------------------------------------- الإشعارات تتبع المسار
do $patch$
declare
  v_def text := pg_get_functiondef('private.exam_notify()'::regprocedure);
  v_old text;
  v_new text;
begin
  -- بانتظار اعتماد الإنشاء: صاحب الدور وحده
  v_old := 'perform private.notify_permitted(''exams.approve'', new.center_id, private.exam_qualifier(new.kind), ''exam_pending'',
      ''اختبار بانتظار اعتمادك'', new.title, v_link, ''exam'', new.id);';
  v_new := 'perform private.notify(u, ''exam_pending'', ''اختبار بانتظار اعتمادك'', new.title, v_link, ''exam'', new.id)
       from private.center_turn_users(new.center_id, private.exam_qualifier(new.kind), null) u where u is distinct from (select auth.uid());';
  v_def := replace(v_def, E'\r\n', E'\n');
  v_old := replace(v_old, E'\r\n', E'\n');
  if position(v_old in v_def) = 0 then raise exception 'spec/126: exam_notify (الإنشاء) تغيّر'; end if;
  v_def := replace(v_def, v_old, v_new);
  -- وصل مدير القسم؛ وما أعاده هو له إشعاره (exam_returned)
  v_old := 'new.status = ''scored'' and old.status is distinct from ''scored''';
  if position(v_old in v_def) = 0 then raise exception 'spec/126: exam_notify (الرصد) تغيّر'; end if;
  v_def := replace(v_def, v_old, 'new.status = ''scored'' and old.status not in (''scored'', ''pending_department'')');
  v_old := '-- اعتُمدت النتائج: الطالب وولي أمره';
  if position(v_old in v_def) = 0 then raise exception 'spec/126: exam_notify (الاعتماد) تغيّر'; end if;
  v_def := replace(v_def, v_old, 'if tg_op = ''UPDATE'' and new.status = ''pending_department'' and old.status is distinct from new.status then
    perform private.notify(h, ''exam_department'', ''نتائج اختبار بانتظار اعتمادك'', new.title, v_link, ''exam'', new.id)
       from private.department_heads(private.exam_qualifier(new.kind)) h where h is distinct from (select auth.uid());
  end if;
  ' || v_old);
  execute v_def;
end
$patch$;

drop trigger notifications_staff_wa on public.notifications;
create trigger notifications_staff_wa after insert on public.notifications for each row
  when (new.kind in ('exam_scored', 'program_cert_center', 'exam_department', 'exam_returned', 'exam_approved', 'certificate_pending',
                     'certificate_rejected', 'certificates_issued'))
  execute function private.queue_staff_wa();

do $patch$
declare
  v_def text := pg_get_functiondef('private.staff_wa_stale(public.staff_wa_queue)'::regprocedure);
  v_old constant text := 'when q.kind = ''exam_approved'' then';
begin
  if position(v_old in v_def) = 0 then raise exception 'spec/126: staff_wa_stale تغيّرت'; end if;
  execute replace(v_def, v_old, 'when q.kind = ''exam_department'' then not exists (select 1 from public.exams e where e.id = q.entity_id and e.status = ''pending_department'')
    when q.kind = ''exam_returned'' then not exists (select 1 from public.exams e where e.id = q.entity_id and e.status in (''scored'', ''reopened''))
    ' || v_old);
end
$patch$;

-- ---------------------------------------------------------------- العدّادات: «بانتظار الاعتماد» تشمل خطوة القسم
do $patch$
declare
  r record;
  v_def text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('private', 'public') and p.prosrc like '%(''scoring'',''scored'',''scheduled'')%' loop
    v_def := pg_get_functiondef(r.oid);
    v_def := replace(v_def, '(''scoring'',''scored'',''scheduled'')', '(''scoring'',''scored'',''pending_department'',''scheduled'')');
    execute replace(v_def, 'status=''scored''', 'status in (''scored'',''pending_department'')');
  end loop;
end
$patch$;

-- ---------------------------------------------------------------- «بانتظار إجرائي»
create or replace function private.my_pending_actions() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'since') from (
    -- مسارات الاعتماد (الطلبيات، نتائج الدورات، ...): متدرجة أصلاً
    select jsonb_build_object('kind', 'approval', 'type', a ->> 'entity_type', 'title', coalesce(a -> 'entity' ->> 'kind', 'طلب') || ' ' || coalesce(a -> 'entity' ->> 'number', '') || ': ' || coalesce(a -> 'entity' ->> 'title', ''),
                              'detail', 'الخطوة: ' || coalesce(a ->> 'step_name', '') || coalesce(' · ' || (a -> 'entity' ->> 'center'), '') || case when (a ->> 'escalated')::boolean then ' · مُصعَّد' else '' end,
                              'link', coalesce(a -> 'entity' ->> 'link', '/requests'), 'since', a ->> 'since') as x
      from jsonb_array_elements(private.my_pending_approvals(null)) a
    union all
    -- الاختبارات: اعتماد الإنشاء ثم النتائج عند المركز، ثم النتائج عند مدير القسم
    select jsonb_build_object('kind', 'exam', 'type', e.status, 'title', e.title,
                              'detail', case e.status when 'pending_approval' then 'اختبار بانتظار اعتماد إنشائه'
                                                      when 'scored' then 'نتائج مرصودة بانتظار اعتمادك' else 'اعتمدها مشرف المركز وتنتظر اعتماد القسم' end || ' · ' || c.name,
                              'link', case when e.kind = 'program_final' and e.status = 'scored' then '/certificates?level=center' else '/exams/' || e.id end,
                              'since', e.updated_at)
      from public.exams e join public.centers c on c.id = e.center_id
     where (e.status in ('pending_approval', 'scored') and private.has_permission('exams.approve', e.center_id, private.exam_qualifier(e.kind))
            and v_actor in (select u from private.center_turn_users(e.center_id, private.exam_qualifier(e.kind), null) u))
        or (e.status = 'scored' and e.kind = 'program_final' and private.can_center_step(v_actor, e.center_id))
        or (e.status = 'pending_department' and private.has_permission('exams.approve', null, private.exam_qualifier(e.kind))
            and (v_actor in (select h from private.department_heads(private.exam_qualifier(e.kind)) h)
                 or not exists (select 1 from private.department_heads(private.exam_qualifier(e.kind)))))
    union all
    -- طلبات الشهادات (D93): الإدارة، وبعد مدير القسم
    select jsonb_build_object('kind', 'certificate', 'type', 'certificate', 'title', coalesce(ce.template_snapshot ->> 'title', 'شهادة') || ' · ' || p.full_name,
                              'detail', 'طلب شهادة بانتظار الموافقة · ' || c.name, 'link', '/certificates', 'since', ce.created_at)
      from public.certificates ce join public.centers c on c.id = ce.center_id join public.students s on s.id = ce.student_id join public.profiles p on p.id = s.profile_id
     where ce.status = 'pending_signatures' and private.has_permission('certificates.approve', ce.center_id)
    union all
    -- المصروفات والمكافآت
    select jsonb_build_object('kind', 'expense', 'type', 'expense', 'title', x.title, 'detail', 'مصروف بانتظار الموافقة · ' || x.amount || ' ' || x.currency,
                              'link', '/finance', 'since', x.created_at)
      from public.expenses x where x.status = 'pending' and private.has_permission('expenses.approve', null)
    union all
    select jsonb_build_object('kind', 'reward', 'type', 'student_reward', 'title', r.reason, 'detail', 'مكافأة بانتظار الموافقة · ' || r.amount || ' ' || r.currency,
                              'link', '/finance', 'since', r.created_at)
      from public.student_rewards r where r.status = 'proposed' and private.has_permission('rewards.approve', null)
    union all
    -- التقارير الشهرية المسودة: مشرف المركز
    select jsonb_build_object('kind', 'monthly_report', 'type', 'monthly_report', 'title', 'التقرير الشهري: ' || ci.name,
                              'detail', to_char(m.period, 'YYYY-MM') || ' · ' || c.name, 'link', '/reports/monthly/' || m.id, 'since', m.updated_at)
      from public.monthly_reports m join public.circles ci on ci.id = m.circle_id join public.centers c on c.id = m.center_id
     where m.status = 'draft' and m.teacher_id is distinct from v_actor and private.has_permission('circles.manage', m.center_id)
       and v_actor in (select u from private.center_turn_users(m.center_id, case ci.type when 'course' then 'course' else 'hifz' end, m.teacher_id) u)
    union all
    -- طلبات نقل الطلاب (D130، D154): مشرف مركز الطالب، ثم مشرف المركز المستقبِل
    select jsonb_build_object('kind', 'transfer', 'type', 'transfer', 'title', 'طلب نقل: ' || p.full_name,
                              'detail', fc.name || ' ← ' || tc.name || case when t.to_center_id <> t.center_id then ' (' || tce.name || ')' else '' end || ' · ' || coalesce(rq.full_name, ''),
                              'link', case when t.status = 'pending' then '/students/' || t.student_id || '?tab=info' else '/students?transfers=1' end, 'since', t.requested_at)
      from public.transfer_requests t join public.students s on s.id = t.student_id join public.profiles p on p.id = s.profile_id
      join public.circles fc on fc.id = t.from_circle_id join public.circles tc on tc.id = t.to_circle_id join public.centers tce on tce.id = t.to_center_id
      left join public.profiles rq on rq.id = t.requested_by
     where t.requested_by is distinct from v_actor and t.status in ('pending', 'pending_target')
       and private.has_permission('enrollments.manage', case t.status when 'pending' then t.center_id else t.to_center_id end)
       and v_actor in (select u from private.center_turn_users(case t.status when 'pending' then t.center_id else t.to_center_id end,
                                                               case fc.type when 'course' then 'course' else 'hifz' end, t.requested_by) u)
    union all
    -- فعاليات الحلقة (D141): المشرف يعتمد ما أعدّه غيره ويؤكد التنفيذ، والمعلم يعدّل المُعادة ويقرّ بما مرّ موعده
    select jsonb_build_object('kind', 'activity', 'type', a.status, 'title', private.activity_kind_ar(a.kind) || ': ' || a.title,
                              'detail', case a.status when 'submitted' then 'بانتظار اعتمادك' when 'done_teacher' then 'أقرّ المعلم بالتنفيذ، أكّده'
                                                      when 'returned' then 'أُعيدت للتعديل' else 'مرّ موعدها: أقِرّ بتنفيذها' end
                                        || ' · ' || ci.name || ' · ' || to_char(a.date, 'YYYY/MM/DD'),
                              'link', '/activities/' || a.id, 'since', a.updated_at)
      from public.circle_activities a join public.circles ci on ci.id = a.circle_id
     where (private.has_permission('activities.approve', a.center_id)
            and ((a.status = 'submitted' and a.created_by is distinct from v_actor) or a.status = 'done_teacher'))
        or (private.has_circle_perm('activities.propose', a.circle_id)
            and (a.status = 'returned' or (a.status = 'approved' and private.center_today(a.center_id) >= a.date)))
    union all
    -- D174: طلاب حلقات المعلم الذين لا اتجاه لهم أو لا يُعرف آخر موضعهم
    select jsonb_build_object('kind', 'student_data', 'type', 'student_progress', 'title', 'أكمل بيانات الحفظ: ' || p.full_name,
                              'detail', concat_ws(' و', case when sp.direction is null then 'بلا اتجاه' end,
                                                         case when private.student_last_idx(s.id) is null then 'بلا آخر موضع' end) || ' · ' || ci.name,
                              'link', '/students/' || s.id || '/edit', 'since', e.start_date)
      from public.circle_teachers ct join public.circles ci on ci.id = ct.circle_id and ci.active and ci.type = 'hifz'
      join public.enrollments e on e.circle_id = ci.id and e.status = 'active'
      join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
      left join public.student_progress sp on sp.student_id = s.id
     where ct.user_id = v_actor and ct.valid_to is null
       and (sp.direction is null or private.student_last_idx(s.id) is null)
  ) t), '[]'::jsonb);
end
$$;

-- ---------------------------------------------------------------- الامتيازات
revoke all on function private.center_turn_users(uuid, text, uuid), private.department_heads(text), private.can_center_step(uuid, uuid)
  from public, anon, authenticated;
revoke all on function private.return_exam(uuid, text, int), public.return_exam(uuid, text, int) from public, anon;
grant execute on function private.return_exam(uuid, text, int), public.return_exam(uuid, text, int) to authenticated;
