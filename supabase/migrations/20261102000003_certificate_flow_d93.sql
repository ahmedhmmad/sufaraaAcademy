-- D93 (spec/26): الاختبار المعتمد الناجح مصدر الأهلية الوحيد؛ يطلب المشرف الشهادة، وتصدر بموافقة واحد من الإدارة مع تسجيل اسمه،
-- فردياً أو جماعياً، بتوقيعات يختارها الموافق. تُلغى سلسلة الموقّعين عبر المحرك. ما صدر سابقاً لا يُمس.

alter table public.certificates add column approved_by uuid references public.profiles (id), add column approved_at timestamptz;

-- الطلبات المعلقة في سلسلة التوقيع تنتقل إلى صندوق موافقة الإدارة
update public.workflow_instances set status = 'cancelled', updated_at = now()
 where entity_type = 'certificate' and status in ('in_progress', 'returned');
update public.certificates set template_snapshot = template_snapshot || jsonb_build_object('signatories', '[]'::jsonb) where status = 'pending_signatures';

create or replace function private.certificate_eligibility(p_kind text, p_student uuid, p_related uuid, p_justification text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v jsonb; v_juz int;
begin
  if p_kind = 'course_completion' then
    select jsonb_build_object('related_type', 'course', 'course', co.title, 'grade', x.grade, 'score', x.total) into v
      from public.exam_results x join public.exams e on e.id = x.exam_id join public.courses co on co.id = e.course_id
     where e.course_id = p_related and x.student_id = p_student and e.kind = 'course_final' and e.status = 'approved' and x.passed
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
  return v;
end
$$;

create or replace function private.certificate_candidates(p_template uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare t public.certificate_templates;
begin
  select * into t from public.certificate_templates where id = p_template and active;
  if not found then perform private.raise_error('not_found'); end if;
  return coalesce((
    select jsonb_agg(q.x order by q.x ->> 'student') from (
      select distinct on (s.id, co.id)
             jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', co.id, 'related', co.title, 'grade', x.grade, 'score', x.total) as x,
             s.id as sid, co.id as rid, s.home_center_id as cid
        from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved' and e.kind = 'course_final'
        join public.courses co on co.id = e.course_id
        join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
       where t.kind = 'course_completion' and x.passed
       order by s.id, co.id, x.total desc) q
    where private.has_permission('certificates.request', q.cid)
      and not exists (select 1 from public.certificates c where c.student_id = q.sid and c.template_id = t.id
                        and c.related_entity_id = q.rid and c.status not in ('revoked', 'rejected'))), '[]'::jsonb)
    || coalesce((
    select jsonb_agg(jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', e.id, 'related', e.title, 'grade', x.grade, 'score', x.total) order by p.full_name)
      from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved'
      join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
     where x.passed and ((t.kind = 'juz_pass' and e.kind = 'juz_test')
        or (t.kind = 'khatm' and e.kind = 'khatm' and (select count(distinct juz) from public.student_juz_completions j where j.student_id = s.id) = 30))
       and private.has_permission('certificates.request', s.home_center_id)
       and not exists (select 1 from public.certificates c where c.student_id = s.id and c.template_id = t.id
                         and c.related_entity_id = e.id and c.status not in ('revoked', 'rejected'))), '[]'::jsonb);
end
$$;

create or replace function private.request_certificate(p_template uuid, p_student uuid, p_related uuid, p_justification text, p_replaces uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  t public.certificate_templates;
  s public.students;
  v_data jsonb;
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
  if not private.has_permission('certificates.request', s.home_center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.request'));
  end if;
  -- (2) SoD-6: لا يصدر ولي أمر شهادة لابنه، ولا الطالب لنفسه (AC-8.2)
  if s.profile_id = v_actor or exists (select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_family'));
  end if;
  v_data := private.certificate_eligibility(t.kind, s.id, p_related, p_justification);
  if p_replaces is not null and not exists (select 1 from public.certificates where id = p_replaces and student_id = s.id and status = 'revoked') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('replaces')));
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
            jsonb_build_object('name', t.name, 'kind', t.kind, 'title', t.title, 'body', t.body, 'background_key', t.background_key, 'signatories', '[]'::jsonb),
            s.id, s.home_center_id, v_data ->> 'related_type', case when v_data ->> 'related_type' is not null then p_related end,
            v_data, nullif(btrim(p_justification), ''), 'pending_signatures',
            v_code, v_actor, p_replaces)
    returning * into c;
  exception when unique_violation then
    perform private.raise_error('duplicate', jsonb_build_object('reason', 'certificate_exists'));
  end;
  return to_jsonb(c) - 'seal';
end
$$;

-- طلب شهادات الناجحين من صفحة الاختبار؛ من له طلب أو شهادة قائمة يُتخطى
create function private.request_exam_certificates(p_exam uuid, p_students uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  v_kind text;
  v_tpl uuid;
  v_sid uuid;
  v_made jsonb := '[]';
  v_c jsonb;
begin
  select * into e from public.exams where id = p_exam;
  if not found then perform private.raise_error('not_found'); end if;
  v_kind := case e.kind when 'juz_test' then 'juz_pass' when 'khatm' then 'khatm' when 'course_final' then 'course_completion' end;
  if v_kind is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_kind_no_certificate')); end if;
  select id into v_tpl from public.certificate_templates where kind = v_kind and active order by updated_at desc limit 1;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_certificate_template')); end if;
  foreach v_sid in array coalesce(p_students, '{}') loop
    if exists (select 1 from public.certificates c where c.student_id = v_sid and c.template_id = v_tpl
                and c.related_entity_id = coalesce(e.course_id, e.id) and c.status not in ('revoked', 'rejected')) then
      continue;
    end if;
    v_c := private.request_certificate(v_tpl, v_sid, case when v_kind = 'course_completion' then e.course_id else e.id end, null, null);
    v_made := v_made || jsonb_build_array(v_c ->> 'id');
  end loop;
  return jsonb_build_object('requested', v_made);
end
$$;

-- من يظهر توقيعه: موقّعون يختارهم الموافق، ومشرف مركز الشهادة، ومعلم الحلقة
create function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name) order by g.rank), '[]'::jsonb)
    from (
      select distinct on (x.id) x.id, x.user_id, x.title, x.rank from (
        select s.id, s.user_id, s.title, 1 as rank from public.signatories s where s.active and s.id = any (coalesce(p_signatories, '{}'))
        union all
        select s.id, s.user_id, s.title, 2 from public.signatories s join public.certificates c on c.id = p_cert
          join public.center_memberships m on m.user_id = s.user_id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
         where s.active and coalesce(p_supervisor, false)
        union all
        select s.id, s.user_id, s.title, 3 from public.signatories s join public.certificates c on c.id = p_cert
          join public.exams e on e.id = c.related_entity_id or (c.related_entity_type = 'course' and e.course_id = c.related_entity_id)
          join public.circle_teachers t on t.circle_id = e.circle_id and t.user_id = s.user_id and t.kind = 'main' and t.valid_to is null
         where s.active and coalesce(p_teacher, false)
      ) x order by x.id, x.rank
    ) g join public.profiles p on p.id = g.user_id
$$;

-- الموافقة: واحد من الإدارة يكفي، فردياً أو جماعياً، وتُثبَّت التوقيعات المختارة
create function private.approve_certificates(p_certs uuid[], p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  c public.certificates;
  v_sigs jsonb;
  v_out jsonb := '[]';
begin
  if p_certs is null or cardinality(p_certs) = 0 or cardinality(p_certs) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('certificates')));
  end if;
  foreach v_id in array p_certs loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.has_permission('certificates.approve', c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
    end if;
    if c.status <> 'pending_signatures' then continue; end if;
    v_sigs := private.certificate_signers(c.id, p_signatories, p_supervisor, p_teacher);
    update public.certificates set status = 'rendering', approved_by = v_actor, approved_at = now(),
           template_snapshot = template_snapshot || jsonb_build_object('signatories', v_sigs)
     where id = c.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', c.id, 'signers', jsonb_array_length(v_sigs)));
  end loop;
  return v_out;
end
$$;

create function private.reject_certificates(p_certs uuid[], p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; c public.certificates;
begin
  if char_length(btrim(coalesce(p_note, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note')));
  end if;
  foreach v_id in array coalesce(p_certs, '{}') loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.has_permission('certificates.approve', c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
    end if;
    update public.certificates set status = 'rejected', decision_note = btrim(p_note), approved_by = (select auth.uid()), approved_at = now()
     where id = v_id and status = 'pending_signatures';
  end loop;
  return jsonb_build_object('rejected', true);
end
$$;

-- بيانات الموافقة: الطلبات المعلقة والموقّعون المتاحون
create function private.certificate_approval_data() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('certificates.approve', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
  end if;
  return jsonb_build_object(
    'pending', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'serial', c.serial, 'student', p.full_name, 'title', c.template_snapshot ->> 'title',
                   'center', ce.name, 'related', coalesce(c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam', c.justification),
                   'grade', c.data_snapshot ->> 'grade', 'score', c.data_snapshot ->> 'score', 'requested_by', r.full_name) order by ce.name, p.full_name)
        from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
        join public.centers ce on ce.id = c.center_id left join public.profiles r on r.id = c.requested_by
       where c.status = 'pending_signatures'), '[]'::jsonb),
    'signatories', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', p.full_name, 'title', g.title, 'has_signature', g.signature_key is not null) order by p.full_name)
        from public.signatories g join public.profiles p on p.id = g.user_id where g.active), '[]'::jsonb));
end
$$;

-- الرسم: تاريخ الموافقة بدل تاريخ التوقيع من المسار
create or replace function private.certificate_render_data(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'verify_code', c.verify_code, 'template', c.template_snapshot,
           'data', c.data_snapshot, 'student', p.full_name, 'center', ce.name, 'center_code', ce.code, 'created_at', c.created_at,
           'signatures', coalesce((select jsonb_agg(sg || jsonb_build_object('signature_key', g.signature_key, 'signed_at', c.approved_at))
                                     from jsonb_array_elements(c.template_snapshot -> 'signatories') sg
                                     join public.signatories g on g.id = (sg ->> 'id')::uuid), '[]'::jsonb))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.id = p_cert
$$;

-- المعاينة قبل الموافقة: لخادم التطبيق بعد فحص صلاحية الموافقة
create function private.certificate_preview_data(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select private.certificate_render_data(p_cert) || jsonb_build_object('signatures',
    coalesce((select jsonb_agg(sg || jsonb_build_object('signature_key', g.signature_key, 'signed_at', now()))
                from jsonb_array_elements(private.certificate_signers(p_cert, p_signatories, p_supervisor, p_teacher)) sg
                join public.signatories g on g.id = (sg ->> 'id')::uuid), '[]'::jsonb))
$$;

create or replace function private.certificate_detail(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_read_certificate(c.id) then
    to_jsonb(c) - 'seal' - 'pdf_key' || jsonb_build_object('student', p.full_name, 'center', ce.name,
      'approver', a.full_name,
      'has_pdf', c.pdf_key is not null, 'can_revoke', c.status = 'issued' and private.has_permission('certificates.revoke', c.center_id),
      'can_approve', c.status = 'pending_signatures' and private.has_permission('certificates.approve', c.center_id))
  end
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id left join public.profiles a on a.id = c.approved_by
   where c.id = p_cert
$$;

revoke all on function private.certificate_signers(uuid, uuid[], boolean, boolean), private.certificate_preview_data(uuid, uuid[], boolean, boolean) from public, anon, authenticated;
revoke all on function private.request_exam_certificates(uuid, uuid[]), private.approve_certificates(uuid[], uuid[], boolean, boolean),
  private.reject_certificates(uuid[], text), private.certificate_approval_data() from public, anon;
grant execute on function private.request_exam_certificates(uuid, uuid[]), private.approve_certificates(uuid[], uuid[], boolean, boolean),
  private.reject_certificates(uuid[], text), private.certificate_approval_data() to authenticated;
grant execute on function private.certificate_preview_data(uuid, uuid[], boolean, boolean), private.certificate_signers(uuid, uuid[], boolean, boolean) to service_role;

create function public.request_exam_certificates(p_exam uuid, p_students uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.request_exam_certificates(p_exam, p_students) $$;
create function public.approve_certificates(p_certs uuid[], p_signatories uuid[] default '{}', p_supervisor boolean default false, p_teacher boolean default false) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.approve_certificates(p_certs, p_signatories, p_supervisor, p_teacher) $$;
create function public.reject_certificates(p_certs uuid[], p_note text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.reject_certificates(p_certs, p_note) $$;
create function public.certificate_approval_data() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_approval_data() $$;
create function public.admin_certificate_preview_data(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_preview_data(p_cert, p_signatories, p_supervisor, p_teacher) $$;
revoke all on function public.request_exam_certificates(uuid, uuid[]), public.approve_certificates(uuid[], uuid[], boolean, boolean),
  public.reject_certificates(uuid[], text), public.certificate_approval_data() from public, anon;
grant execute on function public.request_exam_certificates(uuid, uuid[]), public.approve_certificates(uuid[], uuid[], boolean, boolean),
  public.reject_certificates(uuid[], text), public.certificate_approval_data() to authenticated;
revoke all on function public.admin_certificate_preview_data(uuid, uuid[], boolean, boolean) from public, anon, authenticated;
grant execute on function public.admin_certificate_preview_data(uuid, uuid[], boolean, boolean) to service_role;
