-- D280 (spec/119): لجنة اختبار الدورة (أي مركز، أو اسم خارجي)، وإشعار المشرف بانتهاء الرصد، وطلب الشهادات عند الاعتماد

alter table public.exams add column external_examiners text[] not null default '{}'
  check (cardinality(external_examiners) <= 20);

-- ---------------------------------------------------------------- العضوية والقراءة والرصد
-- موظف نشط له منصب في الأكاديمية
create function private.is_committee_eligible(p_user uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.actor_ok(p_user)
     and exists (select 1 from public.profiles p where p.id = p_user and p.account_kind = 'staff')
     and (exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active)
          or exists (select 1 from public.user_global_roles r where r.user_id = p_user))
$$;

-- عضو لجنة الدورة قد يكون من مركز آخر؛ ولجنة البرنامج من المركز وحده كما كانت
create or replace function private.is_exam_committee(p_exam uuid, p_center uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.exam_committee c where c.exam_id = p_exam and c.user_id = p_user)
     and (exists (select 1 from public.center_memberships m where m.user_id = p_user and m.center_id = p_center and m.active)
          or exists (select 1 from public.exams e where e.id = p_exam and e.kind like 'course%' and private.is_committee_eligible(p_user)))
$$;

-- المختبِر يتغير مع اللجنة قبل بدء الرصد في اختبار الدورة
create or replace function private.exams_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.kind <> old.kind or new.template_id <> old.template_id or new.template_snapshot <> old.template_snapshot
     or new.center_id <> old.center_id or new.circle_id is distinct from old.circle_id
     or (new.examiner_id <> old.examiner_id and old.status <> 'pending_approval'
         and not (old.kind like 'course%' and old.status in ('draft', 'scheduled')))
     or new.scope_start_idx is distinct from old.scope_start_idx or new.scope_end_idx is distinct from old.scope_end_idx
     or new.program is distinct from old.program or new.exam_date is distinct from old.exam_date then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_core_fields_are_immutable'));
  end if;
  return new;
end
$$;

-- من يُختار للجنة: معلمو الدورة أولاً، ثم المركز، ثم بقية المراكز
create function private.course_exam_staff(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid()); c public.circles;
begin
  select * into c from public.circles where id = p_circle and type = 'course';
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('exams.create', c.center_id, 'course')
          or (private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, p_circle))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('user_id', x.id, 'name', x.full_name, 'centers', x.centers, 'group', x.grp) order by x.grp, x.full_name)
      from (select p.id, p.full_name,
                   (select string_agg(distinct ce.name, '، ') from public.center_memberships m join public.centers ce on ce.id = m.center_id
                     where m.user_id = p.id and m.active) as centers,
                   case when private.teaches_circle_for(p.id, p_circle) then 1
                        when exists (select 1 from public.center_memberships m where m.user_id = p.id and m.center_id = c.center_id and m.active) then 2
                        else 3 end as grp
              from public.profiles p
             where p.account_kind = 'staff' and p.active and private.is_committee_eligible(p.id)) x), '[]'::jsonb);
end
$$;

-- يتحقق من اللجنة ويعيد {members, external, examiner}
create function private.check_course_committee(p_circle uuid, p_committee uuid[], p_external text[]) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_m uuid[];
  v_x text[];
  v_examiner uuid;
begin
  select coalesce(array_agg(u order by o), '{}') into v_m
    from (select u, min(o) as o from unnest(coalesce(p_committee, '{}')) with ordinality t(u, o) where u is not null group by u) d;
  select coalesce(array_agg(n order by o), '{}') into v_x
    from (select btrim(n) as n, min(o) as o from unnest(coalesce(p_external, '{}')) with ordinality t(n, o)
           where btrim(coalesce(n, '')) <> '' group by btrim(n)) d;
  if cardinality(v_m) + cardinality(v_x) = 0 or cardinality(v_m) > 20 or cardinality(v_x) > 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('committee'), 'reason', 'committee_required'));
  end if;
  if exists (select 1 from unnest(v_x) n where char_length(n) not between 2 and 120) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('external'), 'reason', 'external_member_name_invalid'));
  end if;
  if exists (select 1 from unnest(v_m) u where not private.is_committee_eligible(u)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'committee_member_not_staff'));
  end if;
  if v_actor = any (v_m) then
    v_examiner := v_actor;
  elsif cardinality(v_m) > 0 then
    v_examiner := v_m[1];
  else
    -- أسماء خارجية فقط: يرصد عنها معلم الدورة
    select t.user_id into v_examiner from public.circle_teachers t
     where t.circle_id = p_circle and private.teaches_circle_for(t.user_id, p_circle)
     order by (t.user_id = v_actor) desc, (t.kind = 'main') desc, t.valid_from desc limit 1;
    v_examiner := coalesce(v_examiner, v_actor);
  end if;
  return jsonb_build_object('members', to_jsonb(v_m), 'external', to_jsonb(v_x), 'examiner', v_examiner);
end
$$;

-- ---------------------------------------------------------------- الإنشاء وتعديل اللجنة
create function private.create_course_exam(p_circle uuid, p_title text, p_kind text, p_template_id uuid, p_committee uuid[], p_external text[],
                                           p_scheduled_at timestamptz, p_client_op_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  t public.evaluation_templates;
  e public.exams;
  v_direct boolean;
  v_com jsonb;
  v_students uuid[];
  v_u uuid;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if p_kind is null or p_kind not in ('course_final', 'course_test') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  if c.type <> 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_kind_circle_type_mismatch'));
  end if;
  -- D93: المشرف ومن فوقه ينشئ مباشرة، ومعلم الدورة ينشئ بانتظار اعتماد المشرف
  v_direct := private.has_permission('exams.create', c.center_id, 'course');
  if not v_direct and not (private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, p_circle)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  if p_client_op_id is not null then
    select * into e from public.exams where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;
  select * into t from public.evaluation_templates where id = p_template_id;
  if not found then perform private.raise_error('not_found'); end if;
  if not t.active then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_inactive')); end if;
  if t.kind not like 'course%' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_kind_mismatch')); end if;
  if p_title is null or char_length(btrim(p_title)) not between 2 and 160 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;
  v_com := private.check_course_committee(p_circle, p_committee, p_external);
  select coalesce(array_agg(en.student_id), '{}') into v_students from public.enrollments en where en.circle_id = p_circle and en.status = 'active';

  insert into public.exams (title, kind, template_id, template_snapshot, circle_id, center_id, course_id, scheduled_at, examiner_id, client_op_id, status, external_examiners)
  values (btrim(p_title), p_kind, t.id,
          jsonb_build_object('name', t.name, 'version', t.version, 'kind', t.kind, 'criteria', t.criteria, 'grade_bands', t.grade_bands),
          p_circle, c.center_id, (select id from public.courses where circle_id = p_circle), p_scheduled_at, (v_com ->> 'examiner')::uuid, p_client_op_id,
          case when v_direct then 'draft' else 'pending_approval' end,
          array(select jsonb_array_elements_text(v_com -> 'external')))
  returning * into e;
  insert into public.exam_candidates (exam_id, student_id) select e.id, s from unnest(v_students) s;
  insert into public.exam_committee (exam_id, user_id) select e.id, u::uuid from jsonb_array_elements_text(v_com -> 'members') u;
  -- المختبِر يُشعَر من exam_notify، وبقية الأعضاء هنا؛ ومن ينتظر اعتماد إنشائه يُشعَر أعضاؤه بعده
  if v_direct then
    for v_u in select m.user_id from public.exam_committee m where m.exam_id = e.id and m.user_id not in (v_actor, e.examiner_id) loop
      perform private.notify(v_u, 'exam_assigned', 'أُضفت إلى لجنة اختبار', e.title, '/exams/' || e.id, 'exam', e.id);
    end loop;
  end if;
  return to_jsonb(e) || jsonb_build_object('candidates', cardinality(v_students));
end
$$;

create function private.set_course_exam_committee(p_exam uuid, p_committee uuid[], p_external text[], p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
  v_com jsonb;
  v_old uuid[];
  v_u uuid;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found or e.kind not like 'course%' or e.circle_id is null then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('exams.create', e.center_id, 'course')
          or (e.status = 'pending_approval' and e.created_by = v_actor and private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, e.circle_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  perform private.check_version(p_expected_version, e.version);
  if e.status not in ('pending_approval', 'draft', 'scheduled') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'committee_locked_after_scoring'));
  end if;
  v_com := private.check_course_committee(e.circle_id, p_committee, p_external);
  select coalesce(array_agg(user_id), '{}') into v_old from public.exam_committee where exam_id = e.id;
  delete from public.exam_committee where exam_id = e.id and not (v_com -> 'members') ? user_id::text;
  insert into public.exam_committee (exam_id, user_id) select e.id, u::uuid from jsonb_array_elements_text(v_com -> 'members') u on conflict do nothing;
  update public.exams set external_examiners = array(select jsonb_array_elements_text(v_com -> 'external')),
         -- المسؤول عن الرصد يبقى إن بقي في اللجنة
         examiner_id = case when (v_com -> 'members') ? e.examiner_id::text then e.examiner_id else (v_com ->> 'examiner')::uuid end
   where id = e.id returning * into e;
  if e.status <> 'pending_approval' then
    for v_u in select m.user_id from public.exam_committee m
                where m.exam_id = e.id and not (m.user_id = any (v_old)) and m.user_id not in (v_actor, e.examiner_id) loop
      perform private.notify(v_u, 'exam_assigned', 'أُضفت إلى لجنة اختبار', e.title, '/exams/' || e.id, 'exam', e.id);
    end loop;
  end if;
  return to_jsonb(e);
end
$$;

-- ---------------------------------------------------------------- الانتقالات: أي عضو في لجنة الدورة كالمختبِر
create or replace function private.set_exam_status(p_exam uuid, p_status text, p_scheduled_at timestamptz, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
  v_ok boolean;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  -- D93: المعلم المختار للرصد يبدأ الرصد وينهيه؛ وD280: وكذلك أي عضو في لجنة الدورة
  if not (private.has_permission('exams.create', e.center_id, private.exam_qualifier(e.kind))
          or ((e.examiner_id = v_actor
               or (e.kind like 'course%' and private.actor_ok(v_actor) and private.is_exam_committee(e.id, e.center_id, v_actor)))
              and (e.status, p_status) in (('scheduled', 'scoring'), ('scoring', 'scored'), ('reopened', 'scoring')))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  perform private.check_version(p_expected_version, e.version);
  v_ok := (e.status, p_status) in (('draft', 'scheduled'), ('scheduled', 'scoring'), ('scoring', 'scored'), ('draft', 'cancelled'), ('reopened', 'scoring'));
  if not v_ok then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'invalid_transition', 'from', e.status, 'to', p_status));
  end if;
  if p_status = 'scheduled' then
    if coalesce(p_scheduled_at, e.scheduled_at) is null then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scheduled_at'), 'reason', 'scheduled_at_required'));
    end if;
    if not exists (select 1 from public.exam_candidates where exam_id = e.id) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_candidates'));
    end if;
  end if;
  if p_status = 'scored' and exists (
       select 1 from public.exam_candidates c where c.exam_id = e.id
         and not exists (select 1 from public.exam_results r where r.exam_id = e.id and r.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;
  update public.exams set status = p_status, scheduled_at = coalesce(p_scheduled_at, scheduled_at) where id = e.id returning * into e;
  return to_jsonb(e);
end
$$;

-- ---------------------------------------------------------------- الإشعارات
create or replace function private.exam_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_link text := '/exams/' || new.id;
  v_user uuid;
begin
  -- بانتظار اعتماد إنشائه (D93)
  if new.status = 'pending_approval' and (tg_op = 'INSERT' or old.status is distinct from new.status) then
    perform private.notify_permitted('exams.approve', new.center_id, private.exam_qualifier(new.kind), 'exam_pending',
      'اختبار بانتظار اعتمادك', new.title, v_link, 'exam', new.id);
  end if;
  -- أُسند للمختبِر: عند خروجه من انتظار الاعتماد، أو تغيّر المختبِر
  if new.status in ('draft', 'scheduled')
     and (tg_op = 'INSERT' or old.status = 'pending_approval' or old.examiner_id is distinct from new.examiner_id)
     and new.examiner_id is distinct from (select auth.uid()) then
    perform private.notify(new.examiner_id, 'exam_assigned', 'أُسند إليك اختبار', new.title, v_link, 'exam', new.id);
  end if;
  -- D280: بقية لجنة الدورة بعد اعتماد إنشائه
  if tg_op = 'UPDATE' and old.status = 'pending_approval' and new.status = 'draft' and new.kind like 'course%' then
    for v_user in select m.user_id from public.exam_committee m
                   where m.exam_id = new.id and m.user_id <> new.examiner_id and m.user_id is distinct from (select auth.uid()) loop
      perform private.notify(v_user, 'exam_assigned', 'أُضفت إلى لجنة اختبار', new.title, v_link, 'exam', new.id);
    end loop;
  end if;
  -- D280: انتهى الرصد، فالنتائج بانتظار مشرف المركز (كشف البرنامج له إشعاره عند إرساله)
  if tg_op = 'UPDATE' and new.status = 'scored' and old.status is distinct from 'scored' and new.kind <> 'program_final' then
    if exists (select 1 from public.center_memberships m where m.center_id = new.center_id and m.role = 'center_supervisor' and m.active) then
      for v_user in select distinct m.user_id from public.center_memberships m
                     where m.center_id = new.center_id and m.role = 'center_supervisor' and m.active and m.user_id is distinct from (select auth.uid()) loop
        perform private.notify(v_user, 'exam_scored', 'نتائج اختبار بانتظار اعتمادك', new.title, v_link, 'exam', new.id);
      end loop;
    else
      -- مركز بلا مشرف: من يملك الاعتماد
      perform private.notify_permitted('exams.approve', new.center_id, private.exam_qualifier(new.kind), 'exam_scored',
        'نتائج اختبار بانتظار اعتمادك', new.title, v_link, 'exam', new.id);
    end if;
  end if;
  -- اعتُمدت النتائج: الطالب وولي أمره
  if tg_op = 'UPDATE' and new.status = 'approved' and old.status is distinct from 'approved' and new.kind <> 'program_final' then
    for v_user in
      select s.profile_id from public.exam_results x join public.students s on s.id = x.student_id
       where x.exam_id = new.id and s.profile_id is not null
      union
      select g.guardian_id from public.exam_results x join public.guardian_students g on g.student_id = x.student_id
       where x.exam_id = new.id
    loop
      perform private.notify(v_user, 'exam_result', 'اعتُمدت نتيجة اختبار', new.title, '/my-results', 'exam', new.id);
    end loop;
  end if;
  return null;
end
$$;

-- الدفعة عند الاعتماد لها إشعار واحد
create or replace function private.certificate_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'pending_signatures' and coalesce(current_setting('app.certificate_batch', true), '') <> 'on' then
    perform private.notify_permitted('certificates.approve', new.center_id, null, 'certificate_pending',
      'طلب شهادة بانتظار موافقتك', coalesce(new.template_snapshot ->> 'title', '') || ' · ' || new.serial,
      '/certificates', 'certificate', new.id);
  end if;
  return null;
end
$$;

-- ---------------------------------------------------------------- الشهادات عند الاعتماد
-- تطلب شهادة لكل ناجح بلا شهادة قائمة؛ ومن رُفض طلبه (SoD-6 أو الصلاحية أو القالب) يُتخطى ويُعدّ
create function private.request_course_certificates_on_approval(p_exam uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  v_sid uuid;
  v_n int := 0;
  v_skipped int := 0;
begin
  select * into e from public.exams where id = p_exam;
  perform set_config('app.certificate_batch', 'on', true);
  for v_sid in select r.student_id from public.exam_results r where r.exam_id = e.id and r.passed order by r.student_id loop
    begin
      v_n := v_n + jsonb_array_length(private.request_exam_certificates(e.id, array[v_sid]) -> 'requested');
    exception when raise_exception then
      v_skipped := v_skipped + 1;
    end;
  end loop;
  perform set_config('app.certificate_batch', '', true);
  if v_n > 0 then
    perform private.notify_permitted('certificates.approve', e.center_id, null, 'certificate_pending',
      'شهادات دورة بانتظار موافقتك', e.title || ' · ' || v_n, '/certificates', 'exam', e.id);
  end if;
  return jsonb_build_object('requested', v_n, 'skipped', v_skipped);
end
$$;

create or replace function private.approve_exam(p_exam uuid, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.approve', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'scored' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scored'));
  end if;
  if exists (select 1 from public.exam_candidates c where c.exam_id = e.id
             and not exists (select 1 from public.exam_results r where r.exam_id = e.id and r.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;
  update public.exams set status = 'approved', approved_by = v_actor, approved_at = now() where id = e.id returning * into e;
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

create or replace function private.reopen_exam(p_exam uuid, p_reason text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.reopen', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'approved' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_approved'));
  end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  insert into public.exam_reopen_log (exam_id, center_id, reason, by_user) values (e.id, e.center_id, btrim(p_reason), (select auth.uid()));
  update public.exams set status = 'reopened', approved_by = null, approved_at = null where id = e.id returning * into e;
  perform private.revert_course_final(e.id);
  -- D280: ما لم يوافَق عليه من شهاداته يُرفض، ويُطلب من جديد عند الاعتماد التالي
  if e.kind = 'course_final' then
    update public.certificates c set status = 'rejected', decision_note = 'أُعيد فتح الاختبار'
     where c.status = 'pending_signatures' and c.template_snapshot ->> 'kind' = 'course_completion'
       and c.related_entity_id = coalesce(e.course_id, e.id)
       and c.student_id in (select student_id from public.exam_candidates where exam_id = e.id);
  end if;
  return to_jsonb(e);
end
$$;

-- أسماء اللجنة لمن يقرأ الاختبار من الطاقم (عضو من مركز آخر لا يقرأ ملفات زملائه)
create function private.exam_committee_names(p_exam uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('user_id', p.id, 'name', p.full_name) order by p.full_name), '[]'::jsonb)
    from public.exam_committee m join public.profiles p on p.id = m.user_id
   where m.exam_id = p_exam and private.exam_staff_access(p_exam)
$$;

-- ---------------------------------------------------------------- الأغلفة والمنح
revoke all on function private.exam_committee_names(uuid) from public, anon;
grant execute on function private.exam_committee_names(uuid) to authenticated;
create function public.exam_committee_names(p_exam uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.exam_committee_names(p_exam) $$;
revoke all on function public.exam_committee_names(uuid) from public, anon;
grant execute on function public.exam_committee_names(uuid) to authenticated;
revoke all on function private.is_committee_eligible(uuid), private.check_course_committee(uuid, uuid[], text[]),
  private.request_course_certificates_on_approval(uuid) from public, anon, authenticated;
revoke all on function private.course_exam_staff(uuid), private.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid),
  private.set_course_exam_committee(uuid, uuid[], text[], int) from public, anon;
grant execute on function private.course_exam_staff(uuid), private.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid),
  private.set_course_exam_committee(uuid, uuid[], text[], int) to authenticated;

create function public.course_exam_staff(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.course_exam_staff(p_circle) $$;
create function public.create_course_exam(p_circle uuid, p_title text, p_kind text, p_template_id uuid, p_committee uuid[], p_external text[] default '{}',
                                          p_scheduled_at timestamptz default null, p_client_op_id uuid default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.create_course_exam(p_circle, p_title, p_kind, p_template_id, p_committee, p_external, p_scheduled_at, p_client_op_id) $$;
create function public.set_course_exam_committee(p_exam uuid, p_committee uuid[], p_expected_version int, p_external text[] default '{}') returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_course_exam_committee(p_exam, p_committee, p_external, p_expected_version) $$;
revoke all on function public.course_exam_staff(uuid), public.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid),
  public.set_course_exam_committee(uuid, uuid[], int, text[]) from public, anon;
grant execute on function public.course_exam_staff(uuid), public.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid),
  public.set_course_exam_committee(uuid, uuid[], int, text[]) to authenticated;
notify pgrst, 'reload schema';
