-- spec/121 (D283): إشعار ورسالة واتساب في كل خطوة من رصد الاختبار إلى صدور الشهادات.
-- الإشعار يُنشأ في خطوته كما كان، ومشغّل على الإشعارات يضع نسخة الواتساب في الصف؛ والمؤقّت القائم (كل 5 دقائق) يرسلها.

-- ---------------------------------------------------------------- الاختبار وشهاداته
create function private.exam_certificates(p_exam uuid) returns setof public.certificates
language sql stable security definer set search_path = ''
as $$
  select c.* from public.exams e join public.certificates c
      on c.related_entity_id = e.id
      or (e.kind = 'course_final' and c.related_entity_id = e.course_id and c.template_snapshot ->> 'kind' = 'course_completion'
          and exists (select 1 from public.exam_candidates x where x.exam_id = e.id and x.student_id = c.student_id))
   where e.id = p_exam
$$;
create function private.certificate_exam(p_cert uuid) returns uuid
language sql stable security definer set search_path = ''
as $$
  select e.id from public.certificates c join public.exams e
      on e.id = c.related_entity_id
      or (e.course_id = c.related_entity_id and e.kind = 'course_final' and e.status = 'approved'
          and exists (select 1 from public.exam_candidates x where x.exam_id = e.id and x.student_id = c.student_id))
   where c.id = p_cert order by e.approved_at desc nulls last limit 1
$$;

-- ---------------------------------------------------------------- الصف
create table public.staff_wa_queue (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  title text not null,
  body text,
  link text,
  entity_type text,
  entity_id uuid,
  exam_id uuid references public.exams (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed', 'cancelled')),
  due_at timestamptz not null default now(),
  message_id uuid,
  batch text,
  phone text,
  attempts int not null default 0,
  claimed_at timestamptz,
  sent_at timestamptz,
  error text check (char_length(error) <= 300),
  created_at timestamptz not null default now()
);
create index staff_wa_queue_due on public.staff_wa_queue (due_at) where status in ('pending', 'sending');
create index staff_wa_queue_user on public.staff_wa_queue (user_id, created_at desc);
create index staff_wa_queue_exam on public.staff_wa_queue (exam_id);
alter table public.staff_wa_queue enable row level security;
alter table public.staff_wa_queue force row level security;
revoke all on public.staff_wa_queue from anon, authenticated;

create function private.queue_staff_wa() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  -- تعذّر الواتساب لا يُفشل الخطوة ولا الإشعار
  begin
    insert into public.staff_wa_queue (user_id, kind, title, body, link, entity_type, entity_id, exam_id)
    select new.user_id, new.kind, new.title, new.body, new.link, new.entity_type, new.entity_id,
           case new.entity_type when 'exam' then (select e.id from public.exams e where e.id = new.entity_id)
                                when 'certificate' then private.certificate_exam(new.entity_id) end
     where exists (select 1 from public.profiles p where p.id = new.user_id and p.account_kind = 'staff');
  exception when others then
    raise warning 'staff_wa_queue: %', sqlerrm;
  end;
  return null;
end
$$;
create trigger notifications_staff_wa after insert on public.notifications for each row
  when (new.kind in ('exam_scored', 'program_cert_center', 'exam_approved', 'certificate_pending', 'certificate_rejected', 'certificates_issued'))
  execute function private.queue_staff_wa();

-- ---------------------------------------------------------------- الخطوات التي لم يكن لها إشعار
-- اعتُمدت النتائج: مشرف القسم للعلم (الدورات أو التحفيظ)
create function private.exam_approved_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.notify(g.user_id, 'exam_approved', 'اعتُمدت نتائج اختبار', new.title, '/exams/' || new.id, 'exam', new.id)
     from public.user_global_roles g
    where g.role = case private.exam_qualifier(new.kind) when 'course' then 'courses_supervisor' else 'hifz_supervisor' end
      and g.user_id is distinct from (select auth.uid());
  return null;
end
$$;
create trigger trg_exam_approved_notify after update of status on public.exams for each row
  when (new.status = 'approved' and old.status is distinct from 'approved') execute function private.exam_approved_notify();

-- صدرت شهادات الاختبار أو رُفضت: مشرفو المركز والمسؤول عن الرصد
create function private.certificate_outcome_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  v_exam uuid := private.certificate_exam(new.id);
  v_user uuid;
  v_n int;
begin
  if v_exam is null then return null; end if;
  select * into e from public.exams where id = v_exam;
  if new.status = 'rejected' then
    -- مشرفو المركز ومن طلبها يُشعَرون من reject_certificates
    if e.examiner_id is distinct from new.requested_by and e.examiner_id is distinct from (select auth.uid())
       and not private.is_center_supervisor(e.examiner_id, e.center_id) then
      perform private.notify(e.examiner_id, 'certificate_rejected', 'رفضت الإدارة شهادة',
        coalesce(new.data_snapshot ->> 'student', '') || ' · ' || e.title || ' · ' || coalesce(new.decision_note, ''), '/exams/' || e.id, 'certificate', new.id);
    end if;
    return null;
  end if;
  -- الشهادات تصدر واحدة واحدة: إشعار واحد بعد آخر ما وُوفق عليه
  perform pg_advisory_xact_lock(hashtext('exam_certs:' || v_exam));
  if exists (select 1 from private.exam_certificates(v_exam) c where c.status = 'rendering') then return null; end if;
  select count(*) into v_n from private.exam_certificates(v_exam) c where c.status = 'issued';
  for v_user in select m.user_id from public.center_memberships m where m.center_id = e.center_id and m.role = 'center_supervisor' and m.active
                union select e.examiner_id loop
    perform private.notify(v_user, 'certificates_issued', 'صدرت شهادات اختبار', e.title || ' · ' || v_n, '/exams/' || e.id, 'exam', e.id);
  end loop;
  return null;
end
$$;
create trigger trg_certificate_outcome after update of status on public.certificates for each row
  when ((new.status = 'issued' and old.status = 'rendering') or (new.status = 'rejected' and old.status = 'pending_signatures' and new.approved_by is not null))
  execute function private.certificate_outcome_notify();

create or replace function private.center_approve_certificates(p_certs uuid[]) returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  c public.certificates;
  v_n int := 0;
  v_exams uuid[] := '{}';
  v_x uuid;
begin
  if p_certs is null or cardinality(p_certs) = 0 or cardinality(p_certs) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('certificates')));
  end if;
  foreach v_id in array p_certs loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.is_center_supervisor(v_actor, c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_center_supervisor'));
    end if;
    if c.status <> 'pending_center' then continue; end if;
    update public.certificates set status = 'pending_signatures', center_approved_by = v_actor, center_approved_at = now() where id = c.id;
    v_n := v_n + 1;
    if c.related_entity_type = 'exam' and not (c.related_entity_id = any (v_exams)) then v_exams := v_exams || c.related_entity_id; end if;
  end loop;
  foreach v_x in array v_exams loop perform private.finish_program_exam_center(v_x); end loop;
  -- إشعار واحد للإدارة لكل كشف (لا لكل شهادة)، باسم اختباره (D283)
  foreach v_x in array v_exams loop
    perform private.notify_permitted('certificates.approve', e.center_id, null, 'certificate_pending',
      'كشف شهادات بانتظار موافقتك', e.title || ' · اعتمده مشرف المركز', '/certificates', 'exam', e.id)
       from public.exams e where e.id = v_x;
  end loop;
  return v_n;
end
$$;

-- ---------------------------------------------------------------- الحجز والنتيجة (service_role وحده)
-- ما فات أوانه (اعتُمد أو أُعيد فتحه أو وُوفق عليه قبل الإرسال) لا يُرسل
create function private.staff_wa_stale(q public.staff_wa_queue) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case
    when q.created_at < now() - interval '2 days' then true
    when q.kind in ('exam_scored', 'program_cert_center') then not exists (select 1 from public.exams e where e.id = q.entity_id and e.status = 'scored')
    when q.kind = 'exam_approved' then not exists (select 1 from public.exams e where e.id = q.entity_id and e.status = 'approved')
    when q.kind = 'certificate_pending' and q.entity_type = 'exam' then not exists (select 1 from private.exam_certificates(q.entity_id) c where c.status = 'pending_signatures')
    when q.kind = 'certificate_pending' then not exists (select 1 from public.certificates c where c.id = q.entity_id and c.status = 'pending_signatures')
    else false end
$$;

-- رسالة واحدة لكل شخص بكل ما ينتظره في الدورة، وبند واحد لكل خطوة في الاختبار
create function private.staff_wa_claim(p_batch text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  u record;
  v_msg uuid;
  v_phone text;
  v_items jsonb;
  v_out jsonb := '[]';
begin
  if not pg_try_advisory_xact_lock(hashtext('staff_wa_claim')) then return v_out; end if;
  update public.staff_wa_queue set status = 'pending', batch = null, message_id = null
   where status = 'sending' and claimed_at < now() - interval '10 minutes';
  update public.staff_wa_queue q set status = 'cancelled' where q.status = 'pending' and q.due_at <= now() and private.staff_wa_stale(q);
  for u in select q.user_id from public.staff_wa_queue q where q.status = 'pending' and q.due_at <= now()
            group by q.user_id order by min(q.created_at) limit 50 loop
    v_phone := private.recipient_wa_phone(u.user_id);
    if v_phone is null then
      update public.staff_wa_queue set status = 'failed', error = 'لا رقم واتساب' where user_id = u.user_id and status = 'pending' and due_at <= now();
      continue;
    end if;
    v_msg := gen_random_uuid();
    update public.staff_wa_queue set status = 'sending', batch = p_batch, message_id = v_msg, phone = v_phone, claimed_at = now(), attempts = attempts + 1
     where user_id = u.user_id and status = 'pending' and due_at <= now();
    select jsonb_agg(jsonb_build_object('kind', g.kind, 'link', g.link, 'title', coalesce(e.title, g.body, g.title), 'center', c.name,
             'exam_kind', e.kind,
             'total', (select count(*) from public.exam_results r where r.exam_id = e.id),
             'passed', (select count(*) from public.exam_results r where r.exam_id = e.id and r.passed),
             'certificates', case g.kind when 'certificate_pending' then coalesce(nullif((select count(*) from private.exam_certificates(e.id) x where x.status = 'pending_signatures'), 0), g.n)
                                         when 'certificates_issued' then (select count(*) from private.exam_certificates(e.id) x where x.status = 'issued')
                                         else g.n end) order by g.at)
      into v_items
      from (select q.kind, q.exam_id, case when q.exam_id is null then q.entity_id end as other, count(distinct q.entity_id) as n, min(q.created_at) as at,
                   (array_agg(q.link order by q.created_at desc))[1] as link, (array_agg(q.body order by q.created_at desc))[1] as body, min(q.title) as title
              from public.staff_wa_queue q where q.message_id = v_msg group by 1, 2, 3) g
      left join public.exams e on e.id = g.exam_id left join public.centers c on c.id = e.center_id;
    v_out := v_out || (select jsonb_build_array(jsonb_build_object('id', v_msg, 'phone', v_phone, 'name', p.full_name, 'honorific', p.honorific, 'items', v_items))
                         from public.profiles p where p.id = u.user_id);
  end loop;
  return v_out;
end
$$;

create function private.staff_wa_result(p_batch text, p_rejected jsonb, p_error text) returns int
language plpgsql security definer set search_path = ''
as $$
declare v_n int;
begin
  if p_error is not null then
    -- تعطّل الخدمة: يُعاد كل 5 دقائق حتى 4 ساعات
    update public.staff_wa_queue set status = case when attempts >= 48 then 'failed' else 'pending' end,
           due_at = now() + interval '4 minutes', error = left(p_error, 300), batch = null, message_id = null
     where batch = p_batch and status = 'sending';
    return 0;
  end if;
  update public.staff_wa_queue q set status = 'failed', error = left(coalesce(x ->> 'reason', 'رُفضت الرسالة'), 300)
    from jsonb_array_elements(coalesce(p_rejected, '[]'::jsonb)) x
   where q.batch = p_batch and q.status = 'sending' and q.message_id::text = x ->> 'externalId';
  update public.staff_wa_queue set status = 'sent', sent_at = now(), error = null where batch = p_batch and status = 'sending';
  get diagnostics v_n = row_count;
  return v_n;
end
$$;

create function public.admin_staff_wa_claim(p_batch text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.staff_wa_claim(p_batch) $$;
create function public.admin_staff_wa_result(p_batch text, p_rejected jsonb, p_error text) returns int
language sql security invoker set search_path = '' as $$ select private.staff_wa_result(p_batch, p_rejected, p_error) $$;

revoke all on function private.exam_certificates(uuid), private.certificate_exam(uuid), private.queue_staff_wa(), private.exam_approved_notify(),
  private.certificate_outcome_notify(), private.staff_wa_stale(public.staff_wa_queue), private.staff_wa_claim(text), private.staff_wa_result(text, jsonb, text),
  public.admin_staff_wa_claim(text), public.admin_staff_wa_result(text, jsonb, text) from public, anon, authenticated;
grant execute on function private.staff_wa_claim(text), private.staff_wa_result(text, jsonb, text),
  public.admin_staff_wa_claim(text), public.admin_staff_wa_result(text, jsonb, text) to service_role;
notify pgrst, 'reload schema';
