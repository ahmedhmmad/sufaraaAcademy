-- D231 الصيغة (ب) (spec/93 §0، قرارات المالك 2026-11-30 الجلسة الثانية): تعدّل 20261201000101_rakeeza_sync.
-- • قاعدة التعارض (§2): الحقل يُحدَّث من الركيزة إن لم يُعدَّل في سفراء منذ آخر تطبيق، وإلا تعارض في private.rakeeza_conflicts
--   يحسمه من يملك settings.rakeeza. آخر قيمة مطبَّقة في rakeeza_links.data -> 'applied'. أول تطبيق: الفارغ يُملأ والمختلف تعارض.
-- • رقم الهوية يُحدَّث بقاعدة التعارض بعد فحص التفرد، واسم الدخول (D170) لا يتغيّر؛ وهوية طالب آخر ← تعارض.
-- • «قراءة عربية»: الدورة المطابقة تُربط وتُسمّى «قراءة عربية - <الشعبة>»، وبلا مطابقة ← دورة جديدة بلا معلم.
-- • الحضور: سجل الركيزة اليومي يُكتب في دورة الشعبة وفي حلقة التحفيظ النشطة للطالب يومها، بقاعدة التعارض.
-- • المحفّظ واسم حلقة التحفيظ بقاعدة التعارض.
-- • الجدولة يومي/أسبوعي/شهري (المؤقّت كل ساعة، والبدء إن حان الموعد)، و«مزامنة كاملة».
-- • صلاحية sync.rakeeza («مزامنة الآن» والتقرير) منفصلة عن settings.rakeeza (الإعداد والربط والتعارضات).
-- • إشعار لمن يملك settings.rakeeza عند فشل التشغيل أو تعارض جديد أو زيادة المراجعات.

-- ── الجداول ──
alter table private.rakeeza_settings
  add column schedule_freq text not null default 'daily' check (schedule_freq in ('daily', 'weekly', 'monthly')),
  add column schedule_hour smallint not null default 21 check (schedule_hour between 0 and 23),
  add column schedule_dow smallint not null default 4 check (schedule_dow between 0 and 6),   -- 0 الأحد … 6 السبت (للأسبوعي)
  add column schedule_dom smallint not null default 1 check (schedule_dom between 1 and 28),  -- يوم الشهر (للشهري)
  add column last_scheduled_at timestamptz;

alter table private.rakeeza_links drop constraint rakeeza_links_kind_check;
alter table private.rakeeza_links add constraint rakeeza_links_kind_check
  check (kind in ('teacher', 'section', 'student', 'enrollment', 'attendance', 'attendance_hifz'));

alter table private.rakeeza_runs add column full_sync boolean not null default false;

-- التعارضات: kind/rakeeza_id هما سجل الربط الذي يحمل applied، وfield مفتاحه فيه. target ما يلزم للكتابة عند «اعتمد الركيزة»
create table private.rakeeza_conflicts (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('student', 'section', 'attendance', 'attendance_hifz')),
  rakeeza_id uuid not null,
  sufraa_id uuid not null,
  field text not null check (char_length(field) between 2 and 40),
  subject text not null default '',
  local_value jsonb,
  remote_value jsonb,
  target jsonb not null default '{}' check (jsonb_typeof(target) = 'object'),
  reason text,
  status text not null default 'open' check (status in ('open', 'kept_local', 'took_remote')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_by uuid references public.profiles (id),
  resolved_at timestamptz,
  check ((status = 'open') = (resolved_at is null))
);
create unique index rakeeza_conflicts_open_uidx on private.rakeeza_conflicts (kind, rakeeza_id, field) where status = 'open';
create index rakeeza_conflicts_created_idx on private.rakeeza_conflicts (created_at desc);
revoke all on private.rakeeza_conflicts from public, anon, authenticated;

-- ── قاعدة التعارض ──
-- ترجع: apply (اكتب القادمة)، same (متطابقتان)، keep (لم تتغيّر عندهم أو فارغة: لا شيء)، conflict (سُجِّل تعارض)
create function private.rakeeza_decide(p_kind text, p_rid uuid, p_sid uuid, p_field text, p_subject text,
                                       p_local jsonb, p_remote jsonb, p_applied jsonb, p_target jsonb default '{}', p_reason text default null)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_local jsonb := case when p_local = 'null'::jsonb then null else p_local end;
  v_applied jsonb := case when p_applied = 'null'::jsonb then null else p_applied end;
begin
  if p_remote is null or p_remote = 'null'::jsonb then return 'keep'; end if;
  if v_local is not distinct from p_remote then
    delete from private.rakeeza_conflicts where kind = p_kind and rakeeza_id = p_rid and field = p_field and status = 'open';
    return 'same';
  end if;
  if v_applied is not null and v_applied = p_remote then
    delete from private.rakeeza_conflicts where kind = p_kind and rakeeza_id = p_rid and field = p_field and status = 'open';
    return 'keep';
  end if;
  if p_reason is null and (v_local is null or v_local = v_applied) then
    delete from private.rakeeza_conflicts where kind = p_kind and rakeeza_id = p_rid and field = p_field and status = 'open';
    return 'apply';
  end if;
  insert into private.rakeeza_conflicts (kind, rakeeza_id, sufraa_id, field, subject, local_value, remote_value, target, reason)
  values (p_kind, p_rid, p_sid, p_field, left(coalesce(p_subject, ''), 300), v_local, p_remote, coalesce(p_target, '{}'), p_reason)
  on conflict (kind, rakeeza_id, field) where status = 'open'
  do update set sufraa_id = excluded.sufraa_id, subject = excluded.subject, local_value = excluded.local_value, remote_value = excluded.remote_value,
                target = excluded.target, reason = excluded.reason, updated_at = now();
  return 'conflict';
end
$$;

-- كتابة حقل طالب (من التطبيق أو من «اعتمد الركيزة»). الهوية: بصمة ومشفَّر وآخر 4، واسم الدخول لا يتغيّر
create function private.rakeeza_write_student_field(p_student uuid, p_field text, p_value jsonb, p_target jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_profile uuid := (select s.profile_id from public.students s where s.id = p_student);
begin
  case p_field
    when 'full_name' then update public.profiles set full_name = p_value #>> '{}' where id = v_profile;
    when 'birth_date' then update public.profiles set birth_date = (p_value #>> '{}')::date where id = v_profile;
    when 'gender' then update public.profiles set gender = p_value #>> '{}' where id = v_profile;
    when 'national_id' then
      if exists (select 1 from public.profiles x where x.national_id_hash = p_value #>> '{}' and x.id <> v_profile) then
        perform private.raise_error('conflict', jsonb_build_object('reason', 'rakeeza_national_id_taken'));
      end if;
      update public.profiles set national_id_hash = p_value #>> '{}', national_id_enc = convert_to(p_target ->> 'id_enc', 'UTF8'),
        national_id_last4 = p_target ->> 'id_last4'
       where id = v_profile;
    when 'whatsapp' then
      insert into public.student_details (student_id, whatsapp) values (p_student, p_value #>> '{}')
      on conflict (student_id) do update set whatsapp = excluded.whatsapp;
    when 'guardian_phone' then
      insert into public.student_details (student_id, guardian_phone) values (p_student, p_value #>> '{}')
      on conflict (student_id) do update set guardian_phone = excluded.guardian_phone;
    else perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('field')));
  end case;
end
$$;

-- كتابة يوم حضور في حلقة (قيمة الركيزة {status, note} أو "deleted")
create function private.rakeeza_write_attendance(p_student uuid, p_circle uuid, p_date date, p_value jsonb, p_actor uuid) returns text
language plpgsql security definer set search_path = '' as $$
begin
  if p_value = '"deleted"'::jsonb then
    delete from public.student_attendance where student_id = p_student and circle_id = p_circle and work_date = p_date;
    return case when found then 'deleted' else 'none' end;
  end if;
  insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, note, entered_by)
  values (p_student, p_circle, (select c.center_id from public.circles c where c.id = p_circle), p_date, p_value ->> 'status', p_value ->> 'note', p_actor)
  on conflict (student_id, circle_id, work_date) do update set status = excluded.status, note = excluded.note, entered_by = excluded.entered_by, entered_at = now();
  return 'written';
end
$$;

-- ── الطالب: البيانات بقاعدة التعارض، والتسجيلات كما في (أ) ──
create or replace function private.rakeeza_apply_student(p_student uuid, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.students;
  pr public.profiles;
  sd public.student_details;
  e jsonb;
  v_sec private.rakeeza_links;
  v_el private.rakeeza_links;
  v_enr public.enrollments;
  v_circle uuid;
  v_active_circles uuid[] := '{}';
  v_warn jsonb := '[]';
  v_rid uuid := (p_item ->> 'id')::uuid;
  v_applied jsonb;
  v_name text := btrim(coalesce(p_item ->> 'full_name', ''));
  v_hash text := nullif(p_item ->> 'id_hash', '');
  v_deleted boolean := coalesce((p_item ->> 'deleted')::boolean, false);
  v_expelled boolean := false;
  v_start date;
  v_end date;
  f record;
  v_dec text;
  n_enrolled int := 0; n_ended int := 0; n_profile int := 0; n_conflicts int := 0;
begin
  select * into s from public.students where id = p_student for update;
  select * into pr from public.profiles where id = s.profile_id for update;
  select * into sd from public.student_details where student_id = p_student;
  v_applied := coalesce((select l.data -> 'applied' from private.rakeeza_links l where l.kind = 'student' and l.rakeeza_id = v_rid), '{}');

  -- البيانات الشخصية: حقلاً حقلاً بقاعدة التعارض (المحذوف عندهم لا يغيّر بياناتنا)
  if not v_deleted then
    for f in
      select * from (values
        ('full_name', to_jsonb(pr.full_name), case when char_length(v_name) between 2 and 120 then to_jsonb(v_name) end),
        ('birth_date', to_jsonb(pr.birth_date::text), to_jsonb(nullif(p_item ->> 'birth_date', ''))),
        ('gender', to_jsonb(pr.gender), to_jsonb(case p_item ->> 'gender' when 'male' then 'm' when 'female' then 'f' end)),
        ('whatsapp', to_jsonb(sd.whatsapp), to_jsonb(private.rakeeza_e164(p_item ->> 'phone'))),
        ('guardian_phone', to_jsonb(sd.guardian_phone), to_jsonb(private.rakeeza_e164(p_item ->> 'guardian_phone'))),
        ('national_id', to_jsonb(pr.national_id_hash), to_jsonb(v_hash))
      ) as t(field, loc, rem)
    loop
      v_dec := private.rakeeza_decide('student', v_rid, p_student, f.field, pr.full_name, f.loc, f.rem, v_applied -> f.field,
                 case when f.field = 'national_id' then jsonb_build_object('id_enc', p_item ->> 'id_enc', 'id_last4', p_item ->> 'id_last4',
                                                                           'local_last4', pr.national_id_last4) else '{}' end,
                 -- هوية مسجَّلة لطالب آخر: تعارض للمراجعة لا تطبيق
                 case when f.field = 'national_id' and v_hash is not null
                           and exists (select 1 from public.profiles x where x.national_id_hash = v_hash and x.id <> pr.id)
                      then 'رقم الهوية مسجَّل لطالب آخر في سفراء' end);
      if v_dec = 'apply' then
        perform private.rakeeza_write_student_field(p_student, f.field, f.rem,
          jsonb_build_object('id_enc', p_item ->> 'id_enc', 'id_last4', p_item ->> 'id_last4'));
        n_profile := 1;
      elsif v_dec = 'conflict' then
        n_conflicts := n_conflicts + 1;
      end if;
      if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object(f.field, f.rem); end if;
    end loop;
    update private.rakeeza_links set data = jsonb_set(data, '{applied}', v_applied, true) where kind = 'student' and rakeeza_id = v_rid;
  end if;

  -- الحلقات التي يبقى فيها الطالب نشطاً حسب الركيزة
  if not v_deleted then
    select coalesce(array_agg(distinct x.sufraa_id), '{}') into v_active_circles
      from jsonb_array_elements(coalesce(p_item -> 'enrollments', '[]')) en
      join private.rakeeza_links x on x.kind = 'section' and x.rakeeza_id = (en ->> 'section_id')::uuid and x.status = 'linked'
     where en ->> 'status' = 'active';
  end if;

  for e in select * from jsonb_array_elements(coalesce(p_item -> 'enrollments', '[]')) loop
    v_sec := null;
    select * into v_sec from private.rakeeza_links where kind = 'section' and rakeeza_id = (e ->> 'section_id')::uuid;
    v_circle := case when found and v_sec.status = 'linked' then v_sec.sufraa_id end;
    v_start := least(coalesce((e ->> 'enrolled_at')::timestamptz::date, current_date), current_date);
    v_end := least(coalesce((e ->> 'ended_at')::timestamptz::date, current_date), current_date);
    v_enr := null;
    select * into v_el from private.rakeeza_links where kind = 'enrollment' and rakeeza_id = (e ->> 'id')::uuid;
    if found and v_el.sufraa_id is not null then
      select * into v_enr from public.enrollments where id = v_el.sufraa_id for update;
    end if;
    if e ->> 'status' = 'expelled' then v_expelled := true; end if;

    if e ->> 'status' = 'active' and not v_deleted then
      if v_circle is null then
        v_warn := v_warn || jsonb_build_array('شعبة غير مربوطة: ' || coalesce(v_sec.data ->> 'name', e ->> 'section_id'));
        continue;
      end if;
      if v_enr.id is not null and v_enr.status = 'active' and v_enr.circle_id <> v_circle and not (v_enr.circle_id = any (v_active_circles)) then
        update public.enrollments set status = 'ended', end_date = greatest(start_date, current_date) where id = v_enr.id;
        v_enr := null;
      end if;
      if v_enr.id is null or v_enr.status <> 'active' or v_enr.circle_id <> v_circle then
        select * into v_enr from public.enrollments where student_id = p_student and circle_id = v_circle and status = 'active';
        if not found then
          if s.status <> 'active' then
            update public.students set status = 'active', left_at = null where id = p_student returning * into s;
          end if;
          insert into public.enrollments (student_id, circle_id, start_date, status) values (p_student, v_circle, v_start, 'active') returning * into v_enr;
          n_enrolled := n_enrolled + 1;
        end if;
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status) values ('enrollment', (e ->> 'id')::uuid, v_enr.id, 'linked')
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', updated_at = now();
      end if;
    else
      if v_enr.id is null and v_circle is not null and not (v_circle = any (v_active_circles)) then
        select * into v_enr from public.enrollments where student_id = p_student and circle_id = v_circle and status = 'active';
      end if;
      if v_enr.id is not null and v_enr.status = 'active' and not (v_enr.circle_id = any (v_active_circles)) then
        update public.enrollments set status = case when e ->> 'status' = 'transferred' then 'transferred' else 'ended' end,
          end_date = greatest(start_date, v_end)
         where id = v_enr.id;
        n_ended := n_ended + 1;
      end if;
      if v_enr.id is not null then
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status) values ('enrollment', (e ->> 'id')::uuid, v_enr.id, 'linked')
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', updated_at = now();
      end if;
    end if;
  end loop;

  if cardinality(v_active_circles) = 0 and s.status = 'active'
     and not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = 'active') then
    update public.students set status = case when v_expelled and not v_deleted then 'expelled' else 'left' end, left_at = current_date
     where id = p_student;
  end if;

  return jsonb_build_object('enrolled', n_enrolled, 'ended', n_ended, 'profile', n_profile, 'conflicts', n_conflicts, 'warnings', v_warn);
end
$$;

-- admin_rakeeza_students: كما في (أ) مع عدّ التعارضات
create or replace function private.admin_rakeeza_students(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  it jsonb;
  l private.rakeeza_links;
  v_rid uuid;
  v_sid uuid;
  v_ids uuid[];
  v_hash text;
  v_user text;
  v_cands jsonb;
  v_res jsonb;
  v_reason text;
  v_create jsonb := '[]';
  v_errors jsonb := '[]';
  v_warn jsonb := '[]';
  n_seen int := 0; n_linked int := 0; n_auto int := 0; n_review int := 0; n_skip int := 0; n_enr int := 0; n_end int := 0; n_upd int := 0; n_conf int := 0;
  n_deleted int := 0; n_merged int := 0;
  v_prev_applied jsonb;
begin
  perform private.rakeeza_as(p_actor);
  drop table if exists pg_temp.sf_names;
  create temp table sf_names on commit drop as
    select x.*, cardinality(x.tk) as ntok, x.tk[1] as first_tok, x.tk[cardinality(x.tk)] as last_tok, replace(x.nm, ' ', '') as sq from (
      select s.id, s.home_center_id as center, private.norm_ar_name(p.full_name) as nm, p.birth_date as birth, p.full_name,
             regexp_split_to_array(private.norm_ar_name(p.full_name), ' ') as tk
        from public.students s join public.profiles p on p.id = s.profile_id) x;
  create index on pg_temp.sf_names (center);
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    n_seen := n_seen + 1;
    v_rid := (it ->> 'id')::uuid;
    v_hash := nullif(it ->> 'id_hash', '');
    v_user := nullif(it ->> 'username', '');
    v_sid := null;
    select * into l from private.rakeeza_links where kind = 'student' and rakeeza_id = v_rid for update;
    if found and l.status = 'linked' then
      v_sid := l.sufraa_id;
    elsif found and l.status = 'skipped' then
      n_skip := n_skip + 1;
      continue;
    elsif found and l.status = 'create' then
      if v_user is not null and not exists (select 1 from public.profiles p where p.username = v_user) and not coalesce((it ->> 'deleted')::boolean, false) then
        v_create := v_create || jsonb_build_array(jsonb_build_object('rakeeza_id', v_rid, 'username', v_user));
      else
        update private.rakeeza_links set status = 'review', data = private.rakeeza_student_display(it) || jsonb_build_object('candidates', '[]'::jsonb,
          'reason', case when v_user is null then 'لا رقم هوية صالحاً (9 أو 14 رقماً) لاسم الدخول' else 'رقم الهوية اسم دخول لحساب آخر' end), updated_at = now()
         where kind = 'student' and rakeeza_id = v_rid;
        n_review := n_review + 1;
      end if;
      continue;
    else
      if coalesce((it ->> 'deleted')::boolean, false) then continue; end if;
      if v_hash is not null then
        select array_agg(st.id) into v_ids from public.students st join public.profiles p on p.id = st.profile_id where p.national_id_hash = v_hash;
        if coalesce(cardinality(v_ids), 0) = 1
           and not exists (select 1 from private.rakeeza_links x where x.kind = 'student' and x.sufraa_id = v_ids[1] and x.status = 'linked'
                             and not coalesce((x.data ->> 'deleted')::boolean, false)) then
          v_sid := v_ids[1];
          -- المحذوف أو المدموج عندهم بالهوية نفسها يسلّم ربطه: آخر ما طُبِّق منه يبقى أساساً للتعارض، وتعارضاته المفتوحة تُغلق (تُقيَّم بالسجل الباقي)
          v_prev_applied := (select x.data -> 'applied' from private.rakeeza_links x
                              where x.kind = 'student' and x.sufraa_id = v_sid and x.status = 'linked' and x.rakeeza_id <> v_rid
                              order by x.updated_at desc limit 1);
          delete from private.rakeeza_conflicts c where c.kind = 'student' and c.sufraa_id = v_sid and c.status = 'open' and c.rakeeza_id <> v_rid;
          update private.rakeeza_links set status = 'skipped', sufraa_id = null, updated_at = now()
           where kind = 'student' and sufraa_id = v_sid and status = 'linked' and rakeeza_id <> v_rid;
          insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
          values ('student', v_rid, v_sid, 'linked', jsonb_build_object('auto', 'national_id')
                                                     || case when v_prev_applied is not null then jsonb_build_object('applied', v_prev_applied) else '{}' end)
          on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
          n_auto := n_auto + 1;
        end if;
      end if;
      if v_sid is null then
        v_cands := private.review_candidates(v_center, it ->> 'full_name', nullif(it ->> 'birth_date', '')::date, v_hash);
        v_cands := v_cands || coalesce((
          select jsonb_agg(jsonb_build_object('student_id', st.id, 'full_name', p.full_name, 'birth_date', p.birth_date, 'center_name', ce.name,
                   'center_id', st.home_center_id, 'same_center', st.home_center_id = v_center, 'match', 'phone', 'rank', 5))
            from public.student_details sd join public.students st on st.id = sd.student_id
            join public.profiles p on p.id = st.profile_id join public.centers ce on ce.id = st.home_center_id
           where ((private.rakeeza_e164(it ->> 'phone') is not null and sd.whatsapp = private.rakeeza_e164(it ->> 'phone'))
               or (private.rakeeza_e164(it ->> 'guardian_phone') is not null and sd.guardian_phone = private.rakeeza_e164(it ->> 'guardian_phone')))
             and not (v_cands @> jsonb_build_array(jsonb_build_object('student_id', st.id)))), '[]'::jsonb);
        v_reason := case
          when jsonb_array_length(v_cands) > 0 then 'يشبه طالباً قائماً بالاسم أو الجوال: اربطه أو أنشئه جديداً'
          when v_user is null then 'لا رقم هوية صالحاً (9 أو 14 رقماً) لاسم الدخول: اربطه بطالب قائم أو تخطَّه'
          when exists (select 1 from public.profiles p where p.username = v_user) then 'رقم الهوية اسم دخول لحساب آخر'
          when v_hash is not null and coalesce(cardinality(v_ids), 0) > 1 then 'رقم الهوية لأكثر من طالب'
          when v_hash is not null and coalesce(cardinality(v_ids), 0) = 1 then 'طالب الهوية نفسها مربوط بسجل آخر في الركيزة (مكرر؟)'
          end;
        if v_reason is not null then
          insert into private.rakeeza_links (kind, rakeeza_id, status, data)
          values ('student', v_rid, 'review', private.rakeeza_student_display(it) || jsonb_build_object('candidates', v_cands, 'reason', v_reason))
          on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
          n_review := n_review + 1;
        else
          v_create := v_create || jsonb_build_array(jsonb_build_object('rakeeza_id', v_rid, 'username', v_user));
        end if;
        continue;
      end if;
    end if;

    begin
      v_res := private.rakeeza_apply_student(v_sid, it);
      update private.rakeeza_links set data = (data - 'candidates' - 'reason') || jsonb_build_object('full_name', it ->> 'full_name',
               'guardian_name', it ->> 'guardian_name', 'guardian_relation', it -> 'extra' ->> 'guardian_relation',
               'deleted', coalesce((it ->> 'deleted')::boolean, false), 'merged_into', it ->> 'merged_into'), updated_at = now()
       where kind = 'student' and rakeeza_id = v_rid;
      n_linked := n_linked + 1;
      n_enr := n_enr + (v_res ->> 'enrolled')::int;
      n_end := n_end + (v_res ->> 'ended')::int;
      n_upd := n_upd + (v_res ->> 'profile')::int;
      n_conf := n_conf + (v_res ->> 'conflicts')::int;
      if coalesce((it ->> 'deleted')::boolean, false) then
        if it ->> 'delete_reason' = 'merged' then n_merged := n_merged + 1; else n_deleted := n_deleted + 1; end if;
      end if;
      if jsonb_array_length(v_res -> 'warnings') > 0 then
        v_warn := v_warn || jsonb_build_array(jsonb_build_object('name', it ->> 'full_name', 'messages', v_res -> 'warnings'));
      end if;
    exception when others then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object('name', it ->> 'full_name', 'message', sqlerrm, 'detail', nullif(sqlstate, '')));
    end;
  end loop;
  return jsonb_build_object('counts', jsonb_build_object('students', n_seen, 'students_linked', n_linked, 'students_auto', n_auto,
            'students_review', n_review, 'students_skipped', n_skip, 'students_updated', n_upd, 'enrolled', n_enr, 'ended', n_end,
            'students_deleted', n_deleted, 'students_merged', n_merged, 'conflicts', n_conf),
         'create', v_create, 'errors', v_errors, 'warnings', v_warn);
end
$$;

-- ── الشعب ──
create or replace function private.admin_rakeeza_programs(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  v_c02 uuid := (select pr.id from public.programs pr where pr.code = 'C02');
  prog jsonb;
  sec jsonb;
  l private.rakeeza_links;
  v_found boolean;
  v_kind text;
  v_active boolean;
  v_data jsonb;
  v_applied jsonb;
  v_circle uuid;
  v_ids uuid[];
  v_name text;
  v_local_name text;
  v_teacher uuid;
  v_cur_teacher uuid;
  v_dec text;
  v_rid uuid;
  n_hifz_new int := 0; n_hifz_upd int := 0; n_course_auto int := 0; n_course_review int := 0; n_course_new int := 0; n_teach int := 0;
  n_sections int := 0; n_renamed int := 0; n_conf int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for prog in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    v_kind := prog ->> 'kind';
    for sec in select * from jsonb_array_elements(coalesce(prog -> 'sections', '[]')) loop
      n_sections := n_sections + 1;
      v_rid := (sec ->> 'id')::uuid;
      v_active := coalesce((sec ->> 'active')::boolean, false) and not coalesce((sec ->> 'deleted')::boolean, false)
                  and not coalesce((prog ->> 'deleted')::boolean, false);
      v_data := jsonb_build_object('program_kind', v_kind, 'program_id', prog ->> 'id', 'program_name', prog ->> 'name', 'name', sec ->> 'name',
                                   'active', v_active, 'teacher_id', sec ->> 'teacher_id', 'days', sec -> 'days');
      select * into l from private.rakeeza_links where kind = 'section' and rakeeza_id = v_rid for update;
      v_found := found;
      v_applied := coalesce(case when v_found then l.data -> 'applied' end, '{}');

      if v_kind = 'hifz_circle' then
        v_name := left('تحفيظ - ' || btrim(sec ->> 'name'), 120);
        if not v_found or l.sufraa_id is null then
          if not v_active then
            insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'skipped', v_data)
            on conflict (kind, rakeeza_id) do update set data = excluded.data, updated_at = now();
            continue;
          end if;
          insert into public.circles (center_id, name, type, gender, delivery_mode) values (v_center, v_name, 'hifz', 'mixed', 'in_person')
          returning id into v_circle;
          v_applied := jsonb_build_object('name', v_name);
          insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('applied', v_applied))
          on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
          n_hifz_new := n_hifz_new + 1;
        else
          v_circle := l.sufraa_id;
          update public.circles set active = v_active where id = v_circle and active is distinct from v_active;
          if found then n_hifz_upd := n_hifz_upd + 1; end if;
          select c.name into v_local_name from public.circles c where c.id = v_circle;
          v_dec := private.rakeeza_decide('section', v_rid, v_circle, 'name', v_local_name, to_jsonb(v_local_name), to_jsonb(v_name), v_applied -> 'name');
          if v_dec = 'apply' then
            update public.circles set name = v_name where id = v_circle;
            n_hifz_upd := n_hifz_upd + 1;
          elsif v_dec = 'conflict' then n_conf := n_conf + 1;
          end if;
          if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object('name', v_name); end if;
        end if;
        if v_active then
          perform private.rakeeza_set_days(v_circle, sec -> 'days');
          v_teacher := (select t.sufraa_id from private.rakeeza_links t where t.kind = 'teacher' and t.rakeeza_id = nullif(sec ->> 'teacher_id', '')::uuid and t.status = 'linked');
          v_cur_teacher := (select t.user_id from public.circle_teachers t where t.circle_id = v_circle and t.kind = 'main' and t.valid_to is null limit 1);
          v_dec := private.rakeeza_decide('section', v_rid, v_circle, 'teacher', v_name, to_jsonb(v_cur_teacher), to_jsonb(v_teacher), v_applied -> 'teacher');
          if v_dec = 'apply' then
            if private.rakeeza_main_teacher(v_circle, v_teacher) then n_teach := n_teach + 1; end if;
          elsif v_dec = 'conflict' then n_conf := n_conf + 1;
          end if;
          if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object('teacher', v_teacher); end if;
        end if;
        update private.rakeeza_links set data = v_data || jsonb_build_object('applied', v_applied), updated_at = now()
         where kind = 'section' and rakeeza_id = v_rid;
        continue;
      end if;

      -- «قراءة عربية»: الاسم الرئيسي البرنامج والفرعي الشعبة
      v_name := left('قراءة عربية - ' || btrim(sec ->> 'name'), 120);
      if v_found and l.status = 'skipped' then
        update private.rakeeza_links set data = v_data || jsonb_build_object('applied', v_applied), updated_at = now() where kind = 'section' and rakeeza_id = v_rid;
        continue;
      end if;
      if v_found and l.status = 'create' then
        v_ids := '{}';
      elsif v_found and l.status = 'linked' then
        v_ids := array[l.sufraa_id];
      else
        -- آلياً: اسم الشعبة = ما بعد «-» في اسم الدورة؛ وإلا الصف وحده إن كانت شعبته الوحيدة («الرابع» ← «الرابع أ»)
        select array_agg(c.id) into v_ids from public.circles c
         where c.center_id = v_center and c.type = 'course' and c.active
           and private.rakeeza_section_key(c.name) = private.rakeeza_section_key(sec ->> 'name')
           and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked');
        if coalesce(cardinality(v_ids), 0) = 0
           and (select count(*) from jsonb_array_elements(prog -> 'sections') o
                 where regexp_replace(private.norm_ar_name(o ->> 'name'), ' [^ ]$', '') = regexp_replace(private.norm_ar_name(sec ->> 'name'), ' [^ ]$', '')) = 1 then
          select array_agg(c.id) into v_ids from public.circles c
           where c.center_id = v_center and c.type = 'course' and c.active
             and private.rakeeza_section_key(c.name) = regexp_replace(private.norm_ar_name(sec ->> 'name'), ' [^ ]$', '')
             and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked');
        end if;
      end if;

      if coalesce(cardinality(v_ids), 0) > 1 then
        insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'review', v_data)
        on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
        n_course_review := n_course_review + 1;
        continue;
      end if;

      if coalesce(cardinality(v_ids), 0) = 0 then
        if not v_active then
          insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'skipped', v_data)
          on conflict (kind, rakeeza_id) do update set status = 'skipped', data = excluded.data, updated_at = now();
          continue;
        end if;
        -- بلا دورة مطابقة: دورة جديدة بلا معلم (يعيّنه المدير)
        insert into public.circles (center_id, name, type, gender, delivery_mode, program_id)
        values (v_center, v_name, 'course', 'mixed', 'in_person', v_c02) returning id into v_circle;
        v_applied := jsonb_build_object('name', v_name);
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
        values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('created', true, 'applied', v_applied))
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
        n_course_new := n_course_new + 1;
        continue;
      end if;

      v_circle := v_ids[1];
      if not (v_found and l.status = 'linked') then
        n_course_auto := n_course_auto + 1;
        v_data := v_data || '{"auto":"name"}';
      elsif l.data ? 'created' then
        v_data := v_data || '{"created":true}';
      end if;
      select c.name into v_local_name from public.circles c where c.id = v_circle;
      -- أول ربط: إعادة التسمية بقرار المالك؛ بعده بقاعدة التعارض
      v_dec := case when v_applied -> 'name' is null then case when v_local_name = v_name then 'same' else 'apply' end
                    else private.rakeeza_decide('section', v_rid, v_circle, 'name', v_local_name, to_jsonb(v_local_name), to_jsonb(v_name), v_applied -> 'name') end;
      if v_dec = 'apply' then
        update public.circles set name = v_name where id = v_circle;
        n_renamed := n_renamed + 1;
      elsif v_dec = 'conflict' then n_conf := n_conf + 1;
      end if;
      if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object('name', v_name); end if;
      if not v_active then
        update public.circles set active = false where id = v_circle and active and coalesce((l.data ->> 'created')::boolean, (v_data ->> 'created')::boolean, false);
      end if;
      insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('applied', v_applied))
      on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
    end loop;
  end loop;
  return jsonb_build_object('sections', n_sections, 'hifz_created', n_hifz_new, 'hifz_updated', n_hifz_upd, 'courses_linked', n_course_auto,
                            'courses_created', n_course_new, 'courses_review', n_course_review, 'courses_renamed', n_renamed,
                            'teachers_assigned', n_teach, 'conflicts', n_conf);
end
$$;

-- ── الحضور: يوم الركيزة ← دورة الشعبة وحلقة التحفيظ النشطة يومها، بقاعدة التعارض ──
create or replace function private.admin_rakeeza_attendance(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  it jsonb;
  v_rid uuid;
  v_student uuid;
  v_name text;
  v_course uuid;
  v_hifz uuid;
  v_date date;
  v_remote jsonb;
  v_local jsonb;
  v_link private.rakeeza_links;
  v_dec text;
  v_res text;
  t record;
  n_seen int := 0; n_written int := 0; n_deleted int := 0; n_unlinked int := 0; n_same int := 0; n_conf int := 0; n_hifz int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    n_seen := n_seen + 1;
    v_rid := (it ->> 'id')::uuid;
    v_date := (it ->> 'date')::date;
    v_student := (select x.sufraa_id from private.rakeeza_links x where x.kind = 'student' and x.rakeeza_id = (it ->> 'student_id')::uuid and x.status = 'linked');
    v_course := (select x.sufraa_id from private.rakeeza_links x join public.circles c on c.id = x.sufraa_id
                  where x.kind = 'section' and x.rakeeza_id = (it ->> 'section_id')::uuid and x.status = 'linked' and c.type = 'course');
    if v_student is null or v_course is null then
      n_unlinked := n_unlinked + 1;
      continue;
    end if;
    -- حلقة التحفيظ (المربوطة بالركيزة) التي كان الطالب مسجَّلاً فيها ذلك اليوم
    v_hifz := (select e.circle_id from public.enrollments e
                 join private.rakeeza_links x on x.kind = 'section' and x.sufraa_id = e.circle_id and x.status = 'linked' and x.data ->> 'program_kind' = 'hifz_circle'
                where e.student_id = v_student and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)
                order by e.start_date desc limit 1);
    v_name := (select p.full_name from public.students s join public.profiles p on p.id = s.profile_id where s.id = v_student);
    v_remote := case when coalesce((it ->> 'deleted')::boolean, false) then '"deleted"'::jsonb
                     else jsonb_build_object('status', case when it ->> 'status' = 'absent' then 'absent' else 'present' end,
                                             'note', left(nullif(concat_ws(' ', case it ->> 'status' when 'late' then '(الركيزة: متأخر)' when 'excused' then '(الركيزة: بعذر)' end,
                                                                           nullif(btrim(it ->> 'note'), '')), ''), 500)) end;
    for t in select * from (values ('attendance', v_course), ('attendance_hifz', v_hifz)) as x(kind, circle) where x.circle is not null loop
      select * into v_link from private.rakeeza_links where kind = t.kind and rakeeza_id = v_rid;
      if not found then v_link := null; end if;
      v_local := (select jsonb_build_object('status', a.status, 'note', a.note) from public.student_attendance a
                   where a.student_id = v_student and a.circle_id = t.circle and a.work_date = v_date);
      -- لا سجل هنا والقادم «محذوف»: متطابقان
      v_dec := case when v_local is null and v_remote = '"deleted"'::jsonb then 'same'
                    else private.rakeeza_decide(t.kind, v_rid, v_student, 'attendance',
                           v_name || ' · ' || v_date::text || ' · ' || (select c.name from public.circles c where c.id = t.circle),
                           v_local, v_remote, v_link.data -> 'applied' -> 'attendance',
                           jsonb_build_object('student_id', v_student, 'circle_id', t.circle, 'date', v_date)) end;
      if v_dec = 'apply' then
        v_res := private.rakeeza_write_attendance(v_student, t.circle, v_date, v_remote, p_actor);
        if v_res = 'deleted' then n_deleted := n_deleted + 1; elsif v_res = 'written' then n_written := n_written + 1; end if;
        if t.kind = 'attendance_hifz' then n_hifz := n_hifz + 1; end if;
      elsif v_dec = 'conflict' then
        n_conf := n_conf + 1;
      else
        n_same := n_same + 1;
      end if;
      if v_dec in ('apply', 'same') then
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
        values (t.kind, v_rid, v_student, 'linked', jsonb_build_object('circle_id', t.circle, 'date', v_date, 'applied', jsonb_build_object('attendance', v_remote)))
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
      end if;
    end loop;
  end loop;
  return jsonb_build_object('attendance', n_seen, 'attendance_written', n_written, 'attendance_unchanged', n_same,
                            'attendance_deleted', n_deleted, 'attendance_unlinked', n_unlinked, 'attendance_hifz', n_hifz, 'conflicts', n_conf);
end
$$;

-- ── الصلاحيتان ──
create function private.rakeeza_can_sync() returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    private.has_permission('settings.rakeeza', null)
    or private.has_permission('sync.rakeeza', (select s.center_id from private.rakeeza_settings s where s.id)))
$$;

create function private.require_sync_rakeeza() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rakeeza_can_sync() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'sync.rakeeza'));
  end if;
end
$$;

-- ── العرض ──
create or replace function private.rakeeza_settings_view() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'enabled', s.enabled,
    'base_url', s.base_url,
    'anon_key', s.anon_key,
    'has_key', s.key_enc is not null,
    'key_last4', s.key_last4,
    'key_set_at', s.key_set_at,
    'key_set_by', (select p.full_name from public.profiles p where p.id = s.key_set_by),
    'center_id', s.center_id,
    'center_name', (select c.name from public.centers c where c.id = s.center_id),
    'last_seq', s.last_seq,
    'running', s.running_since is not null and s.running_since > now() - interval '30 minutes',
    'schedule', jsonb_build_object('freq', s.schedule_freq, 'hour', s.schedule_hour, 'dow', s.schedule_dow, 'dom', s.schedule_dom,
                                   'last_scheduled_at', s.last_scheduled_at),
    'conflicts', (select count(*) from private.rakeeza_conflicts c where c.status = 'open'),
    'pending', (select coalesce(jsonb_object_agg(k.kind, k.n), '{}') from (
                  select l.kind, count(*) as n from private.rakeeza_links l where l.status = 'review' group by l.kind) k))
  from private.rakeeza_settings s where s.id
$$;

-- حالة المزامنة لمن يملك sync.rakeeza (بلا الرابط والمفاتيح)
create function private.rakeeza_sync_status() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v jsonb;
begin
  perform private.require_sync_rakeeza();
  v := private.rakeeza_settings_view();
  return jsonb_build_object('can_manage', private.has_permission('settings.rakeeza', null),
    'configured', (v ->> 'has_key')::boolean and v ->> 'base_url' is not null and v ->> 'anon_key' is not null and v ->> 'center_id' is not null,
    'enabled', v -> 'enabled', 'center_id', v -> 'center_id', 'center_name', v -> 'center_name', 'running', v -> 'running', 'schedule', v -> 'schedule',
    'conflicts', v -> 'conflicts', 'pending', v -> 'pending');
end
$$;

create or replace function private.rakeeza_runs_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_sync_rakeeza();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'trigger', r.trigger, 'full', r.full_sync, 'started_at', r.started_at, 'finished_at', r.finished_at,
            'status', r.status, 'counts', r.counts, 'errors', r.errors,
            'started_by', (select p.full_name from public.profiles p where p.id = r.started_by)) order by r.started_at desc)
          from (select * from private.rakeeza_runs order by started_at desc limit 20) r), '[]'::jsonb);
end
$$;

create function private.set_rakeeza_schedule(p_freq text, p_hour int, p_dow int, p_dom int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  if p_freq not in ('daily', 'weekly', 'monthly') or p_hour not between 0 and 23
     or coalesce(p_dow, 0) not between 0 and 6 or coalesce(p_dom, 1) not between 1 and 28 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('schedule')));
  end if;
  update private.rakeeza_settings set schedule_freq = p_freq, schedule_hour = p_hour, schedule_dow = coalesce(p_dow, schedule_dow),
    schedule_dom = coalesce(p_dom, schedule_dom), updated_at = now(), updated_by = (select auth.uid())
   where id;
  perform audit.log('rakeeza_settings_updated', 'rakeeza_settings', 'rakeeza', null, array['schedule'],
    jsonb_build_object('freq', p_freq, 'hour', p_hour, 'dow', p_dow, 'dom', p_dom));
  return private.rakeeza_settings_view();
end
$$;

-- ── التعارضات ──
create function private.rakeeza_conflicts_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'field', c.field, 'subject', c.subject, 'reason', c.reason,
            -- الهوية لا تخرج: آخر 4 أرقام فقط
            'local', case when c.field = 'national_id' then to_jsonb(c.target ->> 'local_last4') else c.local_value end,
            'remote', case when c.field = 'national_id' then to_jsonb(c.target ->> 'id_last4') else c.remote_value end,
            'local_name', case when c.field = 'teacher' then (select p.full_name from public.profiles p where p.id = (c.local_value #>> '{}')::uuid) end,
            'remote_name', case when c.field = 'teacher' then (select p.full_name from public.profiles p where p.id = (c.remote_value #>> '{}')::uuid) end,
            'created_at', c.created_at, 'updated_at', c.updated_at) order by c.created_at)
          from (select * from private.rakeeza_conflicts where status = 'open' order by created_at limit 500) c), '[]'::jsonb);
end
$$;

-- حسم تعارض واحد (بلا فحص صلاحية؛ يستدعيه المغلفان)
create function private.rakeeza_conflict_apply(p_id uuid, p_choice text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c private.rakeeza_conflicts;
begin
  select * into c from private.rakeeza_conflicts where id = p_id and status = 'open' for update;
  if not found then perform private.raise_error('not_found'); end if;
  if p_choice not in ('local', 'remote') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('choice')));
  end if;
  if p_choice = 'remote' then
    if c.kind = 'student' then
      perform private.rakeeza_write_student_field(c.sufraa_id, c.field, c.remote_value, c.target);
    elsif c.kind = 'section' and c.field = 'name' then
      update public.circles set name = c.remote_value #>> '{}' where id = c.sufraa_id;
    elsif c.kind = 'section' and c.field = 'teacher' then
      perform private.rakeeza_main_teacher(c.sufraa_id, (c.remote_value #>> '{}')::uuid);
    elsif c.kind in ('attendance', 'attendance_hifz') then
      perform private.rakeeza_write_attendance((c.target ->> 'student_id')::uuid, (c.target ->> 'circle_id')::uuid, (c.target ->> 'date')::date,
                                               c.remote_value, (select auth.uid()));
    end if;
  end if;
  -- القيمة القادمة تصبح «المطبَّق» في الحالتين، فلا يعود التعارض حتى تتغيّر عندهم
  if c.kind in ('attendance', 'attendance_hifz') then
    insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
    values (c.kind, c.rakeeza_id, c.sufraa_id, 'linked', jsonb_build_object('circle_id', c.target -> 'circle_id', 'date', c.target -> 'date',
                                                                            'applied', jsonb_build_object('attendance', c.remote_value)))
    on conflict (kind, rakeeza_id) do update set data = jsonb_set(private.rakeeza_links.data, '{applied}',
      coalesce(private.rakeeza_links.data -> 'applied', '{}') || jsonb_build_object('attendance', c.remote_value), true), updated_at = now();
  else
    update private.rakeeza_links set data = jsonb_set(data, '{applied}', coalesce(data -> 'applied', '{}') || jsonb_build_object(c.field, c.remote_value), true),
      updated_at = now()
     where kind = c.kind and rakeeza_id = c.rakeeza_id;
  end if;
  update private.rakeeza_conflicts set status = case when p_choice = 'remote' then 'took_remote' else 'kept_local' end,
    resolved_by = (select auth.uid()), resolved_at = now(), updated_at = now()
   where id = p_id;
  perform audit.log('rakeeza_conflict_resolved', 'rakeeza_conflicts', p_id::text, null, array[c.field],
    jsonb_build_object('choice', p_choice, 'kind', c.kind, 'subject', c.subject));
end
$$;

create function private.rakeeza_conflict_resolve(p_id uuid, p_choice text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  perform private.rakeeza_conflict_apply(p_id, p_choice);
  return jsonb_build_object('ok', true);
end
$$;

-- «للكل»: الهوية المكررة لا تُحسم جماعياً بالركيزة (تُتخطّى وتبقى مفتوحة)
create function private.rakeeza_conflicts_resolve_all(p_choice text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  n int := 0;
  n_skip int := 0;
begin
  perform private.require_settings_rakeeza();
  for v_id in select c.id from private.rakeeza_conflicts c where c.status = 'open' order by c.created_at loop
    begin
      if p_choice = 'remote' and exists (select 1 from private.rakeeza_conflicts c where c.id = v_id and c.reason is not null) then
        n_skip := n_skip + 1;
        continue;
      end if;
      perform private.rakeeza_conflict_apply(v_id, p_choice);
      n := n + 1;
    exception when others then
      n_skip := n_skip + 1;
    end;
  end loop;
  return jsonb_build_object('resolved', n, 'skipped', n_skip);
end
$$;

-- ── التشغيل ──
-- آخر موعد مجدول قبل الآن (بتوقيت القاهرة)
create function private.rakeeza_last_due(p_freq text, p_hour int, p_dow int, p_dom int, p_now timestamptz) returns timestamptz
language plpgsql stable set search_path = '' as $$
declare
  v_local timestamp := p_now at time zone 'Africa/Cairo';
  v_c timestamp;
begin
  if p_freq = 'daily' then
    v_c := date_trunc('day', v_local) + make_interval(hours => p_hour);
    if v_c > v_local then v_c := v_c - interval '1 day'; end if;
  elsif p_freq = 'weekly' then
    v_c := date_trunc('day', v_local) - make_interval(days => ((extract(dow from v_local)::int - p_dow + 7) % 7)) + make_interval(hours => p_hour);
    if v_c > v_local then v_c := v_c - interval '7 days'; end if;
  else
    v_c := date_trunc('month', v_local) + make_interval(days => p_dom - 1, hours => p_hour);
    if v_c > v_local then v_c := date_trunc('month', v_local - interval '1 month') + make_interval(days => p_dom - 1, hours => p_hour); end if;
  end if;
  return v_c at time zone 'Africa/Cairo';
end
$$;

drop function public.admin_rakeeza_begin(text, uuid);
drop function private.admin_rakeeza_begin(text, uuid);
create function private.admin_rakeeza_begin(p_trigger text, p_by uuid, p_full boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s private.rakeeza_settings;
  v_run uuid;
  v_actor uuid;
  v_cursors jsonb;
begin
  select * into s from private.rakeeza_settings where id for update;
  if s.key_enc is null or s.base_url is null or s.anon_key is null or s.center_id is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_incomplete'));
  end if;
  if p_trigger = 'timer' and not s.enabled then
    return jsonb_build_object('skipped', 'disabled');
  end if;
  if p_trigger = 'timer' and s.last_scheduled_at is not null
     and s.last_scheduled_at >= private.rakeeza_last_due(s.schedule_freq, s.schedule_hour, s.schedule_dow, s.schedule_dom, now()) then
    return jsonb_build_object('skipped', 'not_due');
  end if;
  if s.running_since is not null and s.running_since > now() - interval '30 minutes' then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'rakeeza_already_running'));
  end if;
  v_actor := coalesce(p_by, s.key_set_by);
  if v_actor is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_no_actor')); end if;
  update private.rakeeza_runs set status = 'failed', finished_at = now(), errors = errors || '["انقطع التشغيل قبل اكتماله"]'::jsonb
   where status = 'running';
  insert into private.rakeeza_runs (trigger, started_by, full_sync) values (p_trigger, p_by, coalesce(p_full, false)) returning id into v_run;
  update private.rakeeza_settings set running_run = v_run, running_since = now(),
    last_scheduled_at = case when p_trigger = 'timer' then now() else last_scheduled_at end
   where id;
  -- «مزامنة كاملة»: الطلاب كاملين والحضور من بداية الشهر الماضي
  v_cursors := case when coalesce(p_full, false) then (s.cursors - 'students' - 'attendance') || jsonb_build_object('full', true) else s.cursors end;
  return jsonb_build_object('run_id', v_run, 'actor', v_actor, 'center_id', s.center_id, 'cursors', v_cursors, 'last_seq', s.last_seq,
                            'full', coalesce(p_full, false));
end
$$;

-- نهاية التشغيل، والإشعار عند الفشل أو تعارض جديد أو زيادة المراجعات
create or replace function private.admin_rakeeza_finish(p_run uuid, p_ok boolean, p_counts jsonb, p_errors jsonb, p_cursors jsonb, p_last_seq bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r private.rakeeza_runs;
  v_new_conf int;
  v_pending int := (select count(*) from private.rakeeza_links l where l.status = 'review');
  v_prev_pending int;
  v_body text;
  v_user uuid;
begin
  select * into r from private.rakeeza_runs where id = p_run;
  v_new_conf := (select count(*) from private.rakeeza_conflicts c where c.status = 'open' and c.created_at >= r.started_at);
  v_prev_pending := coalesce((select (x.counts ->> 'pending_reviews')::int from private.rakeeza_runs x
                               where x.id <> p_run and x.finished_at is not null order by x.started_at desc limit 1), 0);
  update private.rakeeza_runs set status = case when p_ok then 'ok' else 'failed' end, finished_at = now(),
    counts = coalesce(p_counts, '{}') || jsonb_build_object('new_conflicts', v_new_conf, 'pending_reviews', v_pending),
    errors = coalesce(p_errors, '[]')
   where id = p_run and status = 'running';
  update private.rakeeza_settings set running_run = null, running_since = null,
    cursors = cursors || (coalesce(p_cursors, '{}') - 'full'), last_seq = greatest(last_seq, coalesce(p_last_seq, 0))
   where id and running_run = p_run;

  if not p_ok or v_new_conf > 0 or v_pending > v_prev_pending then
    v_body := concat_ws(' · ',
      case when not p_ok then 'فشلت المزامنة: ' || coalesce(p_errors ->> 0, '') end,
      case when v_new_conf > 0 then 'تعارضات جديدة: ' || v_new_conf end,
      case when v_pending > v_prev_pending then 'تنتظر المراجعة: ' || v_pending end);
    for v_user in select p.id from public.profiles p
                   where p.account_kind = 'staff' and p.active and p.archived_at is null
                     and private.has_permission_for(p.id, 'settings.rakeeza', null) loop
      perform private.notify(v_user, 'rakeeza_sync', case when p_ok then 'مزامنة الركيزة تحتاج قرارك' else 'فشلت مزامنة الركيزة' end,
                             left(v_body, 500), '/settings/rakeeza', 'rakeeza_runs', p_run);
    end loop;
  end if;
end
$$;

-- ── الصلاحيات والأغلفة ──
revoke all on function private.rakeeza_decide(text, uuid, uuid, text, text, jsonb, jsonb, jsonb, jsonb, text),
  private.rakeeza_write_student_field(uuid, text, jsonb, jsonb), private.rakeeza_write_attendance(uuid, uuid, date, jsonb, uuid),
  private.rakeeza_can_sync(), private.require_sync_rakeeza(), private.rakeeza_sync_status(), private.set_rakeeza_schedule(text, int, int, int),
  private.rakeeza_conflicts_list(), private.rakeeza_conflict_apply(uuid, text), private.rakeeza_conflict_resolve(uuid, text),
  private.rakeeza_conflicts_resolve_all(text), private.rakeeza_last_due(text, int, int, int, timestamptz),
  private.admin_rakeeza_begin(text, uuid, boolean)
  from public, anon, authenticated;
grant execute on function private.rakeeza_sync_status(), private.set_rakeeza_schedule(text, int, int, int), private.rakeeza_conflicts_list(),
  private.rakeeza_conflict_resolve(uuid, text), private.rakeeza_conflicts_resolve_all(text) to authenticated;
grant execute on function private.admin_rakeeza_begin(text, uuid, boolean) to service_role;

create function public.rakeeza_sync_status() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rakeeza_sync_status() $$;
create function public.set_rakeeza_schedule(p_freq text, p_hour int, p_dow int default null, p_dom int default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_rakeeza_schedule(p_freq, p_hour, p_dow, p_dom) $$;
create function public.rakeeza_conflicts_list() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rakeeza_conflicts_list() $$;
create function public.rakeeza_conflict_resolve(p_id uuid, p_choice text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.rakeeza_conflict_resolve(p_id, p_choice) $$;
create function public.rakeeza_conflicts_resolve_all(p_choice text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.rakeeza_conflicts_resolve_all(p_choice) $$;
create function public.admin_rakeeza_begin(p_trigger text, p_by uuid default null, p_full boolean default false) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_begin(p_trigger, p_by, p_full) $$;

revoke all on function public.rakeeza_sync_status(), public.set_rakeeza_schedule(text, int, int, int), public.rakeeza_conflicts_list(),
  public.rakeeza_conflict_resolve(uuid, text), public.rakeeza_conflicts_resolve_all(text), public.admin_rakeeza_begin(text, uuid, boolean)
  from public, anon;
grant execute on function public.rakeeza_sync_status(), public.set_rakeeza_schedule(text, int, int, int), public.rakeeza_conflicts_list(),
  public.rakeeza_conflict_resolve(uuid, text), public.rakeeza_conflicts_resolve_all(text) to authenticated;
revoke all on function public.admin_rakeeza_begin(text, uuid, boolean) from authenticated;
grant execute on function public.admin_rakeeza_begin(text, uuid, boolean) to service_role;
