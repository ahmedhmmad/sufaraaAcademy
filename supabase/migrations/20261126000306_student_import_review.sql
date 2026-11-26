-- D184 (spec/77): شاشة مراجعة صفوف الاستيراد المحجوزة. كل صف حجزه استيراد الطلاب (يشبه طالباً قائماً، أو في مركز آخر، أو بلا هوية…)
-- يُحفظ في طابور مع المرشحين من القائمين، ويحسمه المدير: ربط بقائم (إثراؤه)، أو إنشاء طالب جديد (بالكلمة الافتراضية)، أو تخطٍّ.
-- لا يُنشئ تكراراً بلا قرار صريح، وكل حسم يمرّ بدالة الاستيراد نفسها (معاملة واحدة) ويُدوَّن في التدقيق وسجل الدفعات.

create table public.student_import_review (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid references public.student_import_batches (id),
  row_no int not null,
  center_id uuid not null references public.centers (id),
  dedupe_key text not null,
  status text not null default 'open' check (status in ('open', 'resolved', 'skipped')),
  category text not null check (category in ('other_center', 'similar', 'ambiguous', 'id_taken', 'no_id', 'account_failed', 'held')),
  reason text,
  display jsonb not null,
  payload jsonb not null,          -- الصف كاملاً بما فيه الهوية مشفَّرة؛ لا يُمنح لـ authenticated
  candidates jsonb not null default '[]',
  resolution jsonb,
  created_at timestamptz not null default now(),
  created_by uuid,
  resolved_at timestamptz,
  resolved_by uuid,
  check ((status = 'open') = (resolved_at is null))
);
create unique index student_import_review_open_key on public.student_import_review (dedupe_key) where status = 'open';
create index student_import_review_status_idx on public.student_import_review (status, created_at);
create trigger trg_audit after insert or update or delete on public.student_import_review for each row execute function private.audit_row();
alter table public.student_import_review enable row level security;
alter table public.student_import_review force row level security;
create policy student_import_review_select on public.student_import_review for select to authenticated
  using (private.has_permission('students.manage', center_id) or private.has_permission('users.create_student', center_id));
revoke all on public.student_import_review from public, anon, authenticated;
grant select (id, batch_id, row_no, center_id, status, category, reason, display, candidates, resolution, created_at, resolved_at) on public.student_import_review to authenticated;

-- ── المرشحون: طلاب قائمون يُحتمل أنهم الشخص نفسه ──
create function private.review_candidates(p_center uuid, p_name text, p_birth date, p_hash text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_nm text := private.norm_ar_name(p_name);
  v_tk text[] := regexp_split_to_array(private.norm_ar_name(p_name), ' ');
  v_sq text := replace(private.norm_ar_name(p_name), ' ', '');
begin
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.rank, x.full_name) from (
      select s.id as student_id, p.full_name, p.birth_date, ce.name as center_name, s.home_center_id as center_id, (s.home_center_id = p_center) as same_center,
             (select c.name from public.enrollments e join public.circles c on c.id = e.circle_id where e.student_id = s.id and e.status = 'active' limit 1) as circle,
             case when p_hash is not null and p.national_id_hash = p_hash then 'id'
                  when private.norm_ar_name(p.full_name) = v_nm then 'exact'
                  when replace(private.norm_ar_name(p.full_name), ' ', '') = v_sq then 'spacing'
                  else 'first_last' end as match,
             (case when s.home_center_id = p_center then 0 else 10 end
              + case when p_hash is not null and p.national_id_hash = p_hash then 0
                     when private.norm_ar_name(p.full_name) = v_nm then 1
                     when replace(private.norm_ar_name(p.full_name), ' ', '') = v_sq then 2 else 3 end) as rank
        from public.students s join public.profiles p on p.id = s.profile_id join public.centers ce on ce.id = s.home_center_id
       where (p_hash is not null and p.national_id_hash = p_hash)
          or private.norm_ar_name(p.full_name) = v_nm
          or replace(private.norm_ar_name(p.full_name), ' ', '') = v_sq
          or (cardinality(v_tk) >= 2 and private.name_matches(p.full_name, p_name)
              and (p_birth is null or p.birth_date is null or p.birth_date = p_birth))
       order by 9, p.full_name limit 6) x), '[]'::jsonb);
end
$$;

-- ── الطابور: يُستدعى من students_form_run عند التطبيق ──
create function private.queue_student_review(p_batch uuid, p_rows jsonb, p_report jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare
  rep jsonb;
  src jsonb;
  v_center uuid;
  v_birth date;
  v_cands jsonb;
  v_cat text;
  v_reason text;
  v_n int := 0;
  v_key text;
begin
  for rep in select * from jsonb_array_elements(p_report) loop
    if rep ->> 'status' not in ('error', 'new') then continue; end if;
    select x into src from jsonb_array_elements(p_rows) x where x -> 'row' = rep -> 'row' limit 1;
    if src is null then continue; end if;
    v_center := nullif(src ->> 'center_id', '')::uuid;
    if v_center is null or not exists (select 1 from public.centers c where c.id = v_center) then continue; end if;
    if not private.has_permission('students.manage', v_center) and not private.has_permission('users.create_student', v_center) then continue; end if;
    v_birth := nullif(src ->> 'birth_date', '')::date;
    v_cands := private.review_candidates(v_center, src ->> 'full_name', v_birth, nullif(src ->> 'id_hash', ''));
    v_reason := coalesce(rep -> 'messages' ->> 0, 'لم يُنشأ حساب: لا هوية صالحة أو تعذّر الإنشاء');
    v_cat := case
      when rep ->> 'status' = 'new' and nullif(src ->> 'id_hash', '') is null then 'no_id'
      when rep ->> 'status' = 'new' then 'account_failed'
      when coalesce((src ->> 'force_review')::boolean, false) then 'held'
      when v_reason like 'رقم الهوية مسجَّل لطالب آخر%' then 'id_taken'
      when v_reason like 'الاسم يطابق أكثر من طالب%' then 'ambiguous'
      when v_reason like 'موجود بالاسم نفسه في «%' then 'other_center'
      else 'similar' end;
    v_key := md5(v_center::text || '|' || private.norm_ar_name(src ->> 'full_name') || '|' || coalesce(v_birth::text, ''));
    insert into public.student_import_review (batch_id, row_no, center_id, dedupe_key, category, reason, display, payload, candidates, created_by)
    values (p_batch, (src ->> 'row')::int, v_center, v_key, v_cat, v_reason,
            jsonb_build_object('full_name', src ->> 'full_name', 'birth_date', src ->> 'birth_date', 'gender', src ->> 'gender',
                               'center_name', (select name from public.centers where id = v_center), 'id_last4', src ->> 'id_last4',
                               'whatsapp_last4', right(src ->> 'whatsapp', 4), 'program', src ->> 'program_label', 'teacher', src ->> 'teacher_name',
                               'joined_at', src ->> 'joined_at', 'source_rows', src -> 'source_rows', 'warnings', coalesce(src -> 'warnings', '[]')),
            src - 'force_review', v_cands, (select auth.uid()))
    on conflict (dedupe_key) where status = 'open' do update
      set batch_id = excluded.batch_id, row_no = excluded.row_no, category = excluded.category, reason = excluded.reason,
          display = excluded.display, payload = excluded.payload, candidates = excluded.candidates;
    v_n := v_n + 1;
  end loop;
  return v_n;
end
$$;

-- ── تعديل students_form_run: صف مفروض الهدف (حسم المراجعة)، وصف محجوز بقرار المشغّل، وإدراج الطابور عند التطبيق ──
do $patch$
declare
  v_def text;
  a_amb text := E'    if coalesce(cardinality(v_ids), 0) > 1 then\n';
  a_tail text := E'    perform audit.log(''students_form_import''';
begin
  v_def := pg_get_functiondef('private.students_form_run(jsonb, boolean, text, text, int)'::regprocedure);
  if position(a_amb in v_def) = 0 or position(a_tail in v_def) = 0 then
    raise exception 'students_form_run: موضع التعديل غير موجود';
  end if;
  v_def := replace(v_def, a_amb, $b$    if nullif(r ->> 'force_student_id', '') is not null then
      v_ids := array[(r ->> 'force_student_id')::uuid];
      if not exists (select 1 from public.students x where x.id = v_ids[1]) then
        v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error', 'messages', jsonb_build_array('الطالب المختار غير موجود')));
        v_n_err := v_n_err + 1; continue;
      end if;
    elsif coalesce((r ->> 'force_review')::boolean, false) then
      v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error',
        'messages', jsonb_build_array('حُجز للمراجعة بقرار المشغّل: يشبه طالباً قائماً')));
      v_n_err := v_n_err + 1; continue;
    end if;
$b$ || a_amb);
  v_def := replace(v_def, a_tail, E'    if p_file_name is distinct from ''مراجعة'' then\n      perform private.queue_student_review(v_batch, p_rows, v_out);\n    end if;\n' || a_tail);
  execute v_def;
end
$patch$;

-- ── الحسم ──
-- الدمج مع قائم: يُطبَّق الصف على الطالب المختار بدالة الاستيراد نفسها ثم يُعلَّم المحسوم (ذرياً)
create function private.review_apply(p_review public.student_import_review, p_target uuid, p_overrides jsonb, p_action text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_row jsonb := p_review.payload || coalesce(p_overrides, '{}'::jsonb) || jsonb_build_object('force_student_id', p_target);
  v_res jsonb;
  v_one jsonb;
begin
  v_res := private.students_form_run(jsonb_build_array(v_row), true, encode(sha256(convert_to(p_review.id::text, 'UTF8')), 'hex'), 'مراجعة', 1);
  v_one := v_res -> 'rows' -> 0;
  if v_one ->> 'status' = 'error' then
    return jsonb_build_object('ok', false, 'messages', v_one -> 'messages');
  end if;
  update public.student_import_review
     set status = 'resolved', resolved_at = now(), resolved_by = (select auth.uid()),
         resolution = jsonb_build_object('action', p_action, 'student_id', p_target, 'changes', coalesce(v_one -> 'changes', '[]'), 'warnings', coalesce(v_one -> 'warnings', '[]'))
   where id = p_review.id;
  return jsonb_build_object('ok', true, 'student_id', p_target, 'changes', coalesce(v_one -> 'changes', '[]'), 'warnings', coalesce(v_one -> 'warnings', '[]'));
end
$$;

create function private.review_resolve(p_review uuid, p_action text, p_target uuid, p_overrides jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v public.student_import_review;
begin
  if (select auth.uid()) is null or not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_action not in ('link', 'skip') then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('action'))); end if;
  select * into v from public.student_import_review where id = p_review for update;
  if not found then perform private.raise_error('not_found'); end if;
  if v.status <> 'open' then perform private.raise_error('conflict', jsonb_build_object('reason', 'already_resolved')); end if;
  if not private.has_permission('students.manage', v.center_id) and not private.has_permission('users.create_student', v.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.manage'));
  end if;
  if p_action = 'skip' then
    update public.student_import_review set status = 'skipped', resolved_at = now(), resolved_by = (select auth.uid()), resolution = jsonb_build_object('action', 'skip') where id = v.id;
    return jsonb_build_object('ok', true);
  end if;
  if p_target is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('target'))); end if;
  return private.review_apply(v, p_target, p_overrides, 'link');
end
$$;

-- إنشاء طالب جديد بقرار المدير (Auth أُنشئ قبلها في الخادم): profile + students باسم دخول = الهوية، ثم يُطبَّق الصف عليه
create function private.review_create(p_review uuid, p_user uuid, p_username text, p_overrides jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v public.student_import_review;
  v_row jsonb;
  v_student uuid;
  v_out jsonb;
begin
  if (select auth.uid()) is null or not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into v from public.student_import_review where id = p_review for update;
  if not found then perform private.raise_error('not_found'); end if;
  if v.status <> 'open' then perform private.raise_error('conflict', jsonb_build_object('reason', 'already_resolved')); end if;
  if not private.has_permission('users.create_student', v.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'users.create_student'));
  end if;
  if p_username is null or p_username !~ '^[0-9]{9}$|^[0-9]{14}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  v_row := v.payload || coalesce(p_overrides, '{}'::jsonb);
  begin
    insert into public.profiles (id, full_name, account_kind, username, gender, birth_date, must_change_password)
    values (p_user, btrim(v_row ->> 'full_name'), 'student', p_username, nullif(v_row ->> 'gender', ''), nullif(v_row ->> 'birth_date', '')::date, true);
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'username_taken'));
  end;
  insert into public.students (profile_id, home_center_id) values (p_user, v.center_id) returning id into v_student;
  perform audit.log('student_created_from_review', 'students', v_student::text, v.center_id, null, jsonb_build_object('review', v.id));
  v_out := private.review_apply(v, v_student, p_overrides, 'create');
  if not (v_out ->> 'ok')::boolean then
    -- لا يُبقى حساب ناقص: تراجع المعاملة كلها (يحذف الخادم مستخدم Auth)
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'apply_failed', 'messages', v_out -> 'messages'));
  end if;
  return v_out || jsonb_build_object('created', true);
end
$$;

create function public.review_resolve(p_review uuid, p_action text, p_target uuid, p_overrides jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.review_resolve(p_review, p_action, p_target, p_overrides) $$;
create function public.review_create(p_review uuid, p_user uuid, p_username text, p_overrides jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.review_create(p_review, p_user, p_username, p_overrides) $$;

revoke all on function private.review_candidates(uuid, text, date, text), private.queue_student_review(uuid, jsonb, jsonb), private.review_apply(public.student_import_review, uuid, jsonb, text),
  private.review_resolve(uuid, text, uuid, jsonb), private.review_create(uuid, uuid, text, jsonb), public.review_resolve(uuid, text, uuid, jsonb), public.review_create(uuid, uuid, text, jsonb) from public, anon;
grant execute on function private.review_candidates(uuid, text, date, text), private.queue_student_review(uuid, jsonb, jsonb), private.review_apply(public.student_import_review, uuid, jsonb, text),
  private.review_resolve(uuid, text, uuid, jsonb), private.review_create(uuid, uuid, text, jsonb), public.review_resolve(uuid, text, uuid, jsonb), public.review_create(uuid, uuid, text, jsonb) to authenticated;
