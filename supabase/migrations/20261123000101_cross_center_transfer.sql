-- D154 (spec/64 §7، بطلب المالك 2026-11-23؛ ينفّذ D130-م بالخيار أ ويعدّل D3/D103): نقل الطالب إلى مركز آخر بطلب المعلم،
-- باعتماد مشرف مركزه (pending) ثم مشرف المركز المستقبِل (pending_target)، ثم آلياً بسجله كله.
-- موافقة مقدّم الطلب تُحتسب: من يدير التسجيل في المركز الحالي تُحتسب خطوته الأولى، ومن يديره في المركزين يُنفَّذ طلبه فوراً.

-- ---------------------------------------------------------------- الجدول
alter table public.transfer_requests
  add column to_center_id uuid references public.centers (id),
  add column from_decided_by uuid references public.profiles (id),
  add column from_decided_at timestamptz;
update public.transfer_requests set to_center_id = center_id where to_center_id is null;
alter table public.transfer_requests alter column to_center_id set not null;
alter table public.transfer_requests drop constraint transfer_requests_status_check;
alter table public.transfer_requests add constraint transfer_requests_status_check
  check (status in ('pending', 'pending_target', 'approved', 'rejected', 'cancelled', 'void'));
-- طلب واحد قائم للطالب في أي خطوة
drop index public.transfer_requests_one_pending;
create unique index transfer_requests_one_pending on public.transfer_requests (student_id) where status in ('pending', 'pending_target');
create index transfer_requests_to_center_idx on public.transfer_requests (to_center_id, status);

-- يراها طالبها، ومن يدير التسجيل في أي من المركزين، ومن يقرأ الطالب
drop policy transfer_requests_select on public.transfer_requests;
create policy transfer_requests_select on public.transfer_requests for select to authenticated
  using (requested_by = (select auth.uid()) or private.has_permission('enrollments.manage', center_id)
         or private.has_permission('enrollments.manage', to_center_id) or private.has_student_perm('students.read', student_id));

-- ---------------------------------------------------------------- التنفيذ
-- بعد اكتمال الموافقات (تتحقق منها الدالة المستدعية). داخل المركز: كنقل D103 بصلاحية المنفّذ.
-- بين المراكز: تُنهى كل تسجيلاته القائمة «منقول»، ويصير مركزه المستقبِل، ويُسجَّل في الحلقة المطلوبة؛ وسجله السابق يبقى بمراكزه.
create function private.transfer_request_execute(p_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests; s public.students; e public.enrollments; tc public.circles; v_new uuid;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  select * into e from public.enrollments where id = r.from_enrollment_id;
  if e.status <> 'active' then
    update public.transfer_requests set status = 'void', decided_by = (select auth.uid()), decided_at = now(), decision_note = 'انتهى التسجيل قبل الاعتماد' where id = p_id;
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended'));
  end if;
  if r.to_center_id = r.center_id then
    perform private.transfer_student(r.student_id, r.from_enrollment_id, r.to_circle_id, null, null);
  else
    select * into s from public.students where id = r.student_id for update;
    if s.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_is_not_active')); end if;
    select * into tc from public.circles where id = r.to_circle_id;
    if not tc.active or tc.archived_at is not null or tc.center_id <> r.to_center_id then perform private.raise_error('not_found'); end if;
    if not exists (select 1 from public.centers where id = r.to_center_id and active) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
    end if;
    update public.enrollments set status = 'transferred', end_date = greatest(start_date, current_date)
     where student_id = s.id and status = 'active';
    update public.students set home_center_id = r.to_center_id where id = s.id;
    insert into public.enrollments (student_id, circle_id, center_id, start_date) values (s.id, tc.id, tc.center_id, current_date);
  end if;
  if r.program is not null then
    select id into v_new from public.enrollments where student_id = r.student_id and circle_id = r.to_circle_id and status = 'active' order by created_at desc limit 1;
    update public.enrollments set program = r.program where id = v_new and program is distinct from r.program;
  end if;
end
$$;

-- إشعار من يدير التسجيل في مركز (مشرفه وأميره ومن يملك الصلاحية فيه)
create function private.notify_center_managers(p_center uuid, p_except uuid, p_title text, p_body text, p_link text, p_id uuid) returns void
language sql security definer set search_path = ''
as $$
  select private.notify(m.user_id, 'transfer_request', p_title, p_body, p_link, 'transfer_request', p_id)
  from (select distinct m.user_id from public.center_memberships m
         where m.center_id = p_center and m.active and m.role in ('center_supervisor', 'centers_amir') and m.user_id is distinct from p_except) m
$$;

-- ---------------------------------------------------------------- الطلب
drop function public.request_student_transfer(uuid, uuid, text, text);
drop function private.request_student_transfer(uuid, uuid, text, text);
create function private.request_student_transfer(p_enrollment uuid, p_to_circle uuid, p_program text, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.enrollments; fc public.circles; tc public.circles; r public.transfer_requests; v_me uuid := (select auth.uid());
  v_from boolean; v_to boolean; v_name text;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into e from public.enrollments where id = p_enrollment;
  if not found then perform private.raise_error('not_found'); end if;
  if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
  select * into fc from public.circles where id = e.circle_id;
  v_from := private.has_permission('enrollments.manage', fc.center_id);
  if not private.teaches_circle_for(v_me, fc.id) and not v_from then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_your_circle'));
  end if;
  select * into tc from public.circles where id = p_to_circle;
  if not found or not tc.active or tc.archived_at is not null then perform private.raise_error('not_found'); end if;
  if not exists (select 1 from public.centers where id = tc.center_id and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
  end if;
  if tc.id = fc.id then perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled')); end if;
  if tc.type = 'hifz' and p_program is not null and not (p_program = any (tc.programs)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  v_to := private.has_permission('enrollments.manage', tc.center_id);
  begin
    insert into public.transfer_requests (student_id, from_enrollment_id, from_circle_id, to_circle_id, center_id, to_center_id, program, reason, requested_by)
    values (e.student_id, e.id, fc.id, tc.id, fc.center_id, tc.center_id, case when tc.type = 'hifz' then p_program end, btrim(coalesce(p_reason, '')), v_me)
    returning * into r;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('reason', 'transfer_request_pending'));
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end;
  select p.full_name into v_name from public.profiles p join public.students s on s.profile_id = p.id where s.id = e.student_id;

  -- موافقة مقدّم الطلب تُحتسب في الخطوة التي يملكها
  if v_from and (tc.center_id = fc.center_id or v_to) then
    perform private.transfer_request_execute(r.id);
    update public.transfer_requests set status = 'approved', from_decided_by = v_me, from_decided_at = now(), decided_by = v_me, decided_at = now() where id = r.id returning * into r;
    return to_jsonb(r);
  end if;
  if v_from then
    update public.transfer_requests set status = 'pending_target', from_decided_by = v_me, from_decided_at = now() where id = r.id returning * into r;
    perform private.notify_center_managers(tc.center_id, v_me, 'طلب نقل طالب إلى مركزك ينتظر اعتمادك', v_name || ': ' || fc.name || ' ← ' || tc.name, '/students?transfers=1', r.id);
    return to_jsonb(r);
  end if;
  perform private.notify_center_managers(fc.center_id, v_me, 'طلب نقل طالب ينتظر اعتمادك', v_name || ': ' || fc.name || ' ← ' || tc.name, '/students/' || e.student_id || '?tab=info', r.id);
  return to_jsonb(r);
end
$$;

-- ---------------------------------------------------------------- القرار
drop function public.decide_transfer_request(uuid, boolean, text);
drop function private.decide_transfer_request(uuid, boolean, text);
create function private.decide_transfer_request(p_id uuid, p_approve boolean, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests; v_me uuid := (select auth.uid()); v_center uuid; v_name text; v_to text; v_from text;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status not in ('pending', 'pending_target') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'transfer_request_closed')); end if;
  -- الخطوة الأولى لمن يدير التسجيل في مركز الطالب، والثانية لمن يديره في المركز المستقبِل
  v_center := case r.status when 'pending' then r.center_id else r.to_center_id end;
  if not private.has_permission('enrollments.manage', v_center) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage'));
  end if;
  select p.full_name into v_name from public.profiles p join public.students s on s.profile_id = p.id where s.id = r.student_id;
  select name into v_from from public.circles where id = r.from_circle_id;
  select name into v_to from public.circles where id = r.to_circle_id;

  if not coalesce(p_approve, false) then
    if char_length(btrim(coalesce(p_note, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note'))); end if;
    update public.transfer_requests set status = 'rejected', decided_by = v_me, decided_at = now(), decision_note = btrim(p_note) where id = p_id returning * into r;
    perform private.notify(r.requested_by, 'transfer_request', 'رُفض طلب النقل', v_name || ': ' || btrim(p_note), '/students?transfers=1', 'transfer_request', r.id);
    return to_jsonb(r);
  end if;

  -- بين المراكز: موافقة المركز الحالي تنقل الطلب إلى المستقبِل، ومن يدير المركزين ينفّذه
  if r.status = 'pending' and r.to_center_id <> r.center_id and not private.has_permission('enrollments.manage', r.to_center_id) then
    perform 1 from public.enrollments where id = r.from_enrollment_id and status = 'active';
    if not found then
      update public.transfer_requests set status = 'void', decided_by = v_me, decided_at = now(), decision_note = 'انتهى التسجيل قبل الاعتماد' where id = p_id;
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended'));
    end if;
    update public.transfer_requests set status = 'pending_target', from_decided_by = v_me, from_decided_at = now(),
           decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id returning * into r;
    perform private.notify_center_managers(r.to_center_id, v_me, 'طلب نقل طالب إلى مركزك ينتظر اعتمادك', v_name || ': ' || v_from || ' ← ' || v_to, '/students?transfers=1', r.id);
    perform private.notify(r.requested_by, 'transfer_request', 'وافق مشرف المركز على النقل، وينتظر المركز المستقبِل', v_name, '/students?transfers=1', 'transfer_request', r.id);
    return to_jsonb(r);
  end if;

  perform private.transfer_request_execute(p_id);
  update public.transfer_requests set status = 'approved', decided_by = v_me, decided_at = now(),
         from_decided_by = coalesce(from_decided_by, v_me), from_decided_at = coalesce(from_decided_at, now()),
         decision_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), decision_note) where id = p_id returning * into r;
  perform private.notify(r.requested_by, 'transfer_request', 'اعتُمد طلب النقل', v_name || ': ' || v_from || ' ← ' || v_to, '/students?transfers=1', 'transfer_request', r.id);
  perform private.notify(t.user_id, 'transfer_request', 'انضم طالب إلى حلقتك بالنقل', v_name, '/students/' || r.student_id || '?tab=info', 'transfer_request', r.id)
    from public.circle_teachers t where t.circle_id = r.to_circle_id and t.valid_to is null and t.user_id <> r.requested_by;
  return to_jsonb(r);
end
$$;

create function private.cancel_transfer_request_v2(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.requested_by <> (select auth.uid()) then perform private.raise_error('forbidden'); end if;
  if r.status not in ('pending', 'pending_target') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'transfer_request_closed')); end if;
  update public.transfer_requests set status = 'cancelled', decided_at = now() where id = p_id returning * into r;
  return to_jsonb(r);
end
$$;
create or replace function public.cancel_transfer_request(p_id uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.cancel_transfer_request_v2(p_id) $$;

-- ---------------------------------------------------------------- القراءة
-- صف طلب بأسماء الطالب والحلقتين والمركزين ومن طلب ومن قرّر، وما يحق للقارئ
create function private.transfer_request_json(t public.transfer_requests) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', t.id, 'status', t.status, 'student_id', t.student_id, 'student', sp.full_name,
      'from', fc.name, 'to', tc.name, 'from_center', fce.name, 'to_center', tce.name, 'cross_center', t.to_center_id <> t.center_id,
      'program', h.name, 'reason', t.reason, 'requested_by', rq.full_name, 'requested_at', t.requested_at,
      'from_decided_by', fd.full_name, 'from_decided_at', t.from_decided_at, 'decided_by', dc.full_name, 'decided_at', t.decided_at, 'note', t.decision_note,
      'mine', t.requested_by = (select auth.uid()),
      'can_decide', t.requested_by is distinct from (select auth.uid())
        and ((t.status = 'pending' and private.has_permission('enrollments.manage', t.center_id))
          or (t.status = 'pending_target' and private.has_permission('enrollments.manage', t.to_center_id))))
  from public.circles fc, public.circles tc, public.centers fce, public.centers tce, public.students s, public.profiles sp
  left join public.hifz_programs h on h.code = t.program
  left join public.profiles rq on rq.id = t.requested_by
  left join public.profiles fd on fd.id = t.from_decided_by
  left join public.profiles dc on dc.id = t.decided_by
  where fc.id = t.from_circle_id and tc.id = t.to_circle_id and fce.id = t.center_id and tce.id = t.to_center_id
    and s.id = t.student_id and sp.id = s.profile_id
$$;

create or replace function private.student_transfer_requests(p_student uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(private.transfer_request_json(t) order by t.requested_at desc), '[]'::jsonb)
  from public.transfer_requests t
  where t.student_id = p_student
    and (t.requested_by = (select auth.uid()) or private.has_permission('enrollments.manage', t.center_id)
         or private.has_permission('enrollments.manage', t.to_center_id) or private.has_student_perm('students.read', t.student_id))
$$;

-- قسم «طلبات النقل» في شاشة الطلاب: طلباتي، وما ينتظر قراري، وما قُرّر في مركزي خلال 30 يوماً
create function private.my_transfer_requests() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(private.transfer_request_json(t) order by (t.status in ('pending', 'pending_target')) desc, t.requested_at desc), '[]'::jsonb)
  from public.transfer_requests t
  where private.current_user_active() and (
    t.requested_by = (select auth.uid())
    or (t.status = 'pending' and private.has_permission('enrollments.manage', t.center_id))
    or (t.status = 'pending_target' and private.has_permission('enrollments.manage', t.to_center_id))
    or (t.requested_at > now() - interval '30 days'
        and (private.has_permission('enrollments.manage', t.center_id) or private.has_permission('enrollments.manage', t.to_center_id))))
$$;

-- وجهات النقل لمن يحق له الطلب: مراكز الأكاديمية النشطة بحلقاتها ودوراتها النشطة، ومركز الطالب أولاً
create function private.transfer_destinations(p_enrollment uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.teaches_circle_for((select auth.uid()), fc.id) or private.has_permission('enrollments.manage', fc.center_id) then
    coalesce((select jsonb_agg(jsonb_build_object('center_id', ce.id, 'center', ce.name, 'circles',
        (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'programs', to_jsonb(c.programs)) order by c.type desc, c.name), '[]'::jsonb)
           from public.circles c where c.center_id = ce.id and c.active and c.archived_at is null and c.id <> fc.id))
      order by (ce.id = fc.center_id) desc, ce.name)
      from public.centers ce where ce.active), '[]'::jsonb) end
  from public.enrollments e join public.circles fc on fc.id = e.circle_id
  where e.id = p_enrollment and e.status = 'active'
$$;

-- ---------------------------------------------------------------- الواجهة العامة
create function public.request_student_transfer(p_enrollment uuid, p_to_circle uuid, p_program text default null, p_reason text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.request_student_transfer(p_enrollment, p_to_circle, p_program, p_reason) $$;
create function public.decide_transfer_request(p_id uuid, p_approve boolean, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.decide_transfer_request(p_id, p_approve, p_note) $$;
create function public.my_transfer_requests() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_transfer_requests() $$;
create function public.transfer_destinations(p_enrollment uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.transfer_destinations(p_enrollment) $$;

revoke all on function private.transfer_request_execute(uuid), private.notify_center_managers(uuid, uuid, text, text, text, uuid),
  private.transfer_request_json(public.transfer_requests) from public, anon, authenticated;
revoke all on function private.request_student_transfer(uuid, uuid, text, text), private.decide_transfer_request(uuid, boolean, text),
  private.cancel_transfer_request_v2(uuid), private.my_transfer_requests(), private.transfer_destinations(uuid),
  public.request_student_transfer(uuid, uuid, text, text), public.decide_transfer_request(uuid, boolean, text),
  public.my_transfer_requests(), public.transfer_destinations(uuid) from public, anon;
grant execute on function private.request_student_transfer(uuid, uuid, text, text), private.decide_transfer_request(uuid, boolean, text),
  private.cancel_transfer_request_v2(uuid), private.my_transfer_requests(), private.transfer_destinations(uuid),
  public.request_student_transfer(uuid, uuid, text, text), public.decide_transfer_request(uuid, boolean, text),
  public.my_transfer_requests(), public.transfer_destinations(uuid) to authenticated;

-- ---------------------------------------------------------------- «بانتظار إجرائي» (آخر تعريف: 20261121000102، وتغيّر فرع النقل وحده)
create or replace function private.my_pending_actions() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'since') from (
    -- مسارات الاعتماد (الطلبيات، نتائج الدورات، ...)
    select jsonb_build_object('kind', 'approval', 'type', a ->> 'entity_type', 'title', coalesce(a -> 'entity' ->> 'kind', 'طلب') || ' ' || coalesce(a -> 'entity' ->> 'number', '') || ': ' || coalesce(a -> 'entity' ->> 'title', ''),
                              'detail', 'الخطوة: ' || coalesce(a ->> 'step_name', '') || coalesce(' · ' || (a -> 'entity' ->> 'center'), '') || case when (a ->> 'escalated')::boolean then ' · مُصعَّد' else '' end,
                              'link', coalesce(a -> 'entity' ->> 'link', '/requests'), 'since', a ->> 'since') as x
      from jsonb_array_elements(private.my_pending_approvals(null)) a
    union all
    -- اختبارات بانتظار اعتماد الإنشاء أو اعتماد النتائج
    select jsonb_build_object('kind', 'exam', 'type', e.status, 'title', e.title,
                              'detail', case e.status when 'pending_approval' then 'اختبار بانتظار اعتماد إنشائه' else 'نتائج مرصودة بانتظار الاعتماد' end || ' · ' || c.name,
                              'link', '/exams/' || e.id, 'since', e.updated_at)
      from public.exams e join public.centers c on c.id = e.center_id
     where e.status in ('pending_approval', 'scored') and private.has_permission('exams.approve', e.center_id, private.exam_qualifier(e.kind))
    union all
    -- طلبات الشهادات (D93)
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
    -- التقارير الشهرية المسودة (اعتمادها لمن يدير حلقات المركز)
    select jsonb_build_object('kind', 'monthly_report', 'type', 'monthly_report', 'title', 'التقرير الشهري: ' || ci.name,
                              'detail', to_char(m.period, 'YYYY-MM') || ' · ' || c.name, 'link', '/reports/monthly/' || m.id, 'since', m.updated_at)
      from public.monthly_reports m join public.circles ci on ci.id = m.circle_id join public.centers c on c.id = m.center_id
     where m.status = 'draft' and m.teacher_id is distinct from v_actor and private.has_permission('circles.manage', m.center_id)
    union all
    -- طلبات نقل الطلاب (D130، D154): الخطوة الأولى لمن يدير التسجيل في مركز الطالب، والثانية (بين المراكز) للمركز المستقبِل
    select jsonb_build_object('kind', 'transfer', 'type', 'transfer', 'title', 'طلب نقل: ' || p.full_name,
                              'detail', fc.name || ' ← ' || tc.name || case when t.to_center_id <> t.center_id then ' (' || tce.name || ')' else '' end || ' · ' || coalesce(rq.full_name, ''),
                              'link', case when t.status = 'pending' then '/students/' || t.student_id || '?tab=info' else '/students?transfers=1' end, 'since', t.requested_at)
      from public.transfer_requests t join public.students s on s.id = t.student_id join public.profiles p on p.id = s.profile_id
      join public.circles fc on fc.id = t.from_circle_id join public.circles tc on tc.id = t.to_circle_id join public.centers tce on tce.id = t.to_center_id
      left join public.profiles rq on rq.id = t.requested_by
     where t.requested_by is distinct from v_actor
       and ((t.status = 'pending' and private.has_permission('enrollments.manage', t.center_id))
         or (t.status = 'pending_target' and private.has_permission('enrollments.manage', t.to_center_id)))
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
  ) t), '[]'::jsonb);
end
$$;
