-- spec/49 (D130، بطلب المالك 2026-11-19): المعلم يطلب نقل طالب من حلقاته إلى حلقة أو دورة في مركزه، ويعتمده مشرف المركز.
-- الاعتماد ينفّذ النقل كما في D103 (transfer_student). مشرف المركز والإدارة نقلهم فوري كما هو.

create table public.transfer_requests (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  from_enrollment_id uuid not null references public.enrollments (id),
  from_circle_id uuid not null references public.circles (id),
  to_circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  program text references public.hifz_programs (code),
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled', 'void')),
  requested_by uuid not null references public.profiles (id),
  requested_at timestamptz not null default now(),
  decided_by uuid references public.profiles (id),
  decided_at timestamptz,
  decision_note text check (char_length(decision_note) <= 500),
  check (from_circle_id <> to_circle_id)
);
-- طلب واحد قائم للطالب
create unique index transfer_requests_one_pending on public.transfer_requests (student_id) where status = 'pending';
create index transfer_requests_center_idx on public.transfer_requests (center_id, status);
create trigger trg_audit after insert or update or delete on public.transfer_requests for each row execute function private.audit_row();
alter table public.transfer_requests enable row level security;
alter table public.transfer_requests force row level security;
-- يراها طالبها، ومن يدير التسجيل في المركز، ومن يقرأ الطالب
create policy transfer_requests_select on public.transfer_requests for select to authenticated
  using (requested_by = (select auth.uid()) or private.has_permission('enrollments.manage', center_id) or private.has_student_perm('students.read', student_id));
revoke all on public.transfer_requests from public, anon, authenticated;
grant select on public.transfer_requests to authenticated;

-- المعلم يطلب: الطالب في حلقة يدرّسها، والوجهة حلقة نشطة في المركز نفسه
create function private.request_student_transfer(p_enrollment uuid, p_to_circle uuid, p_program text, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.enrollments; fc public.circles; tc public.circles; r public.transfer_requests; v_me uuid := (select auth.uid());
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into e from public.enrollments where id = p_enrollment;
  if not found then perform private.raise_error('not_found'); end if;
  if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
  select * into fc from public.circles where id = e.circle_id;
  if not private.teaches_circle_for(v_me, fc.id) and not private.has_permission('enrollments.manage', fc.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_your_circle'));
  end if;
  select * into tc from public.circles where id = p_to_circle;
  if not found or not tc.active or tc.archived_at is not null then perform private.raise_error('not_found'); end if;
  if tc.center_id <> fc.center_id then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_in_center')); end if;
  if tc.id = fc.id then perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled')); end if;
  if tc.type = 'hifz' and p_program is not null and not (p_program = any (tc.programs)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  begin
    insert into public.transfer_requests (student_id, from_enrollment_id, from_circle_id, to_circle_id, center_id, program, reason, requested_by)
    values (e.student_id, e.id, fc.id, tc.id, fc.center_id, case when tc.type = 'hifz' then p_program end, btrim(coalesce(p_reason, '')), v_me)
    returning * into r;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('reason', 'transfer_request_pending'));
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end;
  -- إشعار من يدير التسجيل في المركز (مشرفه)
  perform private.notify(m.user_id, 'transfer_request', 'طلب نقل طالب ينتظر اعتمادك',
    (select full_name from public.profiles p join public.students s on s.profile_id = p.id where s.id = e.student_id) || ': ' || fc.name || ' ← ' || tc.name,
    '/students/' || e.student_id || '?tab=info', 'transfer_request', r.id)
  from public.center_memberships m where m.center_id = fc.center_id and m.active and m.role = 'center_supervisor' and m.user_id <> v_me;
  return to_jsonb(r);
end
$$;

create function private.cancel_transfer_request(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.requested_by <> (select auth.uid()) then perform private.raise_error('forbidden'); end if;
  if r.status <> 'pending' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'transfer_request_closed')); end if;
  update public.transfer_requests set status = 'cancelled', decided_at = now() where id = p_id returning * into r;
  return to_jsonb(r);
end
$$;

-- مشرف المركز (enrollments.manage) يعتمد فيُنفَّذ النقل، أو يرفض بسبب
create function private.decide_transfer_request(p_id uuid, p_approve boolean, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.transfer_requests; e public.enrollments; v_new uuid; v_me uuid := (select auth.uid());
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('enrollments.manage', r.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage'));
  end if;
  if r.status <> 'pending' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'transfer_request_closed')); end if;
  if not coalesce(p_approve, false) then
    if char_length(btrim(coalesce(p_note, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note'))); end if;
    update public.transfer_requests set status = 'rejected', decided_by = v_me, decided_at = now(), decision_note = btrim(p_note) where id = p_id returning * into r;
    perform private.notify(r.requested_by, 'transfer_request', 'رُفض طلب النقل', btrim(p_note), '/students/' || r.student_id || '?tab=info', 'transfer_request', r.id);
    return to_jsonb(r);
  end if;
  -- يسقط الطلب إن تغيّر حال الطالب بطريق آخر
  select * into e from public.enrollments where id = r.from_enrollment_id;
  if e.status <> 'active' then
    update public.transfer_requests set status = 'void', decided_by = v_me, decided_at = now(), decision_note = 'انتهى التسجيل قبل الاعتماد' where id = p_id;
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended'));
  end if;
  perform private.transfer_student(r.student_id, r.from_enrollment_id, r.to_circle_id, null, null);
  if r.program is not null then
    select id into v_new from public.enrollments where student_id = r.student_id and circle_id = r.to_circle_id and status = 'active' order by created_at desc limit 1;
    update public.enrollments set program = r.program where id = v_new and program is distinct from r.program;
  end if;
  update public.transfer_requests set status = 'approved', decided_by = v_me, decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id returning * into r;
  perform private.notify(r.requested_by, 'transfer_request', 'اعتُمد طلب النقل', null, '/students/' || r.student_id || '?tab=info', 'transfer_request', r.id);
  perform private.notify(t.user_id, 'transfer_request', 'انضم طالب إلى حلقتك بالنقل', null, '/students/' || r.student_id || '?tab=info', 'transfer_request', r.id)
    from public.circle_teachers t where t.circle_id = r.to_circle_id and t.valid_to is null and t.user_id <> r.requested_by;
  return to_jsonb(r);
end
$$;

-- طلبات طالب (لصفحته) بأسماء الحلقات ومن طلب ومن قرّر
create function private.student_transfer_requests(p_student uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'status', t.status, 'from', fc.name, 'to', tc.name, 'program', h.name, 'reason', t.reason,
      'requested_by', rq.full_name, 'requested_at', t.requested_at, 'decided_by', dc.full_name, 'decided_at', t.decided_at, 'note', t.decision_note,
      'mine', t.requested_by = (select auth.uid()), 'can_decide', t.status = 'pending' and private.has_permission('enrollments.manage', t.center_id) and t.requested_by <> (select auth.uid()))
    order by t.requested_at desc), '[]'::jsonb)
  from public.transfer_requests t join public.circles fc on fc.id = t.from_circle_id join public.circles tc on tc.id = t.to_circle_id
  left join public.hifz_programs h on h.code = t.program
  left join public.profiles rq on rq.id = t.requested_by left join public.profiles dc on dc.id = t.decided_by
  where t.student_id = p_student
    and (t.requested_by = (select auth.uid()) or private.has_permission('enrollments.manage', t.center_id) or private.has_student_perm('students.read', t.student_id))
$$;

create function public.request_student_transfer(p_enrollment uuid, p_to_circle uuid, p_program text default null, p_reason text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.request_student_transfer(p_enrollment, p_to_circle, p_program, p_reason) $$;
create function public.cancel_transfer_request(p_id uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.cancel_transfer_request(p_id) $$;
create function public.decide_transfer_request(p_id uuid, p_approve boolean, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.decide_transfer_request(p_id, p_approve, p_note) $$;
create function public.student_transfer_requests(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.student_transfer_requests(p_student) $$;
revoke all on function private.request_student_transfer(uuid, uuid, text, text), private.cancel_transfer_request(uuid), private.decide_transfer_request(uuid, boolean, text),
  private.student_transfer_requests(uuid), public.request_student_transfer(uuid, uuid, text, text), public.cancel_transfer_request(uuid),
  public.decide_transfer_request(uuid, boolean, text), public.student_transfer_requests(uuid) from public, anon;
grant execute on function private.request_student_transfer(uuid, uuid, text, text), private.cancel_transfer_request(uuid), private.decide_transfer_request(uuid, boolean, text),
  private.student_transfer_requests(uuid), public.request_student_transfer(uuid, uuid, text, text), public.cancel_transfer_request(uuid),
  public.decide_transfer_request(uuid, boolean, text), public.student_transfer_requests(uuid) to authenticated;

-- «بانتظار إجرائي»: طلبات النقل لمشرف المركز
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
    -- طلبات نقل الطلاب من المعلمين (D130): لمشرف المركز ومن يملك إدارة التسجيل فيه
    select jsonb_build_object('kind', 'transfer', 'type', 'transfer', 'title', 'طلب نقل: ' || p.full_name,
                              'detail', fc.name || ' ← ' || tc.name || ' · ' || coalesce(rq.full_name, ''), 'link', '/students/' || t.student_id || '?tab=info', 'since', t.requested_at)
      from public.transfer_requests t join public.students s on s.id = t.student_id join public.profiles p on p.id = s.profile_id
      join public.circles fc on fc.id = t.from_circle_id join public.circles tc on tc.id = t.to_circle_id
      left join public.profiles rq on rq.id = t.requested_by
     where t.status = 'pending' and t.requested_by is distinct from v_actor and private.has_permission('enrollments.manage', t.center_id)
  ) t), '[]'::jsonb);
end
$$;

-- وجهات النقل لمعلم الحلقة: حلقات المركز ودوراته النشطة (المعلم لا يرى غير حلقاته عادةً)
create function private.transfer_targets(p_circle uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.teaches_circle_for((select auth.uid()), fc.id) or private.has_permission('enrollments.manage', fc.center_id) then
    coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'programs', to_jsonb(c.programs), 'sub_code', c.sub_code, 'group_note', c.group_note) order by c.type desc, c.name)
      from public.circles c where c.center_id = fc.center_id and c.active and c.archived_at is null and c.id <> fc.id), '[]'::jsonb) end
  from public.circles fc where fc.id = p_circle
$$;
create function public.transfer_targets(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.transfer_targets(p_circle) $$;
revoke all on function private.transfer_targets(uuid), public.transfer_targets(uuid) from public, anon;
grant execute on function private.transfer_targets(uuid), public.transfer_targets(uuid) to authenticated;
