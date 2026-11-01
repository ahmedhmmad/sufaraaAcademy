-- المرحلة 8 (spec/24، D91، D14): الشهادات: القوالب، والموقّعون، والأهلية (BR-6.1)، والطلب والتوقيع بالترتيب عبر محرك الاعتماد
-- (خطوة لكل موقّع بعينه)، والإصدار بعد أن يرسم الخادم PDF ويختمه (Ed25519 في خادم التطبيق؛ المفتاح لا يدخل القاعدة)،
-- والإلغاء والتصحيح والخصوصية، والتحقق العام عبر خادم التطبيق (service_role).

-- ---------------------------------------------------------------- الجداول
create table public.signatories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles (id),
  title text not null check (char_length(btrim(title)) between 2 and 80),
  -- مفتاح صورة التوقيع على قرص الخادم: لا يُقرأ من أي حساب (AC-8.6)؛ يقرؤه مولّد PDF وحده
  signature_key text check (signature_key ~ '^[0-9a-f-]{36}\.(png|webp|jpg|jpeg)$'),
  active boolean not null default true,
  deactivated_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1
);
create trigger trg_stamp before insert or update on public.signatories for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.signatories for each row execute function private.audit_row();

create table public.certificate_templates (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  kind text not null check (kind in ('course_completion', 'khatm', 'juz_pass', 'honor', 'ijazah')),
  title text not null check (char_length(btrim(title)) between 2 and 120),
  -- النص بمتغيرات: {student} {course} {juz} {grade} {score} {center} {date} {reason}
  body text not null check (char_length(btrim(body)) between 5 and 2000),
  signatory_ids uuid[] not null default '{}' check (cardinality(signatory_ids) <= 4),
  background_key text check (background_key ~ '^[0-9a-f-]{36}\.(png|webp|jpg|jpeg)$'),
  active boolean not null default true,
  version int not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
create trigger trg_stamp before insert or update on public.certificate_templates for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.certificate_templates for each row execute function private.audit_row();

create table public.certificates (
  id uuid primary key default gen_random_uuid(),
  cert_year smallint not null,
  seq int not null,
  serial text not null unique,
  template_id uuid not null references public.certificate_templates (id),
  template_version int not null,
  -- لقطة القالب والموقّعين وقت الطلب (AC-8.9)
  template_snapshot jsonb not null,
  student_id uuid not null references public.students (id),
  center_id uuid not null references public.centers (id),
  related_entity_type text check (related_entity_type in ('course', 'exam')),
  related_entity_id uuid,
  data_snapshot jsonb not null,
  justification text check (char_length(justification) <= 2000),
  status text not null default 'pending_signatures' check (status in ('pending_signatures', 'rendering', 'issued', 'rejected', 'revoked')),
  verify_code text not null unique check (verify_code ~ '^[A-Z2-7]{26}$'),
  pdf_key text,
  pdf_sha256 text check (pdf_sha256 ~ '^[0-9a-f]{64}$'),
  seal text,
  key_id text,
  requested_by uuid not null,
  issued_at timestamptz,
  decision_note text,
  revoked_at timestamptz,
  revoked_by uuid,
  revoke_reason text,
  replaces_id uuid references public.certificates (id),
  public_name_hidden boolean not null default false,
  created_at timestamptz not null default now(),
  unique (cert_year, seq),
  check (status <> 'revoked' or char_length(btrim(coalesce(revoke_reason, ''))) >= 3),
  check (status <> 'issued' or (pdf_sha256 is not null and seal is not null and key_id is not null))
);
create unique index certificates_once_uq on public.certificates (student_id, template_id, coalesce(related_entity_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where status not in ('revoked', 'rejected');
create index certificates_student_idx on public.certificates (student_id, created_at desc);
create index certificates_center_idx on public.certificates (center_id, status);
create trigger trg_audit after insert or update or delete on public.certificates for each row execute function private.audit_row();

alter table public.signatories enable row level security;
alter table public.signatories force row level security;
alter table public.certificate_templates enable row level security;
alter table public.certificate_templates force row level security;
alter table public.certificates enable row level security;
alter table public.certificates force row level security;
revoke all on public.signatories, public.certificate_templates, public.certificates from anon, authenticated;

alter table public.workflow_definitions drop constraint workflow_definitions_entity_type_check;
alter table public.workflow_definitions add constraint workflow_definitions_entity_type_check
  check (entity_type in ('request', 'expense', 'payroll_run', 'student_reward', 'certificate', 'data_request', 'course_result'));

-- ---------------------------------------------------------------- الموقّع بعينه في خطوة المحرك (D91-4)
-- خطوة تحمل approver_user_id يعتمدها ذلك المستخدم وحده (لا صلاحية دور)، ولا تُصعَّد (التوقيع لا ينوب فيه أحد)
create or replace function private.workflow_step_eligible(p_actor uuid, p_aal text, p_step jsonb, p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case
    when p_step ->> 'approver_user_id' is not null then
      p_actor = (p_step ->> 'approver_user_id')::uuid
      and exists (select 1 from public.profiles p where p.id = p_actor and p.active and not p.must_change_password)
    else exists (
      select 1 from jsonb_array_elements_text(p_step -> 'approver_permissions') perm
       where private.has_permission_for(p_actor, perm, case when p_step ->> 'scope' = 'entity_center' then p_center end, p_aal))
  end
$$;

create or replace function private.workflow_step_escalated(p_step jsonb, p_center uuid, p_requester uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_step ->> 'approver_user_id' is null and not exists (
    select 1 from public.profiles p
     where p.active and not p.must_change_password and p.account_kind = 'staff' and p.id <> p_requester
       and private.workflow_step_eligible(p.id, 'aal2', p_step, p_center))
$$;

-- ---------------------------------------------------------------- الوصول
-- certificates.read: الطاقم بنطاق مركز الطالب، والمعلم لطلاب حلقاته، والطالب نفسه، وولي الأمر أبناءه (الصادرة فقط للأسرة)
create function private.can_read_certificate(p_cert uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.certificates c join public.students s on s.id = c.student_id
     where c.id = p_cert and (
       private.has_permission('certificates.read', c.center_id)
       or exists (select 1 from public.enrollments e where e.student_id = c.student_id and e.status = 'active'
                   and private.teaches_circle_for((select auth.uid()), e.circle_id))
       or (c.status in ('issued', 'revoked') and (s.profile_id = (select auth.uid())
            or exists (select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = (select auth.uid()))))))
$$;

create function private.grant_permission_for(p_kind text) returns text
language sql immutable set search_path = ''
as $$
  select case p_kind when 'course_completion' then 'certificates.grant:course' when 'honor' then 'certificates.grant:honor' else 'certificates.grant:hifz' end
$$;

-- ---------------------------------------------------------------- الأهلية (BR-6.1): ترجع بيانات الشهادة أو ترفض
create function private.certificate_eligibility(p_kind text, p_student uuid, p_related uuid, p_justification text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v jsonb; v_juz int;
begin
  if p_kind = 'course_completion' then
    select jsonb_build_object('related_type', 'course', 'course', co.title, 'grade', r.grade, 'score', r.final_score) into v
      from public.course_results r join public.courses co on co.id = r.course_id
     where r.course_id = p_related and r.student_id = p_student and co.results_status = 'approved' and r.passed;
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
  return v;
end
$$;

-- المؤهَّلون لقالب في نطاق القارئ ولم تصدر لهم شهادته: للدورات والاختبارات (التكريم والإجازة يُختار فيهما الطالب يدوياً)
create function private.certificate_candidates(p_template uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare t public.certificate_templates;
begin
  select * into t from public.certificate_templates where id = p_template and active;
  if not found then perform private.raise_error('not_found'); end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'student') from (
      select jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', r.course_id, 'related', co.title, 'grade', r.grade, 'score', r.final_score) x,
             s.id sid, r.course_id rid, s.home_center_id cid
        from public.course_results r join public.courses co on co.id = r.course_id and co.results_status = 'approved'
        join public.students s on s.id = r.student_id join public.profiles p on p.id = s.profile_id
       where t.kind = 'course_completion' and r.passed
      union all
      select jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', e.id, 'related', e.title, 'grade', x.grade, 'score', x.total),
             s.id, e.id, s.home_center_id
        from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved'
        join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
       where x.passed and ((t.kind = 'juz_pass' and e.kind = 'juz_test')
          or (t.kind = 'khatm' and e.kind = 'khatm' and (select count(distinct juz) from public.student_juz_completions j where j.student_id = s.id) = 30))
    ) q
    where private.has_permission(private.grant_permission_for(t.kind), q.cid)
      and not exists (select 1 from public.certificates c where c.student_id = q.sid and c.template_id = t.id
                        and c.related_entity_id = q.rid and c.status not in ('revoked', 'rejected'))), '[]'::jsonb);
end
$$;

-- ---------------------------------------------------------------- الطلب (BR-6.2)
create function private.request_certificate(p_template uuid, p_student uuid, p_related uuid, p_justification text, p_replaces uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  t public.certificate_templates;
  s public.students;
  v_data jsonb;
  v_sigs jsonb;
  v_year smallint := extract(year from current_date)::smallint;
  v_seq int;
  c public.certificates;
  v_code text;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into t from public.certificate_templates where id = p_template and active;
  if not found then perform private.raise_error('not_found'); end if;
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  -- (1) المنحة بنطاق مركز الطالب (AC-8.1)
  if not private.has_permission(private.grant_permission_for(t.kind), s.home_center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', private.grant_permission_for(t.kind)));
  end if;
  -- (2) SoD-6: لا يصدر ولي أمر شهادة لابنه، ولا الطالب لنفسه (AC-8.2)
  if s.profile_id = v_actor or exists (select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_family'));
  end if;
  -- من طلبها لا يوقّعها (AC-8.8): الطالب يطلبها غير الموقّعين
  if exists (select 1 from public.signatories g where g.id = any (t.signatory_ids) and g.user_id = v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'requester_is_signatory'));
  end if;
  v_data := private.certificate_eligibility(t.kind, s.id, p_related, p_justification);
  if p_replaces is not null and not exists (select 1 from public.certificates where id = p_replaces and student_id = s.id and status = 'revoked') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('replaces')));
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name) order by u.ord), '[]'::jsonb) into v_sigs
    from unnest(t.signatory_ids) with ordinality u(sid, ord) join public.signatories g on g.id = u.sid and g.active join public.profiles p on p.id = g.user_id;
  if jsonb_array_length(v_sigs) <> cardinality(t.signatory_ids) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'signatory_inactive'));
  end if;
  -- (4) الرقم والرمز
  perform pg_advisory_xact_lock(hashtext('certificates:' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.certificates where cert_year = v_year;
  v_code := (select string_agg(substr('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', (get_byte(b, i) % 32) + 1, 1), '')
               from (select extensions.gen_random_bytes(26) b) r, generate_series(0, 25) i);
  begin
    insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id,
                                     related_entity_type, related_entity_id, data_snapshot, justification, status, verify_code, requested_by, replaces_id)
    values (v_year, v_seq, 'SQA-' || v_year || '-' || lpad(v_seq::text, 6, '0'), t.id, t.version,
            jsonb_build_object('name', t.name, 'kind', t.kind, 'title', t.title, 'body', t.body, 'background_key', t.background_key, 'signatories', v_sigs),
            s.id, s.home_center_id, v_data ->> 'related_type', case when v_data ->> 'related_type' is not null then p_related end,
            v_data, nullif(btrim(p_justification), ''), case when jsonb_array_length(v_sigs) = 0 then 'rendering' else 'pending_signatures' end,
            v_code, v_actor, p_replaces)
    returning * into c;
  exception when unique_violation then
    perform private.raise_error('duplicate', jsonb_build_object('reason', 'certificate_exists'));
  end;
  -- (5) مسار بخطوة لكل موقّع بالترتيب
  if jsonb_array_length(v_sigs) > 0 then
    insert into public.workflow_instances (entity_type, entity_id, center_id, requester_id, definition_snapshot)
    values ('certificate', c.id, c.center_id, v_actor, jsonb_build_object('name', 'توقيع الشهادة', 'version', t.version, 'steps',
      (select jsonb_agg(jsonb_build_object('step_no', o.n, 'name', 'توقيع ' || (o.g ->> 'title'), 'approver_permissions', '[]'::jsonb,
                                           'approver_user_id', o.g ->> 'user_id', 'scope', 'academy', 'can_edit', false,
                                           'allow_same_actor_as_previous', false) order by o.n)
         from jsonb_array_elements(v_sigs) with ordinality o(g, n))));
  end if;
  return to_jsonb(c) - 'seal';
end
$$;

-- أثر المسار: اكتمال التوقيعات ← بانتظار الرسم على الخادم؛ الرفض أو الإعادة ← مرفوضة
create function private.certificate_outcome(p_cert uuid, p_outcome text, p_comment text) returns void
language sql security definer set search_path = ''
as $$
  update public.certificates set status = case when p_outcome = 'approved' then 'rendering' else 'rejected' end,
         decision_note = nullif(btrim(p_comment), '')
   where id = p_cert and status = 'pending_signatures'
$$;

-- ---------------------------------------------------------------- الإصدار (خادم التطبيق بعد رسم PDF وختمه)
-- بيانات الرسم كاملة ومنها مفاتيح صور التوقيعات: لـ service_role وحده
create function private.certificate_render_data(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'verify_code', c.verify_code, 'template', c.template_snapshot,
           'data', c.data_snapshot, 'student', p.full_name, 'center', ce.name, 'center_code', ce.code, 'created_at', c.created_at,
           'signatures', coalesce((select jsonb_agg(sg || jsonb_build_object('signature_key', g.signature_key,
                                     'signed_at', (select max(a.at) from public.workflow_actions a join public.workflow_instances i on i.id = a.instance_id
                                                    where i.entity_type = 'certificate' and i.entity_id = c.id and a.actor_id = g.user_id and a.action = 'approve')))
                                     from jsonb_array_elements(c.template_snapshot -> 'signatories') sg
                                     join public.signatories g on g.id = (sg ->> 'id')::uuid), '[]'::jsonb))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.id = p_cert
$$;

create function private.finalize_certificate(p_cert uuid, p_pdf_key text, p_sha256 text, p_seal text, p_key_id text, p_issued_at timestamptz) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.certificates;
begin
  update public.certificates set status = 'issued', pdf_key = p_pdf_key, pdf_sha256 = p_sha256, seal = p_seal, key_id = p_key_id, issued_at = p_issued_at
   where id = p_cert and status = 'rendering' returning * into c;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'certificate_not_rendering')); end if;
  perform private.notify(u.uid, 'certificate_issued', 'صدرت شهادة', (c.template_snapshot ->> 'title') || ' · ' || c.serial, '/my-certificates', 'certificate', c.id)
    from (select s.profile_id uid from public.students s where s.id = c.student_id
          union select g.guardian_id from public.guardian_students g where g.student_id = c.student_id) u where u.uid is not null;
  return to_jsonb(c) - 'seal';
end
$$;

-- ---------------------------------------------------------------- الإلغاء والخصوصية (BR-6.5، 6.6)
create function private.revoke_certificate(p_cert uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.certificates;
begin
  select * into c from public.certificates where id = p_cert for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('certificates.revoke', c.center_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.revoke')); end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'))); end if;
  if c.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'certificate_not_issued')); end if;
  update public.certificates set status = 'revoked', revoked_at = now(), revoked_by = (select auth.uid()), revoke_reason = btrim(p_reason)
   where id = p_cert returning * into c;
  return to_jsonb(c) - 'seal';
end
$$;

create function private.set_certificate_name_hidden(p_cert uuid, p_hidden boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.certificates;
begin
  select * into c from public.certificates where id = p_cert;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('certificates.revoke', c.center_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.revoke')); end if;
  update public.certificates set public_name_hidden = coalesce(p_hidden, true) where id = p_cert returning * into c;
  return to_jsonb(c) - 'seal';
end
$$;

-- ---------------------------------------------------------------- القوالب والموقّعون (الإدارة)
create function private.save_certificate_template(p_id uuid, p_name text, p_kind text, p_title text, p_body text, p_signatories uuid[], p_active boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare t public.certificate_templates;
begin
  if not private.has_permission('certificates.templates.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.templates.manage'));
  end if;
  if exists (select 1 from unnest(coalesce(p_signatories, '{}')) x where not exists (select 1 from public.signatories g where g.id = x and g.active)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signatories')));
  end if;
  begin
    if p_id is null then
      insert into public.certificate_templates (name, kind, title, body, signatory_ids, active)
      values (btrim(p_name), p_kind, btrim(p_title), btrim(p_body), coalesce(p_signatories, '{}'), coalesce(p_active, true)) returning * into t;
    else
      update public.certificate_templates set name = btrim(p_name), title = btrim(p_title), body = btrim(p_body),
             signatory_ids = coalesce(p_signatories, '{}'), active = coalesce(p_active, true), version = version + 1
       where id = p_id returning * into t;
      if not found then perform private.raise_error('not_found'); end if;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'kind', 'title', 'body')));
  end;
  return to_jsonb(t);
end
$$;

create function private.save_signatory(p_user uuid, p_title text, p_active boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.signatories;
begin
  if not private.has_permission('signatories.manage', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'signatories.manage')); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  begin
    insert into public.signatories (user_id, title, active) values (p_user, btrim(p_title), coalesce(p_active, true))
    on conflict (user_id) do update set title = excluded.title, active = excluded.active,
       deactivated_at = case when excluded.active then null else now() end
    returning * into g;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end;
  return to_jsonb(g) - 'signature_key' || jsonb_build_object('has_signature', g.signature_key is not null);
end
$$;

-- يستدعيه مسار رفع صورة التوقيع في الخادم (بعد فحص signatories.manage بصفة المستخدم)
create function private.set_signature_key(p_signatory uuid, p_key text) returns text
language plpgsql security definer set search_path = ''
as $$
declare v_old text;
begin
  select signature_key into v_old from public.signatories where id = p_signatory for update;
  if not found then perform private.raise_error('not_found'); end if;
  update public.signatories set signature_key = p_key where id = p_signatory;
  return v_old;
end
$$;

create function private.can_manage_signatories() returns boolean
language sql stable security definer set search_path = ''
as $$ select private.current_user_active() and private.has_permission('signatories.manage', null) $$;

-- قراءة الإدارة: القوالب والموقّعون (بلا مفاتيح الصور)
create function private.certificate_admin_data() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (private.has_permission('certificates.templates.manage', null) or private.has_permission('signatories.manage', null)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.templates.manage'));
  end if;
  return jsonb_build_object(
    'templates', coalesce((select jsonb_agg(to_jsonb(t) - 'background_key' order by t.name) from public.certificate_templates t), '[]'::jsonb),
    'signatories', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'name', p.full_name, 'title', g.title, 'active', g.active,
                                              'has_signature', g.signature_key is not null) order by p.full_name)
                               from public.signatories g join public.profiles p on p.id = g.user_id), '[]'::jsonb));
end
$$;

-- سجل الشهادات لمن يقرؤها (بالفرز في الواجهة)، والقوالب النشطة للطلب
create function private.list_certificates(p_limit int) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'kind', c.template_snapshot ->> 'kind',
                   'title', c.template_snapshot ->> 'title', 'student', p.full_name, 'center', ce.name, 'created_at', c.created_at,
                   'issued_at', c.issued_at, 'related', coalesce(c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam'),
                   'verify_code', case when c.status in ('issued', 'revoked') then c.verify_code end, 'revoke_reason', c.revoke_reason)
                   order by c.created_at desc), '[]'::jsonb)
    from (select * from public.certificates order by created_at desc limit least(greatest(coalesce(p_limit, 300), 1), 1000)) c
    join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id join public.centers ce on ce.id = c.center_id
   where private.can_read_certificate(c.id)
$$;

create function private.active_certificate_templates() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kind', t.kind, 'title', t.title,
                   'signatories', (select count(*) from unnest(t.signatory_ids))) order by t.name), '[]'::jsonb)
    from public.certificate_templates t
   where t.active and private.current_user_active()
     and exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid())
                 union all select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor')
$$;

-- ---------------------------------------------------------------- التحقق العام (service_role عبر خادم التطبيق)
create function private.verify_certificate(p_code text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('serial', c.serial, 'status', c.status, 'kind', c.template_snapshot ->> 'kind', 'title', c.template_snapshot ->> 'title',
           'student', case when c.public_name_hidden then null else p.full_name end, 'name_hidden', c.public_name_hidden,
           'related', coalesce(c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam'), 'center', ce.name, 'center_code', ce.code,
           'issued_at', c.issued_at, 'revoked_at', c.revoked_at, 'revoke_reason', c.revoke_reason,
           'pdf_sha256', c.pdf_sha256, 'seal', c.seal, 'key_id', c.key_id, 'student_display_name', p.full_name,
           'related_entity_id', c.related_entity_id,
           'replaced_by', (select jsonb_build_object('serial', n.serial, 'code', n.verify_code) from public.certificates n
                            where n.replaces_id = c.id and n.status = 'issued' limit 1))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.verify_code = upper(p_code) and c.status in ('issued', 'revoked')
$$;

-- ---------------------------------------------------------------- خطافات المحرك لنوع certificate
create or replace function private.workflow_outcome(p_entity_type text, p_entity_id uuid, p_outcome text, p_actor uuid, p_comment text) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_total numeric(14, 2);
begin
  if p_entity_type = 'certificate' then
    perform private.certificate_outcome(p_entity_id, p_outcome, p_comment);
    return;
  end if;
  if p_entity_type = 'course_result' then
    perform private.course_result_outcome(p_entity_id, p_outcome, p_actor, p_comment);
    return;
  end if;
  if p_entity_type <> 'request' then return; end if;
  perform private.request_flow_on();
  if p_outcome = 'approved' then
    update public.request_items set approved_quantity = quantity where request_id = p_entity_id and approved_quantity is null;
    select case when bool_or(coalesce(approved_unit_price, unit_price) is not null)
                then sum(approved_quantity * coalesce(approved_unit_price, unit_price)) end into v_total
      from public.request_items where request_id = p_entity_id;
  end if;
  update public.requests set status = p_outcome, decision_note = nullif(btrim(p_comment), ''), decided_by = p_actor, decided_at = now(),
         approved_total = case when p_outcome = 'approved' then v_total end
   where id = p_entity_id;
end
$$;

create or replace function private.workflow_entity_visible(p_entity_type text, p_entity_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then exists (select 1 from public.requests r where r.id = p_entity_id and private.can_see_request(r.center_id, r.requester_id))
    when 'course_result' then private.course_staff_access(p_entity_id)
    when 'certificate' then private.can_read_certificate(p_entity_id)
    else false end
$$;

create or replace function private.workflow_entity_label(p_entity_type text, p_entity_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then (select jsonb_build_object('number', r.number, 'title', r.title, 'center', c.name, 'priority', r.priority,
                                                  'estimated_total', r.estimated_total, 'requester', p.full_name,
                                                  'kind', 'طلبية', 'link', '/requests/' || r.id)
                           from public.requests r join public.centers c on c.id = r.center_id left join public.profiles p on p.id = r.requester_id
                          where r.id = p_entity_id)
    when 'course_result' then (select jsonb_build_object('number', '', 'title', co.title, 'center', ce.name, 'kind', 'نتائج دورة',
                                                        'link', '/circles/' || co.circle_id || '/evaluation')
                                 from public.courses co join public.circles ci on ci.id = co.circle_id join public.centers ce on ce.id = ci.center_id
                                where co.id = p_entity_id)
    when 'certificate' then (select jsonb_build_object('number', c.serial, 'title', (c.template_snapshot ->> 'title') || ': ' || p.full_name,
                                                      'center', ce.name, 'kind', 'شهادة', 'link', '/certificates/' || c.id)
                               from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
                               join public.centers ce on ce.id = c.center_id where c.id = p_entity_id)
    else '{}'::jsonb end
$$;

-- ---------------------------------------------------------------- الصلاحيات على الدوال
revoke all on function private.can_read_certificate(uuid), private.grant_permission_for(text), private.certificate_eligibility(text, uuid, uuid, text),
  private.certificate_outcome(uuid, text, text), private.certificate_render_data(uuid), private.finalize_certificate(uuid, text, text, text, text, timestamptz),
  private.set_signature_key(uuid, text), private.verify_certificate(text) from public, anon, authenticated;
revoke all on function private.certificate_candidates(uuid), private.request_certificate(uuid, uuid, uuid, text, uuid), private.revoke_certificate(uuid, text),
  private.set_certificate_name_hidden(uuid, boolean), private.save_certificate_template(uuid, text, text, text, text, uuid[], boolean),
  private.save_signatory(uuid, text, boolean), private.can_manage_signatories(), private.certificate_admin_data(), private.list_certificates(int),
  private.active_certificate_templates() from public, anon;
grant execute on function private.certificate_candidates(uuid), private.request_certificate(uuid, uuid, uuid, text, uuid), private.revoke_certificate(uuid, text),
  private.set_certificate_name_hidden(uuid, boolean), private.save_certificate_template(uuid, text, text, text, text, uuid[], boolean),
  private.save_signatory(uuid, text, boolean), private.can_manage_signatories(), private.certificate_admin_data(), private.list_certificates(int),
  private.active_certificate_templates() to authenticated;

create function public.certificate_candidates(p_template uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_candidates(p_template) $$;
create function public.request_certificate(p_template uuid, p_student uuid, p_related uuid default null, p_justification text default null, p_replaces uuid default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.request_certificate(p_template, p_student, p_related, p_justification, p_replaces) $$;
create function public.revoke_certificate(p_cert uuid, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.revoke_certificate(p_cert, p_reason) $$;
create function public.set_certificate_name_hidden(p_cert uuid, p_hidden boolean default true) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_certificate_name_hidden(p_cert, p_hidden) $$;
create function public.save_certificate_template(p_id uuid, p_name text, p_kind text, p_title text, p_body text, p_signatories uuid[] default '{}', p_active boolean default true) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_certificate_template(p_id, p_name, p_kind, p_title, p_body, p_signatories, p_active) $$;
create function public.save_signatory(p_user uuid, p_title text, p_active boolean default true) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_signatory(p_user, p_title, p_active) $$;
create function public.can_manage_signatories() returns boolean
language sql stable security invoker set search_path = '' as $$ select private.can_manage_signatories() $$;
create function public.certificate_admin_data() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_admin_data() $$;
create function public.list_certificates(p_limit int default 300) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_certificates(p_limit) $$;
create function public.active_certificate_templates() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.active_certificate_templates() $$;
revoke all on function public.certificate_candidates(uuid), public.request_certificate(uuid, uuid, uuid, text, uuid), public.revoke_certificate(uuid, text),
  public.set_certificate_name_hidden(uuid, boolean), public.save_certificate_template(uuid, text, text, text, text, uuid[], boolean),
  public.save_signatory(uuid, text, boolean), public.can_manage_signatories(), public.certificate_admin_data(), public.list_certificates(int),
  public.active_certificate_templates() from public, anon;
grant execute on function public.certificate_candidates(uuid), public.request_certificate(uuid, uuid, uuid, text, uuid), public.revoke_certificate(uuid, text),
  public.set_certificate_name_hidden(uuid, boolean), public.save_certificate_template(uuid, text, text, text, text, uuid[], boolean),
  public.save_signatory(uuid, text, boolean), public.can_manage_signatories(), public.certificate_admin_data(), public.list_certificates(int),
  public.active_certificate_templates() to authenticated;

-- خادم التطبيق (service_role): بيانات الرسم، والإصدار بعد الختم، وصورة التوقيع، والتحقق العام
create function public.admin_certificate_render_data(p_cert uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_render_data(p_cert) $$;
create function public.admin_finalize_certificate(p_cert uuid, p_pdf_key text, p_sha256 text, p_seal text, p_key_id text, p_issued_at timestamptz) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.finalize_certificate(p_cert, p_pdf_key, p_sha256, p_seal, p_key_id, p_issued_at) $$;
create function public.admin_set_signature_key(p_signatory uuid, p_key text) returns text
language sql volatile security invoker set search_path = '' as $$ select private.set_signature_key(p_signatory, p_key) $$;
create function public.admin_verify_certificate(p_code text) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.verify_certificate(p_code) $$;
create function public.admin_certificate_file(p_cert uuid) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select jsonb_build_object('pdf_key', pdf_key, 'serial', serial) from public.certificates where id = p_cert and status in ('issued', 'revoked') $$;
revoke all on function public.admin_certificate_render_data(uuid), public.admin_finalize_certificate(uuid, text, text, text, text, timestamptz),
  public.admin_set_signature_key(uuid, text), public.admin_verify_certificate(text), public.admin_certificate_file(uuid) from public, anon, authenticated;
grant execute on function private.certificate_render_data(uuid), private.finalize_certificate(uuid, text, text, text, text, timestamptz),
  private.set_signature_key(uuid, text), private.verify_certificate(text) to service_role;
grant execute on function public.admin_certificate_render_data(uuid), public.admin_finalize_certificate(uuid, text, text, text, text, timestamptz),
  public.admin_set_signature_key(uuid, text), public.admin_verify_certificate(text), public.admin_certificate_file(uuid) to service_role;
grant select on public.certificates to service_role;
