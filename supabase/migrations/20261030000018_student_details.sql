-- بيانات الطالب الإضافية (D70) من نموذج «بيانات الطلاب»: الهوية، المنهج، طريقة الشرح، الأجزاء المحفوظة، الواتساب،
-- الخطة الشهرية الحالية (عدد الصفحات والشهر)، ودورات الأحكام الحاصل عليها. أما اسم الطالب وتاريخ ميلاده ونوعه فتبقى في profiles.
-- المحفظ والمركز والحلقة تُشتق من تسجيل الطالب في الحلقات (لا تُخزَّن هنا).

create table public.student_details (
  student_id uuid primary key references public.students (id),
  national_id text check (char_length(national_id) <= 30),
  curriculum text check (curriculum in ('reading_arabic', 'tajweed_improvement', 'memorization', 'consolidation')),
  delivery_mode text check (delivery_mode in ('in_person', 'online')),
  memorized_juz smallint check (memorized_juz between 0 and 30),
  whatsapp text check (whatsapp ~ '^\+[1-9][0-9]{6,14}$'),
  plan_quarters int check (plan_quarters between 0 and 2400),
  plan_month date,
  ahkam_courses text[] not null default '{}',
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1
);
create trigger trg_stamp before insert or update on public.student_details for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.student_details for each row execute function private.audit_row();
alter table public.student_details enable row level security;
alter table public.student_details force row level security;
revoke all on public.student_details from anon, authenticated;

-- القراءة: لمن يقرأ الطالب؛ والهوية والواتساب كاملة لمن يملك students.read_pii وإلا مقنَّعة/مخفية
create function private.get_student_details(p_student uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.student_details;
  pr public.profiles;
  s public.students;
  v_pii boolean;
begin
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('students.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.read'));
  end if;
  v_pii := private.has_student_perm('students.read_pii', p_student);
  select * into pr from public.profiles where id = s.profile_id;
  select * into d from public.student_details where student_id = p_student;
  return jsonb_build_object(
    'full_name', pr.full_name, 'gender', pr.gender,
    'birth_date', case when v_pii then pr.birth_date else null end,
    'national_id', case when d.national_id is null then null when v_pii then d.national_id else repeat('*', greatest(char_length(d.national_id) - 4, 0)) || right(d.national_id, 4) end,
    'whatsapp', case when v_pii then d.whatsapp else null end,
    'pii', v_pii,
    'curriculum', d.curriculum, 'delivery_mode', d.delivery_mode, 'memorized_juz', d.memorized_juz,
    'plan_quarters', d.plan_quarters, 'plan_month', d.plan_month, 'ahkam_courses', coalesce(d.ahkam_courses, '{}'));
end
$$;

-- التعديل: students.manage في مركز الطالب. يستبدل الحقول المرسلة كلها (القيمة الفارغة تمسح الحقل الاختياري).
create function private.set_student_details(
  p_student uuid, p_full_name text, p_birth_date date, p_gender text, p_national_id text, p_curriculum text,
  p_delivery_mode text, p_memorized_juz int, p_whatsapp text, p_plan_quarters int, p_plan_month date, p_ahkam text[]
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  d public.student_details;
  pr public.profiles;
  v_id text := nullif(btrim(p_national_id), '');
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_birth date := p_birth_date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('students.manage', s.home_center_id);
  -- من لا يرى الحقول الشخصية (students.read_pii) لا يمسحها بإرسال قيمة فارغة: تبقى كما هي
  if not private.has_student_perm('students.read_pii', p_student) then
    select * into d from public.student_details where student_id = p_student;
    select * into pr from public.profiles where id = s.profile_id;
    if p_national_id is null then v_id := d.national_id; end if;
    if p_whatsapp is null then v_wa := d.whatsapp; end if;
    if p_birth_date is null then v_birth := pr.birth_date; end if;
  end if;
  if p_full_name is null or char_length(btrim(p_full_name)) < 2 or p_gender not in ('m', 'f')
     or (p_ahkam is not null and not p_ahkam <@ array['arabic_reading', 'qualifying', 'advanced', 'sanad_qualification', 'sanad', 'qiraat']) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'gender', 'ahkam_courses')));
  end if;
  begin
    update public.profiles set full_name = btrim(p_full_name), birth_date = v_birth, gender = p_gender,
      national_id_last4 = case when v_id is null then null else right(regexp_replace(v_id, '[^0-9A-Za-z]', '', 'g'), 4) end
    where id = s.profile_id;
    insert into public.student_details (student_id, national_id, curriculum, delivery_mode, memorized_juz, whatsapp, plan_quarters, plan_month, ahkam_courses)
    values (p_student, v_id, nullif(p_curriculum, ''), nullif(p_delivery_mode, ''), p_memorized_juz, v_wa, p_plan_quarters,
            case when p_plan_month is null then null else date_trunc('month', p_plan_month)::date end, coalesce(p_ahkam, '{}'))
    on conflict (student_id) do update set national_id = excluded.national_id, curriculum = excluded.curriculum, delivery_mode = excluded.delivery_mode,
      memorized_juz = excluded.memorized_juz, whatsapp = excluded.whatsapp, plan_quarters = excluded.plan_quarters, plan_month = excluded.plan_month,
      ahkam_courses = excluded.ahkam_courses;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('curriculum', 'delivery_mode', 'memorized_juz', 'whatsapp', 'plan', 'national_id', 'birth_date')));
  end;
  return private.get_student_details(p_student);
end
$$;
revoke all on function private.get_student_details(uuid), private.set_student_details(uuid, text, date, text, text, text, text, int, text, int, date, text[]) from public, anon;
grant execute on function private.get_student_details(uuid), private.set_student_details(uuid, text, date, text, text, text, text, int, text, int, date, text[]) to authenticated;

create function public.get_student_details(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_student_details(p_student) $$;
create function public.set_student_details(
  p_student uuid, p_full_name text, p_birth_date date, p_gender text, p_national_id text, p_curriculum text,
  p_delivery_mode text, p_memorized_juz int, p_whatsapp text, p_plan_quarters int, p_plan_month date, p_ahkam text[]
) returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.set_student_details(p_student, p_full_name, p_birth_date, p_gender, p_national_id, p_curriculum, p_delivery_mode, p_memorized_juz, p_whatsapp, p_plan_quarters, p_plan_month, p_ahkam) $$;
revoke all on function public.get_student_details(uuid), public.set_student_details(uuid, text, date, text, text, text, text, int, text, int, date, text[]) from public, anon;
grant execute on function public.get_student_details(uuid), public.set_student_details(uuid, text, date, text, text, text, text, int, text, int, date, text[]) to authenticated;
