-- spec/108: (أ) توقيع أعضاء لجنة الاختبار على الشهادة يختارهم الموافق، وترتيب الشهادة ذات اللجنة من اليمين:
--     أعضاء اللجنة ← مشرف المركز ← المختارون من الموقّعين (مدير الأكاديمية)؛ يعدّل D249 للشهادة ذات اللجنة.
--     عضو اللجنة يُعدّ معتمداً للشهادة الصادرة عن اختباره (استثناء D126 بقرار المالك)، وتوقيعه من «توقيعي».
-- (ب) تغيير قالب الشهادة بعد طلبها: قبل الإصدار تُستبدل اللقطة؛ وبعده «إعادة إصدار» تبقي الرقم والرمز والتاريخ والموقّعين،
--     وتحفظ النسخة السابقة (بصمتها وختمها) فيبقى ملفها القديم قابلاً للتحقق. يعدّل D91.

-- ---------------------------------------------------------------- النسخ السابقة وطلب إعادة الإصدار
create table public.certificate_versions (
  id uuid primary key default gen_random_uuid(),
  certificate_id uuid not null references public.certificates (id) on delete cascade,
  pdf_key text,
  pdf_sha256 text not null check (pdf_sha256 ~ '^[0-9a-f]{64}$'),
  seal text not null,
  key_id text not null,
  issued_at timestamptz not null,
  template_snapshot jsonb not null,
  replaced_at timestamptz not null default now(),
  replaced_by uuid references public.profiles (id),
  reason text not null check (char_length(btrim(reason)) between 3 and 500)
);
create index certificate_versions_cert_idx on public.certificate_versions (certificate_id);
create index certificate_versions_sha_idx on public.certificate_versions (pdf_sha256);
create trigger trg_audit after insert or update or delete on public.certificate_versions for each row execute function private.audit_row();
alter table public.certificate_versions enable row level security;
alter table public.certificate_versions force row level security;
revoke all on public.certificate_versions from anon, authenticated;

-- طلب إعادة الإصدار المعلّق: {snapshot, reason, by, at}؛ يُطبَّق ذرّياً بعد نجاح الرسم والختم، فلا تخرج الشهادة من «صادرة» إن فشل الرسم
alter table public.certificates add column reissue jsonb;

-- ---------------------------------------------------------------- أعضاء لجنة الشهادة
-- الاختبار الذي صدرت عنه الشهادة: المرتبط بها مباشرة، أو «نهائي الدورة» لشهادة الدورة
create function private.certificate_committee(p_cert uuid) returns table (user_id uuid)
language sql stable security definer set search_path = ''
as $$
  select distinct m.user_id
    from public.certificates c
    join public.exams e on (c.related_entity_type = 'exam' and e.id = c.related_entity_id)
                        or (c.related_entity_type = 'course' and e.course_id = c.related_entity_id and e.kind = 'course_final' and e.status = 'approved')
    join public.exam_committee m on m.exam_id = e.id
   where c.id = p_cert
$$;

-- ---------------------------------------------------------------- الموقّعون (5 معاملات)
create or replace function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean, p_committee uuid[]) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with k as (
    select (c.template_snapshot ->> 'kind') = 'course_completion' as course,
           exists (select 1 from private.certificate_committee(c.id)) as has_committee
      from public.certificates c where c.id = p_cert
  ), x as (
    -- لجنة: أعضاؤها المختارون أولاً (1)، ثم مشرف المركز (2)، ثم المختارون من الموقّعين (3)؛ والمعلم لا يُضاف
    select null::uuid as id, m.user_id, 'عضو لجنة الاختبار'::text as title, 1 as rank
      from private.certificate_committee(p_cert) m
     where (select has_committee from k) and m.user_id = any (coalesce(p_committee, '{}'))
    union all
    select s.id, s.user_id, s.title,
           case when (select has_committee from k) then 3
                when not coalesce((select course from k), false) then 1
                when exists (select 1 from public.user_global_roles r where r.user_id = s.user_id and r.role = 'courses_supervisor') then 2
                else 4 end
      from public.signatories s where s.active and s.id = any (coalesce(p_signatories, '{}'))
    union all
    select s.id, s.user_id, s.title, case when (select has_committee from k) then 2 when coalesce((select course from k), false) then 3 else 2 end
      from public.signatories s join public.certificates c on c.id = p_cert
      join public.center_memberships m on m.user_id = s.user_id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
     where s.active and coalesce(p_supervisor, false)
    union all
    select s.id, s.user_id, s.title, case when coalesce((select course from k), false) then 1 else 3 end
      from public.signatories s join public.certificates c on c.id = p_cert
      join public.exams e on e.id = c.related_entity_id or (c.related_entity_type = 'course' and e.course_id = c.related_entity_id)
      join public.circle_teachers t on t.circle_id = e.circle_id and t.user_id = s.user_id and t.kind = 'main' and t.valid_to is null
     where s.active and coalesce(p_teacher, false) and not coalesce((select has_committee from k), false)
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name, 'honorific', p.honorific)
                            order by g.rank, p.full_name), '[]'::jsonb)
    from (select distinct on (x.user_id) x.* from x order by x.user_id, x.rank) g
    join public.profiles p on p.id = g.user_id
$$;

-- الصيغة القديمة (4 معاملات) تبقى لمن يستدعيها: بلا لجنة
create or replace function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql stable security definer set search_path = ''
as $$ select private.certificate_signers(p_cert, p_signatories, p_supervisor, p_teacher, '{}'::uuid[]) $$;

-- ---------------------------------------------------------------- بيانات الرسم: التوقيع من صاحبه (D126)، وبترتيب اللقطة، وقالب إعادة الإصدار إن وُجد
create or replace function private.certificate_render_data(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'verify_code', c.verify_code,
           'template', coalesce(c.reissue -> 'snapshot', c.template_snapshot), 'reissue', c.reissue is not null, 'issued_at', c.issued_at,
           'data', c.data_snapshot, 'student', p.full_name, 'center', ce.name, 'center_code', ce.code, 'created_at', c.created_at,
           'signatures', coalesce((select jsonb_agg(sg || jsonb_build_object('signature_key', private.signature_key_of((sg ->> 'user_id')::uuid), 'signed_at', c.approved_at) order by o)
                                     from jsonb_array_elements(coalesce(c.reissue -> 'snapshot', c.template_snapshot) -> 'signatories') with ordinality t(sg, o)), '[]'::jsonb))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.id = p_cert
$$;

-- ---------------------------------------------------------------- المعاينة والموافقة بأعضاء اللجنة
create function private.certificate_preview_data(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean, p_committee uuid[]) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select private.certificate_render_data(p_cert) || jsonb_build_object('signatures',
    coalesce((select jsonb_agg(sg || jsonb_build_object('signature_key', private.signature_key_of((sg ->> 'user_id')::uuid), 'signed_at', now()) order by o)
                from jsonb_array_elements(private.certificate_signers(p_cert, p_signatories, p_supervisor, p_teacher, p_committee)) with ordinality t(sg, o)), '[]'::jsonb))
$$;

drop function public.admin_certificate_preview_data(uuid, uuid[], boolean, boolean);
create function public.admin_certificate_preview_data(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean, p_committee uuid[] default '{}') returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_preview_data(p_cert, p_signatories, p_supervisor, p_teacher, p_committee) $$;

-- الموافقة: كما في D253 مع أعضاء اللجنة
create function private.approve_certificates(p_certs uuid[], p_signatories uuid[], p_supervisor boolean, p_teacher boolean, p_committee uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  c public.certificates;
  v_sigs jsonb;
  v_out jsonb := '[]';
  v_examiner uuid;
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
    v_sigs := private.certificate_signers(c.id, p_signatories, p_supervisor, p_teacher, p_committee);
    update public.certificates set status = 'rendering', approved_by = v_actor, approved_at = now(),
           template_snapshot = template_snapshot || jsonb_build_object('signatories', v_sigs)
     where id = c.id;
    if (c.template_snapshot ->> 'kind') = 'program_completion' and c.related_entity_type = 'exam' then
      select examiner_id into v_examiner from public.exams where id = c.related_entity_id;
      perform private.notify(v_examiner, 'program_cert_issued', 'صدرت شهادة إنهاء برنامج',
        coalesce(c.data_snapshot ->> 'student', '') || ' · ' || coalesce(c.data_snapshot ->> 'program', ''),
        '/certificates/' || c.id, 'certificate', c.id);
      perform private.notify(u, 'program_cert_issued', 'صدرت شهادتك لإنهاء برنامج', coalesce(c.data_snapshot ->> 'program', ''),
                             '/my-certificates', 'certificate', c.id)
         from (select s.profile_id as u from public.students s where s.id = c.student_id and s.profile_id is not null
               union select g.guardian_id from public.guardian_students g where g.student_id = c.student_id) q;
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', c.id, 'signers', jsonb_array_length(v_sigs)));
  end loop;
  return v_out;
end
$$;

create or replace function private.approve_certificates(p_certs uuid[], p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql volatile security definer set search_path = ''
as $$ select private.approve_certificates(p_certs, p_signatories, p_supervisor, p_teacher, '{}'::uuid[]) $$;

drop function public.approve_certificates(uuid[], uuid[], boolean, boolean);
create function public.approve_certificates(p_certs uuid[], p_signatories uuid[] default '{}', p_supervisor boolean default false, p_teacher boolean default false,
                                            p_committee uuid[] default '{}') returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.approve_certificates(p_certs, p_signatories, p_supervisor, p_teacher, p_committee) $$;

-- صندوق الموافقة: أعضاء لجنة كل طلب (للاختيار)
create or replace function private.certificate_approval_data() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('certificates.approve', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
  end if;
  return jsonb_build_object(
    'pending', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'serial', c.serial, 'student', p.full_name, 'title', c.template_snapshot ->> 'title',
                   'center', ce.name, 'related', coalesce(c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam', c.justification),
                   'grade', c.data_snapshot ->> 'grade', 'score', c.data_snapshot ->> 'score', 'requested_by', r.full_name,
                   'exam_id', case when c.related_entity_type = 'exam' then c.related_entity_id end, 'center_id', c.center_id,
                   'committee', coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', mp.full_name,
                                                   'has_signature', private.signature_key_of(m.user_id) is not null) order by mp.full_name)
                                            from private.certificate_committee(c.id) m join public.profiles mp on mp.id = m.user_id), '[]'::jsonb))
                   order by ce.name, p.full_name)
        from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
        join public.centers ce on ce.id = c.center_id left join public.profiles r on r.id = c.requested_by
       where c.status = 'pending_signatures'), '[]'::jsonb),
    'signatories', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', p.full_name, 'title', g.title, 'has_signature', g.signature_key is not null) order by p.full_name)
        from public.signatories g join public.profiles p on p.id = g.user_id where g.active), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- تغيير القالب
-- قبل الإصدار: قالب نشط من النوع نفسه (أو آخر تعديل للقالب نفسه)، فرادى أو دفعة؛ والموقّعون المثبتون يبقون
create function private.change_certificate_template(p_certs uuid[], p_template uuid) returns jsonb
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
    if t.kind <> c.template_snapshot ->> 'kind' then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_kind_mismatch'));
    end if;
    update public.certificates set template_id = t.id, template_version = t.version,
           template_snapshot = jsonb_build_object('name', t.name, 'kind', t.kind, 'title', t.title, 'body', t.body, 'background_key', t.background_key,
                                                  'signatories', coalesce(c.template_snapshot -> 'signatories', '[]'::jsonb))
     where id = c.id;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('changed', v_n);
end
$$;

-- بعد الإصدار: طلب إعادة الإصدار بقالب (يرسمه خادم التطبيق ثم admin_finalize_reissue)
create function private.request_certificate_reissue(p_cert uuid, p_template uuid, p_reason text) returns jsonb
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
  if t.kind <> c.template_snapshot ->> 'kind' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_kind_mismatch'));
  end if;
  update public.certificates set reissue = jsonb_build_object(
      'template_id', t.id, 'template_version', t.version,
      'snapshot', jsonb_build_object('name', t.name, 'kind', t.kind, 'title', t.title, 'body', t.body, 'background_key', t.background_key,
                                     'signatories', coalesce(c.template_snapshot -> 'signatories', '[]'::jsonb)),
      'reason', btrim(p_reason), 'by', (select auth.uid()), 'at', now())
   where id = c.id;
  return jsonb_build_object('id', c.id, 'reissue', true);
end
$$;

-- يطبّق إعادة الإصدار ذرّياً: تُحفظ النسخة السابقة، وتُثبَّت الجديدة (الرقم والرمز والتاريخ كما هي)
create function private.finalize_certificate_reissue(p_cert uuid, p_pdf_key text, p_sha256 text, p_seal text, p_key_id text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.certificates;
begin
  select * into c from public.certificates where id = p_cert for update;
  if not found or c.status <> 'issued' or c.reissue is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_pending_reissue'));
  end if;
  insert into public.certificate_versions (certificate_id, pdf_key, pdf_sha256, seal, key_id, issued_at, template_snapshot, replaced_by, reason)
  values (c.id, c.pdf_key, c.pdf_sha256, c.seal, c.key_id, c.issued_at, c.template_snapshot, (c.reissue ->> 'by')::uuid, c.reissue ->> 'reason');
  update public.certificates set template_id = (c.reissue ->> 'template_id')::uuid, template_version = (c.reissue ->> 'template_version')::int,
         template_snapshot = c.reissue -> 'snapshot', pdf_key = p_pdf_key, pdf_sha256 = p_sha256, seal = p_seal, key_id = p_key_id, reissue = null
   where id = c.id returning * into c;
  perform private.notify(u.uid, 'certificate_issued', 'صدرت نسخة جديدة من شهادتك', (c.template_snapshot ->> 'title') || ' · ' || c.serial, '/my-certificates', 'certificate', c.id)
    from (select s.profile_id uid from public.students s where s.id = c.student_id
          union select g.guardian_id from public.guardian_students g where g.student_id = c.student_id) u where u.uid is not null;
  return to_jsonb(c) - 'seal';
end
$$;

create function private.cancel_certificate_reissue(p_cert uuid) returns void
language sql volatile security definer set search_path = ''
as $$ update public.certificates set reissue = null where id = p_cert $$;

-- التحقق: بصمات النسخ السابقة (ملف قديم صحيح استُبدل)
create or replace function private.verify_certificate(p_code text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('serial', c.serial, 'status', c.status, 'kind', c.template_snapshot ->> 'kind', 'title', c.template_snapshot ->> 'title',
           'student', case when c.public_name_hidden then null else p.full_name end, 'name_hidden', c.public_name_hidden,
           'related', coalesce(c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam'), 'center', ce.name, 'center_code', ce.code,
           'issued_at', c.issued_at, 'revoked_at', c.revoked_at, 'revoke_reason', c.revoke_reason,
           'pdf_sha256', c.pdf_sha256, 'seal', c.seal, 'key_id', c.key_id, 'student_display_name', p.full_name,
           'related_entity_id', c.related_entity_id,
           'replaced_by', (select jsonb_build_object('serial', n.serial, 'code', n.verify_code) from public.certificates n
                            where n.replaces_id = c.id and n.status = 'issued' limit 1),
           'previous', coalesce((select jsonb_agg(jsonb_build_object('pdf_sha256', v.pdf_sha256, 'replaced_at', v.replaced_at) order by v.replaced_at)
                                   from public.certificate_versions v where v.certificate_id = c.id), '[]'::jsonb))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.verify_code = upper(p_code) and c.status in ('issued', 'revoked')
$$;

-- صفحة الشهادة: القوالب المتاحة لتغييرها، وهل يملك ذلك
create or replace function private.certificate_detail(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_read_certificate(c.id) then
    to_jsonb(c) - 'seal' - 'pdf_key' - 'reissue' || jsonb_build_object('student', p.full_name, 'center', ce.name,
      'approver', a.full_name,
      'has_pdf', c.pdf_key is not null, 'can_revoke', c.status = 'issued' and private.has_permission('certificates.revoke', c.center_id),
      'can_approve', c.status = 'pending_signatures' and private.has_permission('certificates.approve', c.center_id),
      'can_change_template', c.status in ('pending_center', 'pending_signatures', 'issued') and private.has_permission('certificates.approve', c.center_id),
      'reissue_pending', c.reissue is not null,
      'versions', (select count(*) from public.certificate_versions v where v.certificate_id = c.id),
      'templates', case when private.has_permission('certificates.approve', c.center_id) then
          coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'title', t.title, 'current', t.id = c.template_id) order by t.name)
                      from public.certificate_templates t where t.active and t.kind = c.template_snapshot ->> 'kind'), '[]'::jsonb) else '[]'::jsonb end)
  end
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id left join public.profiles a on a.id = c.approved_by
   where c.id = p_cert
$$;

-- ---------------------------------------------------------------- الصلاحيات والأغلفة
revoke all on function private.certificate_committee(uuid), private.certificate_signers(uuid, uuid[], boolean, boolean, uuid[]),
  private.certificate_preview_data(uuid, uuid[], boolean, boolean, uuid[]), private.approve_certificates(uuid[], uuid[], boolean, boolean, uuid[]),
  private.change_certificate_template(uuid[], uuid), private.request_certificate_reissue(uuid, uuid, text),
  private.finalize_certificate_reissue(uuid, text, text, text, text), private.cancel_certificate_reissue(uuid),
  public.admin_certificate_preview_data(uuid, uuid[], boolean, boolean, uuid[]), public.approve_certificates(uuid[], uuid[], boolean, boolean, uuid[])
  from public, anon, authenticated;
grant execute on function private.approve_certificates(uuid[], uuid[], boolean, boolean, uuid[]), public.approve_certificates(uuid[], uuid[], boolean, boolean, uuid[]),
  private.change_certificate_template(uuid[], uuid), private.request_certificate_reissue(uuid, uuid, text) to authenticated;
grant execute on function private.certificate_committee(uuid), private.certificate_signers(uuid, uuid[], boolean, boolean, uuid[]),
  private.certificate_preview_data(uuid, uuid[], boolean, boolean, uuid[]), public.admin_certificate_preview_data(uuid, uuid[], boolean, boolean, uuid[]),
  private.finalize_certificate_reissue(uuid, text, text, text, text), private.cancel_certificate_reissue(uuid) to service_role;

create function public.change_certificate_template(p_certs uuid[], p_template uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.change_certificate_template(p_certs, p_template) $$;
create function public.request_certificate_reissue(p_cert uuid, p_template uuid, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.request_certificate_reissue(p_cert, p_template, p_reason) $$;
create function public.admin_finalize_certificate_reissue(p_cert uuid, p_pdf_key text, p_sha256 text, p_seal text, p_key_id text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.finalize_certificate_reissue(p_cert, p_pdf_key, p_sha256, p_seal, p_key_id) $$;
create function public.admin_cancel_certificate_reissue(p_cert uuid) returns void
language sql volatile security invoker set search_path = '' as $$ select private.cancel_certificate_reissue(p_cert) $$;
revoke all on function public.change_certificate_template(uuid[], uuid), public.request_certificate_reissue(uuid, uuid, text),
  public.admin_finalize_certificate_reissue(uuid, text, text, text, text), public.admin_cancel_certificate_reissue(uuid) from public, anon;
grant execute on function public.change_certificate_template(uuid[], uuid), public.request_certificate_reissue(uuid, uuid, text) to authenticated;
revoke all on function public.admin_finalize_certificate_reissue(uuid, text, text, text, text), public.admin_cancel_certificate_reissue(uuid) from authenticated;
grant execute on function public.admin_finalize_certificate_reissue(uuid, text, text, text, text), public.admin_cancel_certificate_reissue(uuid) to service_role;
