-- بعد تجربة المالك D254 (2026-12-08):
-- (1) رفض الإدارة (المدير أو مدير الأكاديمية) لا يعيد الطالب إلى برنامجه: تبقى النتيجة وإنهاء البرنامج، ويُخطر مشرف المركز ومن طلبها،
--     ويظهر الطالب في صندوق المشرف ليعيد طلب الشهادة (بلا إعادة اختبار). ورفض مشرف المركز يبقى كما في D253 (يعيد الاختبار).
-- (2) تغيير القالب يقبل أي قالب نشط، وتبقى الشهادة على نوعها (اللقطة تأخذ عنوان القالب ونصّه وخلفيته فقط).
-- (3) القوالب النشطة تعيد نصها (معاينة النص لمشرف المركز).

-- ---------------------------------------------------------------- (1) رفض الإدارة
create or replace function private.reject_certificates(p_certs uuid[], p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; c public.certificates; v_actor uuid := (select auth.uid());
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
    update public.certificates set status = 'rejected', decision_note = btrim(p_note), approved_by = v_actor, approved_at = now()
     where id = v_id and status = 'pending_signatures';
    if found then
      -- مشرفو المركز ومن طلبها (معلّم الاختبار في البرامج) بلا تكرار
      perform private.notify(u.uid, 'certificate_rejected', 'رفضت الإدارة شهادة',
        coalesce(c.data_snapshot ->> 'student', (select p.full_name from public.students s join public.profiles p on p.id = s.profile_id where s.id = c.student_id), '')
          || ' · ' || coalesce(c.data_snapshot ->> 'program', c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam', c.template_snapshot ->> 'title', '')
          || ' · ' || btrim(p_note),
        '/certificates?level=center', 'certificate', c.id)
        from (select m.user_id uid from public.center_memberships m where m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
              union select c.requested_by where c.requested_by is not null) u
       where u.uid is distinct from v_actor;
    end if;
  end loop;
  return jsonb_build_object('rejected', true);
end
$$;

-- ما رفضته الإدارة من شهادات البرامج ولم يُعد طلبه: لمشرف المركز (أو من له الموافقة)
create function private.rerequestable_certificates() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'serial', c.serial, 'student', p.full_name, 'center', ce.name,
                   'exam', c.data_snapshot ->> 'exam', 'program', c.data_snapshot ->> 'program', 'grade', c.data_snapshot ->> 'grade',
                   'note', c.decision_note, 'rejected_at', c.approved_at) order by c.approved_at desc), '[]'::jsonb)
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.status = 'rejected' and c.approved_by is not null and c.template_snapshot ->> 'kind' = 'program_completion'
     and private.current_user_active()
     and (private.is_center_supervisor((select auth.uid()), c.center_id) or private.has_permission('certificates.approve', c.center_id))
     and not exists (select 1 from public.certificates n where n.student_id = c.student_id and n.related_entity_id = c.related_entity_id
                       and n.template_snapshot ->> 'kind' = 'program_completion' and n.status not in ('rejected', 'revoked'))
     and not exists (select 1 from public.certificates n where n.student_id = c.student_id and n.related_entity_id = c.related_entity_id
                       and n.template_snapshot ->> 'kind' = 'program_completion' and n.created_at > c.created_at)
$$;

-- إعادة الطلب: شهادة جديدة برقم جديد وبالبيانات نفسها، تذهب مباشرة إلى الإدارة (المركز اعتمدها بإعادة طلبها)
create function private.rerequest_certificates(p_certs uuid[]) returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid; c public.certificates; t public.certificate_templates; e public.exams; ca public.exam_candidates;
  v_year int := extract(year from now())::int; v_seq int; v_code text; v_n int := 0; v_centers uuid[] := '{}'; v_x uuid;
begin
  if p_certs is null or cardinality(p_certs) = 0 or cardinality(p_certs) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('certificates')));
  end if;
  perform pg_advisory_xact_lock(hashtext('certificates:' || v_year));
  foreach v_id in array p_certs loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not (private.is_center_supervisor(v_actor, c.center_id) or private.has_permission('certificates.approve', c.center_id)) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_center_supervisor'));
    end if;
    if c.status <> 'rejected' or c.approved_by is null or c.template_snapshot ->> 'kind' <> 'program_completion' then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'certificate_not_rerequestable'));
    end if;
    -- القالب: قالبه إن بقي نشطاً، وإلا أحدث قالب نشط لنوعه
    select * into t from public.certificate_templates where id = c.template_id and active;
    if not found then
      select * into t from public.certificate_templates where kind = 'program_completion' and active order by updated_at desc limit 1;
      if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_certificate_template')); end if;
    end if;
    -- من رُفض قبل هذا التعديل أُعيد إلى برنامجه (D253): يُعاد إنهاء برنامجه كما عند إرسال الاختبار
    select * into e from public.exams where id = c.related_entity_id and c.related_entity_type = 'exam';
    if found and exists (select 1 from public.exam_results x where x.exam_id = e.id and x.student_id = c.student_id and x.cert_rejected) then
      select * into ca from public.exam_candidates where exam_id = e.id and student_id = c.student_id;
      if ca.enrollment_id is not null then
        update public.exam_candidates x set had_period = (pp.program is not null), replaced_program = pp.program
          from (select (select program from public.enrollment_program_periods where enrollment_id = ca.enrollment_id and valid_from = e.exam_date) as program) pp
         where x.exam_id = e.id and x.student_id = c.student_id;
        insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
        select en.id, e.exam_date, ca.next_program, en.course_program_id, en.student_id, v_actor from public.enrollments en where en.id = ca.enrollment_id
        on conflict (enrollment_id, valid_from) do update set program = excluded.program, set_by = excluded.set_by, set_at = now();
        perform private.sync_enrollment_program(ca.enrollment_id);
      end if;
      update public.exam_results set cert_rejected = false where exam_id = e.id and student_id = c.student_id;
    end if;
    select coalesce(max(seq), 0) + 1 into v_seq from public.certificates where cert_year = v_year;
    v_code := (select string_agg(substr('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', (get_byte(b, i) % 32) + 1, 1), '')
                 from (select extensions.gen_random_bytes(26) b) rb, generate_series(0, 25) i);
    begin
      insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id,
                                       related_entity_type, related_entity_id, data_snapshot, status, verify_code, requested_by,
                                       center_approved_by, center_approved_at)
      values (v_year, v_seq, 'SQA-' || v_year || '-' || lpad(v_seq::text, 6, '0'), t.id, t.version,
              jsonb_build_object('name', t.name, 'kind', 'program_completion', 'title', t.title, 'body', t.body, 'background_key', t.background_key, 'signatories', '[]'::jsonb),
              c.student_id, c.center_id, c.related_entity_type, c.related_entity_id, c.data_snapshot, 'pending_signatures', v_code, v_actor,
              v_actor, now());
    exception when unique_violation then
      continue;
    end;
    v_n := v_n + 1;
    if not (c.center_id = any (v_centers)) then v_centers := v_centers || c.center_id; end if;
  end loop;
  foreach v_x in array v_centers loop
    perform private.notify_permitted('certificates.approve', v_x, null, 'certificate_pending',
      'شهادات أُعيد طلبها بانتظار موافقتك', 'أعاد مشرف المركز طلبها بعد الرفض', '/certificates', 'certificate', null);
  end loop;
  return v_n;
end
$$;

-- ---------------------------------------------------------------- (2) أي قالب نشط، والنوع للشهادة
create or replace function private.change_certificate_template(p_certs uuid[], p_template uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare t public.certificate_templates; c public.certificates; v_id uuid; v_n int := 0;
begin
  select * into t from public.certificate_templates where id = p_template and active;
  if not found then perform private.raise_error('not_found'); end if;
  if p_certs is null or cardinality(p_certs) = 0 or cardinality(p_certs) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('certificates')));
  end if;
  foreach v_id in array p_certs loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.has_permission('certificates.approve', c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
    end if;
    if c.status not in ('pending_center', 'pending_signatures') then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'certificate_not_pending'));
    end if;
    update public.certificates set template_id = t.id, template_version = t.version,
           template_snapshot = jsonb_build_object('name', t.name, 'kind', c.template_snapshot ->> 'kind', 'title', t.title, 'body', t.body,
                                                  'background_key', t.background_key, 'signatories', coalesce(c.template_snapshot -> 'signatories', '[]'::jsonb))
     where id = c.id;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('changed', v_n);
end
$$;

create or replace function private.request_certificate_reissue(p_cert uuid, p_template uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare t public.certificate_templates; c public.certificates;
begin
  select * into c from public.certificates where id = p_cert for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('certificates.approve', c.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
  end if;
  if c.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'certificate_not_issued')); end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  select * into t from public.certificate_templates where id = p_template and active;
  if not found then perform private.raise_error('not_found'); end if;
  update public.certificates set reissue = jsonb_build_object(
      'template_id', t.id, 'template_version', t.version,
      'snapshot', jsonb_build_object('name', t.name, 'kind', c.template_snapshot ->> 'kind', 'title', t.title, 'body', t.body, 'background_key', t.background_key,
                                     'signatories', coalesce(c.template_snapshot -> 'signatories', '[]'::jsonb)),
      'reason', btrim(p_reason), 'by', (select auth.uid()), 'at', now())
   where id = c.id;
  return jsonb_build_object('id', c.id, 'reissue', true);
end
$$;

create or replace function private.certificate_detail(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_read_certificate(c.id) then
    to_jsonb(c) - 'seal' - 'pdf_key' - 'reissue' || jsonb_build_object('student', p.full_name, 'center', ce.name,
      'approver', a.full_name,
      'has_pdf', c.pdf_key is not null, 'can_revoke', c.status = 'issued' and private.has_permission('certificates.revoke', c.center_id),
      'can_approve', c.status = 'pending_signatures' and private.has_permission('certificates.approve', c.center_id),
      -- معاينة PDF: لمن يوافق، ولمشرف المركز ما بانتظار اعتماده
      'can_preview', (c.status = 'pending_signatures' and private.has_permission('certificates.approve', c.center_id))
                     or (c.status = 'pending_center' and private.is_center_supervisor((select auth.uid()), c.center_id)),
      'can_change_template', c.status in ('pending_center', 'pending_signatures', 'issued') and private.has_permission('certificates.approve', c.center_id),
      'reissue_pending', c.reissue is not null,
      'versions', (select count(*) from public.certificate_versions v where v.certificate_id = c.id),
      'templates', case when private.has_permission('certificates.approve', c.center_id) then
          coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'title', t.title, 'body', t.body, 'current', t.id = c.template_id) order by t.name)
                      from public.certificate_templates t where t.active), '[]'::jsonb) else '[]'::jsonb end)
  end
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id left join public.profiles a on a.id = c.approved_by
   where c.id = p_cert
$$;

-- ---------------------------------------------------------------- (3) نص القوالب النشطة
create or replace function private.active_certificate_templates() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kind', t.kind, 'title', t.title, 'body', t.body,
                   'signatories', (select count(*) from unnest(t.signatory_ids))) order by t.name), '[]'::jsonb)
    from public.certificate_templates t
   where t.active and private.current_user_active()
     and exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid())
                 union all select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor')
$$;

revoke all on function private.rerequestable_certificates(), private.rerequest_certificates(uuid[]) from public, anon;
grant execute on function private.rerequestable_certificates(), private.rerequest_certificates(uuid[]) to authenticated;
create function public.rerequestable_certificates() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rerequestable_certificates() $$;
create function public.rerequest_certificates(p_certs uuid[]) returns int
language sql volatile security invoker set search_path = '' as $$ select private.rerequest_certificates(p_certs) $$;
revoke all on function public.rerequestable_certificates(), public.rerequest_certificates(uuid[]) from public, anon;
grant execute on function public.rerequestable_certificates(), public.rerequest_certificates(uuid[]) to authenticated;
