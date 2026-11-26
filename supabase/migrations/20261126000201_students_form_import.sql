-- D182 (spec/75): استيراد بيانات الطلاب من ملف نموذج «بيانات الطلاب» (Excel): مطابقة بالاسم المطبَّع + الميلاد + المركز (D118)،
-- إضافة وتحديث وتخطٍّ، ذري كله في معاملة واحدة، وسجل دفعات بما تغيّر. لا حذف أبداً، والفارغ لا يمسح.
-- الحسابات الجديدة تُنشأ قبل التطبيق عبر Admin API (D170: اسم الدخول = رقم الهوية)، فالتطبيق يجدها «قائمة» ويُثريها.

-- ── حقول من النموذج لا مكان لها: لا تُفقد ──
alter table public.student_details
  add column form_program text check (char_length(form_program) <= 60),       -- البرنامج كما كُتب في النموذج (تحفيظ/قراءة عربية/دورة أحكام/أخرى…)
  add column other_courses boolean not null default false,                    -- «أخرى» في الدورات الحاصل عليها (بلا تفصيل)
  add column joined_at date check (joined_at between date '1990-01-01' and date '2100-01-01'); -- تاريخ الالتحاق بالأكاديمية (لا يغيّر بداية التسجيل في الحلقة)

-- ── سجل الدفعات ──
create table public.student_import_batches (
  id uuid primary key default gen_random_uuid(),
  file_name text check (char_length(file_name) <= 200),
  file_sha256 text not null check (file_sha256 ~ '^[0-9a-f]{64}$'),
  total_rows int not null check (total_rows >= 0),
  summary jsonb not null,
  report jsonb not null,
  created_at timestamptz not null default now(),
  created_by uuid
);
create index student_import_batches_created_idx on public.student_import_batches (created_at desc);
create trigger trg_audit after insert or update or delete on public.student_import_batches for each row execute function private.audit_row();
alter table public.student_import_batches enable row level security;
alter table public.student_import_batches force row level security;
create policy student_import_batches_select on public.student_import_batches for select to authenticated
  using (created_by = (select auth.uid()) or private.has_permission('students.manage', null, null));
revoke all on public.student_import_batches from public, anon, authenticated;
grant select on public.student_import_batches to authenticated;

-- ── الدالة: p_apply=false تخطيط بلا أي كتابة، و true تطبيق ذري (الكل أو لا شيء عند أي خطأ غير متوقع) ──
-- p_rows: [{row, source_rows[], center_id, full_name, birth_date, gender, id_enc, id_last4, id_hash, whatsapp, program_code, program_label,
--           delivery_mode, juz, plan_quarters, ahkam[], other_courses, joined_at, teacher_name, warnings[]}]
create function private.students_form_run(p_rows jsonb, p_apply boolean, p_file_sha256 text, p_file_name text, p_total int)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  v_out jsonb := '[]';
  v_n_new int := 0; v_n_upd int := 0; v_n_same int := 0; v_n_err int := 0;
  v_ids uuid[];
  v_student public.students;
  v_prof public.profiles;
  v_det public.student_details;
  v_center uuid;
  v_name text;
  v_birth date;
  v_changes jsonb;
  v_warn jsonb;
  v_status text;
  v_other uuid;
  v_month date;
  v_old_plan int;
  v_new_ahkam text[];
  v_circles uuid[];
  v_circle public.circles;
  v_enr public.enrollments;
  v_place jsonb;
  v_val text;
  v_juz int;
  v_batch uuid;
  v_today date;
  v_start date;
  v_has_changes boolean;
  v_hash_owner uuid;
begin
  if (select auth.uid()) is null or not private.current_user_active() then
    perform private.raise_error('forbidden');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 2000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 2000));
  end if;
  if p_file_sha256 is null or p_file_sha256 !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file_sha256')));
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_changes := '[]'; v_warn := coalesce(to_jsonb(array(select jsonb_array_elements_text(coalesce(r -> 'warnings', '[]'::jsonb)))), '[]');
    v_place := null; v_status := null; v_student := null; v_has_changes := false;
    v_center := nullif(r ->> 'center_id', '')::uuid;
    v_name := btrim(r ->> 'full_name');
    v_birth := nullif(r ->> 'birth_date', '')::date;

    -- ١) المركز والصلاحية
    if v_center is null or not exists (select 1 from public.centers c where c.id = v_center) then
      v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error', 'messages', jsonb_build_array('المركز غير معروف في النظام')));
      v_n_err := v_n_err + 1; continue;
    end if;
    if not private.has_permission('students.manage', v_center) and not private.has_permission('users.create_student', v_center) then
      v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error', 'messages', jsonb_build_array('لا تملك صلاحية إدارة طلاب هذا المركز')));
      v_n_err := v_n_err + 1; continue;
    end if;

    -- ٢) المطابقة (D118): الاسم المطبَّع، والميلاد إن توفر عند الطرفين، داخل المركز
    select array_agg(s.id) into v_ids
      from public.students s join public.profiles p on p.id = s.profile_id
     where s.home_center_id = v_center
       and private.norm_ar_name(p.full_name) = private.norm_ar_name(v_name)
       and (v_birth is null or p.birth_date is null or p.birth_date = v_birth);
    if coalesce(cardinality(v_ids), 0) > 1 then
      v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error',
        'messages', jsonb_build_array('الاسم يطابق أكثر من طالب في المركز (' || cardinality(v_ids) || ') ولا ميلاد يحسم: صحّح يدوياً')));
      v_n_err := v_n_err + 1; continue;
    end if;
    if coalesce(cardinality(v_ids), 0) = 0 then
      -- هل الهوية لطالب آخر؟ (تُعرض رسالة عامة بلا اسم، حفظاً للخصوصية)
      if nullif(r ->> 'id_hash', '') is not null and exists (select 1 from public.profiles p where p.account_kind = 'student' and p.national_id_hash = r ->> 'id_hash') then
        v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error',
          'messages', jsonb_build_array('رقم الهوية مسجَّل لطالب آخر باسم مختلف أو في مركز آخر: لا يُنشأ حساب جديد، راجعه يدوياً')));
        v_n_err := v_n_err + 1; continue;
      end if;
      if not private.has_permission('users.create_student', v_center) then
        v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error', 'messages', jsonb_build_array('لا تملك صلاحية إنشاء طلاب في هذا المركز')));
        v_n_err := v_n_err + 1; continue;
      end if;
      v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'new', 'warnings', v_warn, 'messages', jsonb_build_array('طالب جديد: يُنشأ حسابه ثم تُسجَّل بياناته')));
      v_n_new := v_n_new + 1; continue;
    end if;

    select * into v_student from public.students where id = v_ids[1] for update;
    select * into v_prof from public.profiles where id = v_student.profile_id;
    select * into v_det from public.student_details where student_id = v_student.id;
    if not private.has_student_perm('students.edit', v_student.id) then
      v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error', 'student_id', v_student.id,
        'messages', jsonb_build_array('لا تملك صلاحية تعديل هذا الطالب')));
      v_n_err := v_n_err + 1; continue;
    end if;
    v_today := private.center_today(v_student.home_center_id);

    -- ٣) المقارنة حقلاً حقلاً (الفارغ في الملف لا يمسح)
    -- الميلاد: يُملأ إن كان فارغاً (المطابقة تضمن عدم التعارض)
    if v_birth is not null and v_prof.birth_date is null then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'birth_date', 'before', null, 'after', v_birth));
      if p_apply then update public.profiles set birth_date = v_birth where id = v_prof.id; end if;
    end if;
    -- الجنس: يُملأ إن كان فارغاً، والتعارض يُنبَّه إليه ولا يُكتب
    if nullif(r ->> 'gender', '') is not null then
      if v_prof.gender is null then
        v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'gender', 'before', null, 'after', r ->> 'gender'));
        if p_apply then update public.profiles set gender = r ->> 'gender' where id = v_prof.id; end if;
      elsif v_prof.gender <> r ->> 'gender' then
        v_warn := v_warn || jsonb_build_array('الجنس في الملف يخالف المسجَّل (' || v_prof.gender || ' ← ' || (r ->> 'gender') || '): لم يُغيَّر، راجعه');
      end if;
    end if;
    -- رقم الهوية (مشفَّر؛ يُقارَن ببصمته): تُعرض آخر أربع خانات فقط
    if nullif(r ->> 'id_hash', '') is not null and v_prof.national_id_hash is distinct from (r ->> 'id_hash') then
      select p.id into v_hash_owner from public.profiles p
       where p.account_kind = 'student' and p.national_id_hash = r ->> 'id_hash' and p.id <> v_prof.id;
      if v_hash_owner is not null then
        v_warn := v_warn || jsonb_build_array('رقم الهوية (…' || (r ->> 'id_last4') || ') مسجَّل لطالب آخر: لم يُحفظ');
      elsif not private.national_id_can_write((select auth.uid()), v_prof.id) then
        v_warn := v_warn || jsonb_build_array('لا تملك صلاحية تعديل رقم الهوية: لم يُحفظ');
      else
        v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'national_id', 'before', case when v_prof.national_id_last4 is null then null else '…' || v_prof.national_id_last4 end, 'after', '…' || (r ->> 'id_last4')));
        if p_apply then
          update public.profiles set national_id_enc = convert_to(r ->> 'id_enc', 'UTF8'), national_id_last4 = r ->> 'id_last4', national_id_hash = r ->> 'id_hash' where id = v_prof.id;
        end if;
      end if;
    end if;

    -- حقول student_details
    v_new_ahkam := coalesce(array(select jsonb_array_elements_text(coalesce(r -> 'ahkam', '[]'::jsonb))), '{}');
    if nullif(r ->> 'whatsapp', '') is not null and v_det.whatsapp is distinct from (r ->> 'whatsapp') then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'whatsapp', 'before', right(v_det.whatsapp, 4), 'after', right(r ->> 'whatsapp', 4)));
    end if;
    if nullif(r ->> 'delivery_mode', '') is not null and v_det.delivery_mode is distinct from (r ->> 'delivery_mode') then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'delivery_mode', 'before', v_det.delivery_mode, 'after', r ->> 'delivery_mode'));
    end if;
    if nullif(r ->> 'juz', '') is not null and v_det.memorized_juz is distinct from (r ->> 'juz')::int then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'memorized_juz', 'before', v_det.memorized_juz, 'after', (r ->> 'juz')::int));
    end if;
    if cardinality(v_new_ahkam) > 0 and not (coalesce(v_det.ahkam_courses, '{}') @> v_new_ahkam and v_new_ahkam @> coalesce(v_det.ahkam_courses, '{}')) then
      -- الدمج: الاتحاد بين المسجَّل وما في الملف (لا يُنقص مما سُجّل)
      v_new_ahkam := (select array_agg(distinct x order by x) from unnest(coalesce(v_det.ahkam_courses, '{}') || v_new_ahkam) x);
      if not (coalesce(v_det.ahkam_courses, '{}') @> v_new_ahkam) then
        v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'ahkam_courses', 'before', to_jsonb(coalesce(v_det.ahkam_courses, '{}')), 'after', to_jsonb(v_new_ahkam)));
      else
        v_new_ahkam := coalesce(v_det.ahkam_courses, '{}');
      end if;
    else
      v_new_ahkam := coalesce(v_det.ahkam_courses, '{}');
    end if;
    if coalesce((r ->> 'other_courses')::boolean, false) and not coalesce(v_det.other_courses, false) then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'other_courses', 'before', false, 'after', true));
    end if;
    if nullif(r ->> 'program_label', '') is not null and v_det.form_program is distinct from (r ->> 'program_label') then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'form_program', 'before', v_det.form_program, 'after', r ->> 'program_label'));
    end if;
    if nullif(r ->> 'joined_at', '') is not null and v_det.joined_at is distinct from (r ->> 'joined_at')::date then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'joined_at', 'before', v_det.joined_at, 'after', (r ->> 'joined_at')::date));
    end if;
    if p_apply and exists (select 1 from jsonb_array_elements(v_changes) c where c ->> 'field' in ('whatsapp', 'delivery_mode', 'memorized_juz', 'ahkam_courses', 'other_courses', 'form_program', 'joined_at')) then
      insert into public.student_details as d (student_id, whatsapp, delivery_mode, memorized_juz, ahkam_courses, other_courses, form_program, joined_at)
      values (v_student.id, nullif(r ->> 'whatsapp', ''), nullif(r ->> 'delivery_mode', ''), nullif(r ->> 'juz', '')::int, v_new_ahkam,
              coalesce((r ->> 'other_courses')::boolean, false), nullif(r ->> 'program_label', ''), nullif(r ->> 'joined_at', '')::date)
      on conflict (student_id) do update set
        whatsapp = coalesce(nullif(r ->> 'whatsapp', ''), d.whatsapp),
        delivery_mode = coalesce(nullif(r ->> 'delivery_mode', ''), d.delivery_mode),
        memorized_juz = coalesce(nullif(r ->> 'juz', '')::int, d.memorized_juz),
        ahkam_courses = v_new_ahkam,
        other_courses = d.other_courses or coalesce((r ->> 'other_courses')::boolean, false),
        form_program = coalesce(nullif(r ->> 'program_label', ''), d.form_program),
        joined_at = coalesce(nullif(r ->> 'joined_at', '')::date, d.joined_at);
    end if;

    -- الخطة الشهرية للشهر الجاري
    if nullif(r ->> 'plan_quarters', '') is not null then
      v_month := date_trunc('month', v_today)::date;
      select quarters into v_old_plan from public.student_month_plans where student_id = v_student.id and month = v_month;
      if v_old_plan is distinct from (r ->> 'plan_quarters')::int then
        v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'plan_quarters', 'before', v_old_plan, 'after', (r ->> 'plan_quarters')::int));
        if p_apply then
          perform private.put_month_plan(v_student.id, v_month, (r ->> 'plan_quarters')::int);
          insert into public.student_details as d (student_id, plan_quarters, plan_month) values (v_student.id, (r ->> 'plan_quarters')::int, v_month)
          on conflict (student_id) do update set plan_quarters = excluded.plan_quarters, plan_month = excluded.plan_month;
        end if;
      end if;
    end if;

    -- ٤) الحلقة: بالمحفظ داخل المركز (لا نقل ولا تعطيل؛ الغامض يُنبَّه إليه)
    if nullif(r ->> 'teacher_name', '') is not null then
      select array_agg(distinct c.id) into v_circles
        from public.circles c
        join public.circle_teachers ct on ct.circle_id = c.id and ct.valid_to is null
        join public.profiles tp on tp.id = ct.user_id
       where c.center_id = v_student.home_center_id and c.active
         and private.name_matches(tp.full_name, r ->> 'teacher_name');
      if coalesce(cardinality(v_circles), 0) > 1 and nullif(r ->> 'program_code', '') is not null then
        select array_agg(c.id) into v_circles from public.circles c
         where c.id = any (v_circles) and (r ->> 'program_code') = any (c.programs);
      end if;
      if coalesce(cardinality(v_circles), 0) = 0 then
        v_warn := v_warn || jsonb_build_array('لم يُطابَق المحفظ «' || (r ->> 'teacher_name') || '» بحلقة في المركز: لم يُسجَّل في حلقة');
      elsif cardinality(v_circles) > 1 then
        v_warn := v_warn || jsonb_build_array('المحفظ «' || (r ->> 'teacher_name') || '» له أكثر من حلقة والبرنامج لا يحسم: لم يُسجَّل في حلقة');
      else
        select * into v_circle from public.circles where id = v_circles[1];
        select * into v_enr from public.enrollments where student_id = v_student.id and circle_id = v_circle.id and status = 'active';
        if found then
          v_place := jsonb_build_object('circle', v_circle.name, 'action', 'already');
        elsif exists (select 1 from public.enrollments e2 where e2.student_id = v_student.id and e2.status = 'active') then
          v_warn := v_warn || jsonb_build_array('مسجَّل أصلاً في حلقة أخرى: لم يُنقل إلى «' || v_circle.name || '»');
          v_place := jsonb_build_object('circle', v_circle.name, 'action', 'elsewhere');
        else
          v_start := nullif(r ->> 'joined_at', '')::date;
          if v_start is not null and (v_start > v_today or v_start < v_today - 366 or (v_prof.birth_date is not null and v_start < v_prof.birth_date)) then
            v_start := null;  -- تاريخ التحاق خارج نافذة التسجيل: يبدأ التسجيل اليوم، والتاريخ محفوظ في «تاريخ الالتحاق»
          end if;
          v_place := jsonb_build_object('circle', v_circle.name, 'action', 'enroll');
          v_changes := v_changes || jsonb_build_array(jsonb_build_object('field', 'enrollment', 'before', null, 'after', v_circle.name));
          if p_apply then
            begin
              perform private.enroll_student(v_student.id, v_circle.id, v_start, null,
                case when v_circle.type = 'hifz' and (r ->> 'program_code') = any (v_circle.programs) then r ->> 'program_code' end);
            exception when others then
              v_warn := v_warn || jsonb_build_array('تعذّر التسجيل في «' || v_circle.name || '»: ' || sqlerrm);
              v_place := jsonb_build_object('circle', v_circle.name, 'action', 'failed');
              v_changes := (select coalesce(jsonb_agg(c), '[]') from jsonb_array_elements(v_changes) c where c ->> 'field' <> 'enrollment');
            end;
          end if;
        end if;
      end if;
    end if;

    v_has_changes := jsonb_array_length(v_changes) > 0;
    v_status := case when v_has_changes then 'updated' else 'unchanged' end;
    if v_has_changes then v_n_upd := v_n_upd + 1; else v_n_same := v_n_same + 1; end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', v_status, 'student_id', v_student.id, 'changes', v_changes,
      'warnings', v_warn, 'placement', v_place));
  end loop;

  if p_apply then
    insert into public.student_import_batches (file_name, file_sha256, total_rows, summary, report, created_by)
    values (left(p_file_name, 200), p_file_sha256, coalesce(p_total, jsonb_array_length(p_rows)),
            jsonb_build_object('new', v_n_new, 'updated', v_n_upd, 'unchanged', v_n_same, 'error', v_n_err), v_out, (select auth.uid()))
    returning id into v_batch;
    perform audit.log('students_form_import', 'student_import_batches', v_batch::text, null, null,
                      jsonb_build_object('new', v_n_new, 'updated', v_n_upd, 'unchanged', v_n_same, 'error', v_n_err));
  end if;
  return jsonb_build_object('rows', v_out, 'batch_id', v_batch,
    'summary', jsonb_build_object('new', v_n_new, 'updated', v_n_upd, 'unchanged', v_n_same, 'error', v_n_err));
end
$$;

create function public.students_form_run(p_rows jsonb, p_apply boolean, p_file_sha256 text, p_file_name text, p_total int)
returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.students_form_run(p_rows, p_apply, p_file_sha256, p_file_name, p_total) $$;
revoke all on function private.students_form_run(jsonb, boolean, text, text, int), public.students_form_run(jsonb, boolean, text, text, int) from public, anon;
grant execute on function private.students_form_run(jsonb, boolean, text, text, int), public.students_form_run(jsonb, boolean, text, text, int) to authenticated;

-- ── الحقول الجديدة في قراءة بيانات الطالب (يُستبدل السطر وحده من التعريف الحالي، ويُتحقق من وجوده) ──
do $patch$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('private.get_student_details(uuid)'::regprocedure);
  if position('''plan_kind'', private.student_plan_kind(p_student),' in v_def) = 0 then
    raise exception 'get_student_details: موضع التعديل غير موجود';
  end if;
  v_def := replace(v_def, '''plan_kind'', private.student_plan_kind(p_student),',
    '''form_program'', d.form_program, ''other_courses'', coalesce(d.other_courses, false), ''joined_at'', d.joined_at, ''plan_kind'', private.student_plan_kind(p_student),');
  execute v_def;
end
$patch$;
