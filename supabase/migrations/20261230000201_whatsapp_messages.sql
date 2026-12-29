-- spec/131: رسائل الواتساب في الأرشيف: تذكير من لم يرصد، ورسائل إدارية، وقوالب، وأرشيف كل الرسائل.
-- الجداول مغلقة على المتصفح والوصول بالدوال وحدها. دالة واحدة (wa_compose) تملأ الخانات للمعاينة والإرسال معاً.
-- الإرسال من خادم التطبيق (مفتاح SendWhats عنده): يحجز بصفة المستخدم، ثم يسجل النتيجة بدور الخدمة.

create table public.wa_templates (
  id uuid primary key default gen_random_uuid(),
  code text unique,                       -- للقالب الذي يعتمد عليه النظام: يُعدَّل ولا يُحذف
  title text not null check (char_length(btrim(title)) between 2 and 120),
  body text not null check (char_length(btrim(body)) between 2 and 2000),
  sort int not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null
);
create table public.wa_campaigns (
  id uuid primary key,                    -- يولّده المتصفح: تكراره لا يرسل ثانية
  title text not null check (char_length(btrim(title)) between 2 and 120),
  body text not null check (char_length(body) between 2 and 2000),
  audience text not null check (audience in ('unrecorded', 'staff', 'guardians', 'sign')),
  letter_id uuid references public.letters (id) on delete set null,
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now()
);
create table public.wa_messages (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.wa_campaigns (id) on delete cascade,
  user_id uuid references public.profiles (id) on delete set null,
  student_ids uuid[] not null default '{}',
  name text not null,
  phone text,
  body text not null,
  status text not null default 'pending' check (status in
    ('pending', 'queued', 'sending', 'sent', 'delivered', 'read', 'failed', 'cancelled', 'rejected', 'nophone', 'unconfirmed', 'opened')),
  batch text,
  attempts int not null default 0,
  error text check (char_length(error) <= 300),
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  sent_at timestamptz,
  delivered_at timestamptz
);
create index wa_campaigns_created on public.wa_campaigns (created_at desc);
create index wa_messages_campaign on public.wa_messages (campaign_id);
create index wa_messages_created on public.wa_messages (created_at desc);
create index wa_messages_user on public.wa_messages (user_id, created_at desc) where user_id is not null;
create index wa_messages_batch on public.wa_messages (batch) where batch is not null;
create index wa_messages_students on public.wa_messages using gin (student_ids);

-- الرسائل نفسها لا تُكتب في سجل التدقيق: هي سجل بذاتها، وفيها أرقام أولياء أمور يجب أن يمحوها حذف الطالب نهائياً
create trigger trg_audit after insert or update or delete on public.wa_templates for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.wa_campaigns for each row execute function private.audit_row();
alter table public.wa_templates enable row level security;
alter table public.wa_templates force row level security;
alter table public.wa_campaigns enable row level security;
alter table public.wa_campaigns force row level security;
alter table public.wa_messages enable row level security;
alter table public.wa_messages force row level security;
revoke all on public.wa_templates, public.wa_campaigns, public.wa_messages from anon, authenticated;

insert into public.wa_templates (code, title, sort, body) values
  ('recording_reminder', 'تذكير بالرصد', 1,
   E'السلام عليكم ورحمة الله وبركاته،\n{الاسم}، نذكّركم بتسجيل نشاطات {الحلقة} عبر تطبيق المعلم أو بالدخول إلى الموقع للرصد.\nما لم يُرصد حتى {إلى}:\n{التفاصيل}\nالموقع: {الرابط}\nالتطبيق: {رابط_التطبيق}\nإدارة أكاديمية سفراء القرآن'),
  (null, 'دعوة لاجتماع', 2,
   E'السلام عليكم ورحمة الله وبركاته،\n{الاسم}، ندعوكم إلى اجتماع يوم … الساعة … في ….\nجدول الأعمال: …\nإدارة أكاديمية سفراء القرآن'),
  (null, 'تذكير بتسليم التقرير', 3,
   E'السلام عليكم ورحمة الله وبركاته،\n{الاسم}، نرجو تسليم تقرير … قبل يوم ….\nالموقع: {الرابط}\nإدارة أكاديمية سفراء القرآن'),
  (null, 'تعميم عاجل', 4,
   E'السلام عليكم ورحمة الله وبركاته،\n{الاسم}، نحيطكم علماً بأنه ….\nنرجو العمل به من تاريخه {التاريخ}.\nإدارة أكاديمية سفراء القرآن'),
  (null, 'تغيير دوام', 5,
   E'السلام عليكم ورحمة الله وبركاته،\n{الاسم}، نحيطكم علماً بتغيير الدوام في {المركز} إلى … اعتباراً من يوم ….\nإدارة أكاديمية سفراء القرآن');

-- ---------------------------------------------------------------- الصلاحية والنطاق
create function private.wa_global() returns boolean
language sql stable security definer set search_path = ''
as $$ select private.has_permission('whatsapp.send', null) $$;

-- مراكز المرسل؛ ومن لا يملك الصلاحية في أي مركز يُرفض
create function private.wa_centers() returns uuid[]
language plpgsql stable security definer set search_path = ''
as $$
declare v uuid[];
begin
  if private.wa_global() then
    return coalesce((select array_agg(id) from public.centers), '{}');
  end if;
  v := array(select private.my_center_ids('whatsapp.send'));
  if cardinality(v) = 0 then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'whatsapp.send'));
  end if;
  return v;
end
$$;

-- ---------------------------------------------------------------- نصوص
create function private.wa_count_ar(n int, p_one text, p_two text, p_few text, p_many text) returns text
language sql immutable set search_path = ''
as $$ select case when n = 1 then p_one when n = 2 then p_two when n between 3 and 10 then n || ' ' || p_few else n || ' ' || p_many end $$;

create function private.wa_circle_label(p_type text, p_name text, p_note text) returns text
language sql immutable set search_path = ''
as $$
  select case when p_type = 'course' and p_name !~ 'دورة' then 'دورة ' when p_type = 'hifz' and p_name !~ 'حلقة' then 'حلقة ' else '' end
         || p_name || case when p_type = 'course' and nullif(btrim(p_note), '') is not null then ' - ' || btrim(p_note) else '' end
$$;

create function private.wa_named(p_name text, p_honorific text) returns text
language sql immutable set search_path = ''
as $$ select case when nullif(btrim(p_honorific), '') is null then p_name else btrim(p_honorific) || ' ' || p_name end $$;

-- ---------------------------------------------------------------- الدورات المنتهية (قاعدة course_states نفسها، D275، بلا نطاق المستخدم)
create function private.finished_course_ids() returns setof uuid
language sql stable security definer set search_path = ''
as $$
  with scope as (
    select c.id, k.id as course_id from public.circles c left join public.courses k on k.circle_id = c.id
     where c.type = 'course' and c.deleted_at is null
  ), finals as (
    select s.id as circle_id, s.course_id, e.id as exam_id, e.status
      from scope s join public.exams e on e.circle_id = s.id or (e.course_id is not null and e.course_id = s.course_id)
     where e.kind in ('course_final', 'program_final') and e.status <> 'cancelled'
    union
    select s.id, s.course_id, e.id, e.status
      from public.exams e
      join public.certificates c on c.related_entity_type = 'exam' and c.related_entity_id = e.id
      join scope s on s.id = private.certificate_circle(c.id)
     where e.kind = 'program_final' and e.circle_id is null and e.course_id is null and e.status <> 'cancelled'
  ), grads as (
    select f.circle_id, r.student_id,
           bool_or(exists (select 1 from public.certificates c
                            where c.student_id = r.student_id and c.status <> 'pending_center'
                              and ((c.related_entity_type = 'exam' and c.related_entity_id = f.exam_id)
                                or (c.related_entity_type = 'course' and c.related_entity_id = f.course_id)))) as requested
      from finals f join public.exam_results r on r.exam_id = f.exam_id
     where f.status = 'approved' and r.passed and not r.cert_rejected
     group by f.circle_id, r.student_id
  )
  select g.circle_id from grads g group by g.circle_id
  having bool_and(g.requested) and not exists (select 1 from finals f where f.circle_id = g.circle_id and f.status <> 'approved')
$$;

-- ---------------------------------------------------------------- من لم يرصد
-- صف لكل حلقة أو دورة في النطاق عليها تقصير. اليومية: حصص مجدولة غير ملغاة، فيها منضمّون، ولم يُسجَّل لأحد شيء، من تولي المعلم
-- إلى الأمس، ومن بدء النظام اليومي إن كانت أسبوعية قبله. الأسبوعية: أيام التأخر عن موعد الرصد، وأول موعد بعد أسبوع من بدء النظام
-- الأسبوعي أو من انضمام أول طلابها الحاليين (الأحدث). وno_schedule: يومية بلا جدول ولا رصد، فلا يُحكم عليها.
create function private.wa_missed(p_days int) returns table (
  circle_id uuid, type text, label text, center_id uuid, center text, teacher_id uuid, missed int, sessions int, overdue int, no_schedule boolean)
language sql stable security definer set search_path = ''
as $$
  with cc as materialized (
    select ci.id, ci.type, private.wa_circle_label(ci.type, ci.name, ci.group_note) as label, ci.recording_mode, ci.recording_mode_since,
           c.id as center_id, c.name as center, private.center_today(c.id) as today, t.user_id as teacher_id, t.valid_from as teacher_from
      from public.circles ci join public.centers c on c.id = ci.center_id
      left join lateral (select x.user_id, x.valid_from from public.circle_teachers x join public.profiles p on p.id = x.user_id and p.active and p.archived_at is null
                          where x.circle_id = ci.id and x.kind = 'main' and x.valid_to is null limit 1) t on true
     where ci.active and c.active and ci.deleted_at is null and ci.archived_at is null
       and c.id = any ((select private.wa_centers())::uuid[])
       and ci.id not in (select private.finished_course_ids())),
  cal as (
    select cc.id, gs::date as day from cc,
           generate_series(greatest(cc.today - p_days, cc.teacher_from, cc.recording_mode_since)::timestamp, (cc.today - 1)::timestamp, interval '1 day') gs
     where cc.recording_mode is distinct from 'weekly'),
  rec as (
    select a.circle_id, a.work_date as day from public.student_attendance a join cc on cc.id = a.circle_id
     where a.work_date between cc.today - p_days and cc.today - 1
    union
    select w.circle_id, w.work_date from public.student_work w join cc on cc.id = w.circle_id and cc.type = 'hifz'
     where w.work_date between cc.today - p_days and cc.today - 1 and w.voided_at is null
    union
    select k.circle_id, k.week_end from public.weekly_attendance k join cc on cc.id = k.circle_id
     where k.week_end between cc.today - p_days and cc.today - 1),
  roster as (
    select distinct cal.id, cal.day from cal join public.enrollments e on e.circle_id = cal.id
       and e.start_date <= cal.day and (e.end_date is null or e.end_date >= cal.day)
     where not exists (select 1 from public.enrollment_state_log l where l.enrollment_id = e.id)
        or private.enrollment_state_at(e.id, cal.day) = 'regular'),
  daily as (
    select cal.id, count(*) filter (where r.day is null)::int as missed, count(*)::int as sessions
      from cal left join rec r on r.circle_id = cal.id and r.day = cal.day
     where r.day is not null
        or (exists (select 1 from roster ro where ro.id = cal.id and ro.day = cal.day)
            and exists (select 1 from public.circle_schedule_slots sl
                         where sl.circle_id = cal.id and sl.weekday = extract(isodow from cal.day)::smallint
                           and sl.valid_from <= cal.day and (sl.valid_to is null or sl.valid_to >= cal.day))
            and not exists (select 1 from public.circle_cancellations cx where cx.circle_id = cal.id and cx.work_date = cal.day))
     group by cal.id),
  now_enrolled as (
    select cc.id, min(e.start_date) as since from cc join public.enrollments e on e.circle_id = cc.id
       and e.start_date <= cc.today and (e.end_date is null or e.end_date >= cc.today)
     where not exists (select 1 from public.enrollment_state_log l where l.enrollment_id = e.id)
        or private.enrollment_state_at(e.id, cc.today) = 'regular'
     group by cc.id),
  weekly as (
    select cc.id, greatest(cc.today - greatest((select max(wa.week_end) from public.weekly_attendance wa where wa.circle_id = cc.id) + 7,
                                                        case when not exists (select 1 from public.weekly_attendance wa where wa.circle_id = cc.id)
                                                             then greatest(cc.recording_mode_since, n.since) + 7 end, cc.teacher_from), 0) as overdue
      from cc join now_enrolled n on n.id = cc.id where cc.recording_mode = 'weekly'),
  x as (
    select cc.*, coalesce(d.missed, 0) as missed, coalesce(d.sessions, 0) as sessions, coalesce(w.overdue, 0) as overdue,
           cc.recording_mode is distinct from 'weekly' and d.id is null
             and not exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = cc.id and (sl.valid_to is null or sl.valid_to >= cc.today)) as no_schedule
      from cc join now_enrolled n on n.id = cc.id left join daily d on d.id = cc.id left join weekly w on w.id = cc.id)
  select x.id, x.type, x.label, x.center_id, x.center, x.teacher_id, x.missed, x.sessions, x.overdue, x.no_schedule
    from x where x.missed > 0 or x.overdue > 0 or x.no_schedule
$$;

-- صف لكل معلم بكل حلقاته المقصّرة، وبيانها جاهز للقائمة وللرسالة
create function private.wa_missed_teachers(p_days int) returns table (user_id uuid, circles text, details text, centers text[], kinds text[])
language sql stable security definer set search_path = ''
as $$
  select m.teacher_id, string_agg(m.label, ' و' order by m.label),
         string_agg(m.label || ': ' || case when m.overdue > 0
             then 'تأخر رصد الأسبوع ' || private.wa_count_ar(m.overdue, 'يوماً واحداً', 'يومين', 'أيام', 'يوماً')
             else private.wa_count_ar(m.missed, 'حصة واحدة', 'حصتان', 'حصص', 'حصة') || ' لم تُرصد' end, E'\n' order by m.label),
         array_agg(distinct m.center), array_agg(distinct m.type)
    from private.wa_missed(p_days) m where m.teacher_id is not null and not m.no_schedule
   group by m.teacher_id
$$;

create function private.wa_unrecorded(p_days int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_from date := current_date - p_days;
begin
  perform private.wa_centers();
  if p_days is null or p_days not in (7, 14, 30) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  return jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
          'user_id', t.user_id, 'name', private.wa_named(p.full_name, p.honorific), 'details', t.details, 'centers', t.centers, 'kinds', t.kinds,
          'has_phone', private.recipient_wa_phone(p.id) is not null,
          'no_entry', not exists (select 1 from audit.audit_log a where a.actor_id = p.id and a.at >= v_from)
                      and not exists (select 1 from auth.users u where u.id = p.id and u.last_sign_in_at >= v_from),
          'reminded_at', (select max(m.created_at) from public.wa_messages m join public.wa_campaigns c on c.id = m.campaign_id
                           where m.user_id = p.id and c.audience = 'unrecorded' and m.created_at > now() - interval '30 days'
                             and m.status not in ('failed', 'rejected', 'nophone', 'cancelled'))) order by p.full_name)
        from private.wa_missed_teachers(p_days) t join public.profiles p on p.id = t.user_id), '[]'::jsonb),
    'no_teacher', coalesce((select jsonb_agg(m.label || ' (' || m.center || ')' order by m.label) from private.wa_missed(p_days) m where m.teacher_id is null and not m.no_schedule), '[]'::jsonb),
    'no_schedule', coalesce((select jsonb_agg(m.label || ' (' || m.center || ')' order by m.label) from private.wa_missed(p_days) m where m.no_schedule), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- قوائم الاختيار
create function private.wa_staff() returns table (user_id uuid, name text, roles text[], centers text[])
language sql stable security definer set search_path = ''
as $$
  select p.id, private.wa_named(p.full_name, p.honorific),
         array(select r.role from public.user_global_roles r where r.user_id = p.id
               union select m.role from public.center_memberships m where m.user_id = p.id and m.active and m.center_id = any (s.centers)),
         array(select distinct c.name from public.center_memberships m join public.centers c on c.id = m.center_id
                where m.user_id = p.id and m.active and m.center_id = any (s.centers) order by 1)
    from public.profiles p cross join (select private.wa_centers() as centers, private.wa_global() as is_global) s
   where p.account_kind = 'staff' and p.active and p.archived_at is null
     and (s.is_global or exists (select 1 from public.center_memberships m where m.user_id = p.id and m.active and m.center_id = any (s.centers)))
$$;

create function private.wa_staff_options() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('user_id', w.user_id, 'name', w.name, 'centers', w.centers,
           'titles', array(select private.role_title(r) from unnest(w.roles) r order by 1),
           'has_phone', private.recipient_wa_phone(w.user_id) is not null) order by w.name), '[]'::jsonb)
    from private.wa_staff() w
$$;

create function private.wa_circle_options() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.label, 'kind', x.type, 'center', x.center, 'students', x.n) order by x.center, x.label), '[]'::jsonb)
    from (select ci.id, ci.type, private.wa_circle_label(ci.type, ci.name, ci.group_note) as label, c.name as center,
                 (select count(distinct e.student_id) from public.enrollments e where e.circle_id = ci.id and e.status = 'active') as n
            from public.circles ci join public.centers c on c.id = ci.center_id
           where ci.active and c.active and ci.deleted_at is null and ci.archived_at is null and c.id = any ((select private.wa_centers())::uuid[])) x
   where x.n > 0
$$;

-- طلاب النطاق النشطون بحلقاتهم
create function private.wa_students() returns table (student_id uuid, name text, circle_id uuid, circle text, center text)
language sql stable security definer set search_path = ''
as $$
  select s.id, p.full_name, ci.id, private.wa_circle_label(ci.type, ci.name, ci.group_note), c.name
    from public.enrollments e join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
    join public.circles ci on ci.id = e.circle_id join public.centers c on c.id = ci.center_id
   where e.status = 'active' and p.archived_at is null and ci.active and c.active and ci.deleted_at is null and ci.archived_at is null
     and c.id = any ((select private.wa_centers())::uuid[])
$$;

create function private.wa_circle_students(p_circles uuid[]) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.student_id, 'name', x.name, 'circle', x.circle) order by x.name), '[]'::jsonb)
    from (select w.student_id, w.name, min(w.circle) as circle from private.wa_students() w where w.circle_id = any (p_circles) group by 1, 2) x
$$;

-- ---------------------------------------------------------------- ملء الخانات
create function private.wa_check_text(p_audience text, p_body text) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_allowed text[] := array['الاسم', 'المركز', 'التاريخ', 'الرابط', 'رابط_التطبيق']
    || case when p_audience in ('unrecorded', 'guardians', 'template') then array['الحلقة'] else '{}'::text[] end
    || case when p_audience in ('unrecorded', 'template') then array['التفاصيل', 'من', 'إلى'] else '{}'::text[] end;
  v_bad text;
begin
  if p_body is null or char_length(btrim(p_body)) not between 2 and 2000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body')));
  end if;
  select m[1] into v_bad from regexp_matches(p_body, '\{([^{}]*)\}', 'g') m where not (m[1] = any (v_allowed)) limit 1;
  if v_bad is not null then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'wa_unknown_field', 'field', v_bad));
  end if;
  if p_audience <> 'template' and (p_body like '%…%' or p_body like '%...%') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'wa_incomplete_text'));
  end if;
end
$$;

-- الرسائل كما ستصل: صف لكل مستلم. من رصد بعد فتح القائمة يسقط منها، والإخوة على رقم واحد رسالة واحدة
create function private.wa_compose(p_audience text, p_users uuid[], p_students uuid[], p_body text, p_days int)
returns table (user_id uuid, student_ids uuid[], name text, phone text, own_phone boolean, body text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_centers uuid[] := private.wa_centers();
  v_today date := coalesce((select private.center_today(c.id) from public.centers c where c.active and c.id = any (v_centers) order by c.name limit 1), current_date);
  v_text text;
begin
  if p_audience not in ('unrecorded', 'staff', 'guardians') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  if p_audience = 'unrecorded' and (p_days is null or p_days not in (7, 14, 30)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  perform private.wa_check_text(p_audience, p_body);
  if p_audience = 'guardians' then
    if exists (select 1 from unnest(coalesce(p_students, '{}')) s where not exists (select 1 from private.wa_students() w where w.student_id = s)) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'whatsapp.send'));
    end if;
  elsif exists (select 1 from unnest(coalesce(p_users, '{}')) u where not exists (select 1 from private.wa_staff() w where w.user_id = u)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'whatsapp.send'));
  end if;
  -- القيم الثابتة أولاً، ثم الأسماء، حتى لا يُفسَّر ما في اسم كخانة
  v_text := replace(replace(replace(replace(replace(btrim(p_body),
    '{الرابط}', 'https://app.sufaraaalquran.com'), '{رابط_التطبيق}', 'https://app.sufaraaalquran.com/api/v1/app/download'),
    '{التاريخ}', to_char(v_today, 'DD/MM/YYYY')),
    '{من}', to_char(v_today - coalesce(p_days, 7), 'DD/MM/YYYY')), '{إلى}', to_char(v_today - 1, 'DD/MM/YYYY'));

  if p_audience = 'unrecorded' then
    return query
      select w.user_id, '{}'::uuid[], w.name, private.recipient_wa_phone(w.user_id), false,
             replace(replace(replace(replace(v_text, '{المركز}', array_to_string(t.centers, '، ')), '{الحلقة}', t.circles), '{التفاصيل}', t.details), '{الاسم}', w.name)
        from private.wa_missed_teachers(p_days) t join private.wa_staff() w on w.user_id = t.user_id
       where t.user_id = any (p_users) order by w.name;
  elsif p_audience = 'staff' then
    return query
      select w.user_id, '{}'::uuid[], w.name, private.recipient_wa_phone(w.user_id), false,
             replace(replace(v_text, '{المركز}', coalesce(nullif(array_to_string(w.centers, '، '), ''), 'الأكاديمية')), '{الاسم}', w.name)
        from private.wa_staff() w where w.user_id = any (p_users) order by w.name;
  else
    return query
      with st as (
        select w.student_id, w.name, string_agg(distinct w.circle, ' و') as circles, string_agg(distinct w.center, '، ') as centers,
               private.guardian_wa_phone(w.student_id) as phone,
               exists (select 1 from public.student_details d where d.student_id = w.student_id and d.guardian_phone is null and d.whatsapp is not null) as own
          from private.wa_students() w
         where w.student_id = any (p_students) and not private.guardian_wa_opted_out(w.student_id)
         group by w.student_id, w.name),
      fam as (
        select array_agg(st.student_id order by st.name) as ids, string_agg(st.name, ' و' order by st.name) as names, min(st.phone) as phone, bool_or(st.own) as own,
               (select string_agg(distinct c, ' و') from unnest(array_agg(st.circles)) c) as circles,
               (select string_agg(distinct c, '، ') from unnest(array_agg(st.centers)) c) as centers
          from st group by coalesce(st.phone, st.student_id::text))
      select null::uuid, f.ids, f.names, f.phone, f.own,
             replace(replace(replace(v_text, '{المركز}', f.centers), '{الحلقة}', f.circles), '{الاسم}', f.names)
        from fam f order by f.names;
  end if;
end
$$;

create function private.wa_preview(p_audience text, p_users uuid[], p_students uuid[], p_body text, p_days int) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with m as materialized (select * from private.wa_compose(p_audience, p_users, p_students, p_body, p_days))
  select jsonb_build_object(
    'count', (select count(*) from m where phone is not null),
    'no_phone', coalesce((select jsonb_agg(name order by name) from m where phone is null), '[]'::jsonb),
    'own_phone', coalesce((select jsonb_agg(name order by name) from m where own_phone), '[]'::jsonb),
    'opted_out', case when p_audience = 'guardians' then (select count(*) from unnest(coalesce(p_students, '{}')) s where private.guardian_wa_opted_out(s)) else 0 end,
    'names', coalesce((select jsonb_agg(name order by name) from m where phone is not null), '[]'::jsonb),
    'sample_name', (select name from m order by phone is null, name limit 1),
    'sample', (select body from m order by phone is null, name limit 1))
$$;

-- ---------------------------------------------------------------- الإرسال
create function private.wa_send(p_id uuid, p_title text, p_audience text, p_users uuid[], p_students uuid[], p_body text, p_days int) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare v_n int; v_new uuid;
begin
  perform private.wa_centers();
  if p_id is null or p_title is null or char_length(btrim(p_title)) not between 2 and 120 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;
  perform private.wa_check_text(p_audience, p_body);
  insert into public.wa_campaigns (id, title, body, audience, created_by)
  values (p_id, btrim(p_title), btrim(p_body), p_audience, (select auth.uid())) on conflict (id) do nothing returning id into v_new;
  if v_new is null then
    -- ضغطة ثانية أو إعادة محاولة: لا إرسال جديد
    if not exists (select 1 from public.wa_campaigns where id = p_id and created_by = (select auth.uid())) then perform private.raise_error('not_found'); end if;
    return jsonb_build_object('campaign', p_id, 'duplicate', true, 'messages', '[]'::jsonb);
  end if;
  insert into public.wa_messages (campaign_id, user_id, student_ids, name, phone, body, status, error, batch, attempts, claimed_at)
  select p_id, c.user_id, c.student_ids, c.name, c.phone, c.body,
         case when c.phone is null then 'nophone' else 'pending' end,
         case when c.phone is null then case when p_audience = 'guardians' then 'لا رقم لولي الأمر' else 'لا رقم واتساب' end end,
         case when c.phone is not null then 'W' || replace(p_id::text, '-', '') || '-' || (row_number() over (partition by c.phone is null order by c.name) - 1) / 500 end,
         case when c.phone is null then 0 else 1 end, case when c.phone is not null then now() end
    from private.wa_compose(p_audience, p_users, p_students, p_body, p_days) c;
  get diagnostics v_n = row_count;
  if v_n = 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'whatsapp_no_recipients')); end if;
  return jsonb_build_object('campaign', p_id, 'duplicate', false,
    'no_phone', (select count(*) from public.wa_messages where campaign_id = p_id and status = 'nophone'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'phone', phone, 'text', body, 'batch', batch) order by batch, name)
                            from public.wa_messages where campaign_id = p_id and status = 'pending'), '[]'::jsonb));
end
$$;

-- من يرى الرسالة ويعيدها: صاحب النطاق العام، أو من أرسلها
create function private.wa_mine(p_created_by uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select private.wa_global() or p_created_by = (select auth.uid()) $$;

-- إعادة ما فشل فعلاً (لا «غير مؤكدة») خلال 7 أيام، بالرقم الحالي لصاحبها، ودفعة جديدة
create function private.wa_retry(p_ids uuid[]) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare v_batch text := 'R' || replace(gen_random_uuid()::text, '-', ''); v jsonb;
begin
  perform private.wa_centers();
  if coalesce(cardinality(p_ids), 0) not between 1 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  with ok as (
    select m.id, case when m.user_id is not null then private.recipient_wa_phone(m.user_id) else private.guardian_wa_phone(m.student_ids[1]) end as phone
      from public.wa_messages m join public.wa_campaigns c on c.id = m.campaign_id
     where m.id = any (p_ids) and m.status in ('failed', 'rejected', 'nophone') and m.created_at > now() - interval '7 days'
       and c.audience <> 'sign' and private.wa_mine(c.created_by)
       and not exists (select 1 from unnest(m.student_ids) s where private.guardian_wa_opted_out(s))),
  up as (
    update public.wa_messages m set status = 'pending', phone = ok.phone, batch = v_batch, attempts = m.attempts + 1, error = null, claimed_at = now()
      from ok where m.id = ok.id and ok.phone is not null and m.status in ('failed', 'rejected', 'nophone')
    returning m.id, m.phone, m.body, m.batch)
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'phone', phone, 'text', body, 'batch', batch)), '[]'::jsonb) into v from up;
  return jsonb_build_object('messages', v);
end
$$;

-- فُتحت الرسالة في واتساب يدوياً: لا يُعرف هل ضُغط «إرسال»
create function private.wa_mark_opened(p_id uuid) returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.wa_centers();
  update public.wa_messages m set status = 'opened', error = null, sent_at = now()
    from public.wa_campaigns c
   where m.id = p_id and c.id = m.campaign_id and private.wa_mine(c.created_by) and m.status in ('failed', 'rejected') and m.phone is not null;
  if not found then perform private.raise_error('not_found'); end if;
end
$$;

-- ---------------------------------------------------------------- نتائج الخدمة (دور الخدمة)
create function private.wa_result(p_batch text, p_rejected jsonb, p_error text, p_unconfirmed boolean) returns void
language sql volatile security definer set search_path = ''
as $$
  update public.wa_messages m set
    status = case when p_error is not null and coalesce(p_unconfirmed, false) then 'unconfirmed' when p_error is not null then 'failed'
                  when x.reason is not null then 'rejected' else 'queued' end,
    error = left(coalesce(p_error, x.reason), 300),
    sent_at = case when p_error is null and x.reason is null then now() end
  from (select b.id, (select r ->> 'reason' from jsonb_array_elements(coalesce(p_rejected, '[]'::jsonb)) r where r ->> 'externalId' = b.id::text limit 1) as reason
          from public.wa_messages b where b.batch = p_batch) x
  where m.id = x.id and m.batch = p_batch and m.status = 'pending'
$$;

-- الدفعات التي تُسأل عنها الخدمة، ومعها دفعات الكتب (letter)
create function private.wa_open_batches() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('batch', batch, 'letter', letter)), '[]'::jsonb) from (
    select batch, letter from (
      select m.batch, null::uuid as letter, max(m.claimed_at) as at, bool_or(m.status in ('unconfirmed', 'pending')) as urgent from public.wa_messages m
       where m.batch is not null and m.claimed_at > now() - interval '7 days'
         and (m.status in ('queued', 'sending', 'sent', 'unconfirmed') or (m.status = 'pending' and m.claimed_at < now() - interval '2 minutes'))
       group by m.batch
      union all
      select r.wa_batch, r.letter_id, max(r.wa_sent_at), false from public.letter_recipients r
       where r.wa_batch is not null and r.wa_status in ('pending', 'queued', 'sending', 'sent') and r.wa_sent_at > now() - interval '7 days'
       group by r.wa_batch, r.letter_id) a
    order by urgent desc, at desc limit 40) b
$$;

create function private.wa_sync(p_batch text, p_messages jsonb) returns int
language plpgsql volatile security definer set search_path = ''
as $$
declare v int;
begin
  update public.wa_messages m set status = x.status, delivered_at = coalesce(x.delivered_at, m.delivered_at), sent_at = coalesce(m.sent_at, x.sent_at, m.claimed_at), error = left(x.error, 300)
    from (select j ->> 'externalId' as id, j ->> 'status' as status, (j ->> 'deliveredAt')::timestamptz as delivered_at, (j ->> 'sentAt')::timestamptz as sent_at, nullif(j ->> 'error', '') as error
            from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) j
           where j ->> 'status' in ('queued', 'sending', 'sent', 'delivered', 'read', 'failed', 'cancelled')) x
   where m.batch = p_batch and m.id::text = x.id and m.status not in ('rejected', 'opened') and m.status is distinct from x.status;
  get diagnostics v = row_count;
  -- الدفعة عند الخدمة وليست الرسالة فيها: لم تقبلها
  update public.wa_messages m set status = 'failed', error = 'لم تقبلها خدمة الواتساب'
   where m.batch = p_batch and m.status in ('unconfirmed', 'pending') and m.claimed_at < now() - interval '3 minutes'
     and not exists (select 1 from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) j where j ->> 'externalId' = m.id::text);
  return v;
end
$$;

-- الخدمة لا تعرف الدفعة: لم تصلها، فيجوز إعادة إرسالها. وقبل 3 دقائق قد تكون الخدمة ما زالت تستلمها
create function private.wa_missing(p_batch text) returns void
language sql volatile security definer set search_path = ''
as $$
  update public.wa_messages set status = 'failed', error = 'لم تصل إلى خدمة الواتساب'
   where batch = p_batch and status in ('unconfirmed', 'pending') and claimed_at < now() - interval '3 minutes'
$$;

-- طلب توقيع كتاب (D214): يُسجَّل قبل إرساله. يعيد معرّف رسالة كل موقّع
create function private.wa_log_sign(p_letter uuid, p_sender uuid, p_batch text, p_messages jsonb) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare v_id uuid := gen_random_uuid(); v jsonb;
begin
  insert into public.wa_campaigns (id, title, body, audience, letter_id, created_by)
  select v_id, left('طلب توقيع: ' || l.title, 120), 'طلب توقيع', 'sign', l.id, p_sender from public.letters l where l.id = p_letter;
  with ins as (
    insert into public.wa_messages (campaign_id, user_id, name, phone, body, status, batch, attempts, claimed_at)
    select v_id, (x ->> 'user_id')::uuid, x ->> 'name', x ->> 'phone', x ->> 'text', 'pending', p_batch, 1, now() from jsonb_array_elements(p_messages) x
    returning id, user_id)
  select coalesce(jsonb_object_agg(user_id, id), '{}'::jsonb) into v from ins;
  return v;
end
$$;

-- ---------------------------------------------------------------- الأرشيف
create function private.wa_archive(p_days int, p_status text, p_source text, p_q text, p_limit int, p_offset int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_global boolean;
  v_since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 366));
  v_q text := nullif(btrim(p_q), '');
  v_docs boolean := private.can_manage_documents('circular');
begin
  perform private.wa_centers();
  v_global := private.wa_global();
  return (
    with src as (
      select m.id::text as id, case c.audience when 'sign' then 'letters' else 'manual' end as source, m.created_at as at, m.name, c.title, m.body, m.phone, m.status, m.error,
             s.full_name as sender, c.audience <> 'sign' and m.created_at > now() - interval '7 days' and (m.user_id is not null or cardinality(m.student_ids) > 0) as retry
        from public.wa_messages m join public.wa_campaigns c on c.id = m.campaign_id join public.profiles s on s.id = c.created_by
       where m.created_at >= v_since and (v_global or c.created_by = (select auth.uid()))
         and (c.audience <> 'sign' or v_docs or c.created_by = (select auth.uid()))
      union all
      select r.letter_id || ':' || r.user_id, 'letters', r.wa_sent_at, private.wa_named(p.full_name, p.honorific),
             case l.kind when 'circular' then 'تعميم: ' when 'minutes' then 'محضر: ' when 'warning' then 'تنبيه: ' when 'attention' then 'لفت نظر: ' else 'كتاب: ' end || l.title,
             null, private.recipient_wa_phone(r.user_id), r.wa_status, r.wa_error, s.full_name, false
        from public.letter_recipients r join public.letters l on l.id = r.letter_id join public.profiles p on p.id = r.user_id left join public.profiles s on s.id = r.wa_sent_by
       where v_global and r.wa_status is not null and r.wa_sent_at >= v_since and (v_docs or l.created_by = (select auth.uid()))
      union all
      select coalesce(q.message_id, q.id)::text, 'exams', max(coalesce(q.sent_at, q.created_at)), min(private.wa_named(p.full_name, p.honorific)),
             string_agg(distinct q.title, '، '), string_agg(distinct coalesce(q.body, q.title), E'\n'), min(q.phone), min(q.status), min(q.error), null, false
        from public.staff_wa_queue q join public.profiles p on p.id = q.user_id
       where v_global and q.created_at >= v_since group by coalesce(q.message_id, q.id)
      union all
      select g.id::text, 'summary', coalesce(g.sent_at, g.due_at), p.full_name, 'ملخص تقدم الطالب ' || to_char(g.work_date, 'DD/MM/YYYY'), null, g.phone, g.status, g.error, null, false
        from public.guardian_wa_queue g join public.students st on st.id = g.student_id join public.profiles p on p.id = st.profile_id
       where v_global and coalesce(g.sent_at, g.due_at) >= v_since
      union all
      select j.id::text, 'learning', coalesce(j.last_attempt, j.due_at), coalesce(p.full_name, 'معلم اللقاء'),
             case j.kind when 'subscription' then 'تأكيد اشتراك التعلّم الإلكتروني' else 'تذكير بلقاء إلكتروني' end, null, j.last_phone,
             case j.status when 'accepted' then 'sent' else j.status end, null, null, false
        from private.learning_whatsapp_jobs j left join public.students st on st.id = j.student_id left join public.profiles p on p.id = st.profile_id
       where v_global and j.due_at <= now() and coalesce(j.last_attempt, j.due_at) >= v_since),
    a as materialized (
      select src.*, case when status in ('sent', 'delivered', 'read') then 'sent' when status in ('pending', 'queued', 'sending', 'unconfirmed') then 'waiting'
                         when status in ('failed', 'rejected', 'nophone') then 'failed' else status end as grp
        from src
       where (p_source is null or source = p_source)
         and (v_q is null or strpos(lower(name || ' ' || title), lower(v_q)) > 0)),
    f as (select * from a where case when p_status is null then grp <> 'cancelled' else grp = p_status end),
    pg as (select * from f order by at desc, id limit least(greatest(coalesce(p_limit, 50), 1), 200) offset greatest(coalesce(p_offset, 0), 0))
    select jsonb_build_object(
      'counts', (select jsonb_build_object('all', count(*) filter (where grp <> 'cancelled'), 'sent', count(*) filter (where grp = 'sent'), 'waiting', count(*) filter (where grp = 'waiting'),
                                           'failed', count(*) filter (where grp = 'failed'), 'opened', count(*) filter (where grp = 'opened')) from a),
      'total', (select count(*) from f),
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'source', source, 'at', at, 'name', name, 'title', title, 'body', body, 'phone', phone,
                                                             'status', status, 'error', error, 'sender', sender, 'retry', retry and grp = 'failed') order by at desc, id) from pg), '[]'::jsonb)));
end
$$;

-- ---------------------------------------------------------------- القوالب
create function private.wa_templates_list() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.wa_centers();
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'code', t.code, 'title', t.title, 'body', t.body,
             'updated_by', (select p.full_name from public.profiles p where p.id = t.updated_by)) order by t.sort, t.created_at) from public.wa_templates t), '[]'::jsonb);
end
$$;

create function private.wa_save_template(p_id uuid, p_title text, p_body text) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare v uuid;
begin
  if not private.wa_global() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'whatsapp.send')); end if;
  if p_title is null or char_length(btrim(p_title)) not between 2 and 120 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;
  perform private.wa_check_text('template', p_body);
  if p_id is null then
    insert into public.wa_templates (title, body, updated_by) values (btrim(p_title), btrim(p_body), (select auth.uid())) returning id into v;
  else
    update public.wa_templates set title = btrim(p_title), body = btrim(p_body), updated_at = now(), updated_by = (select auth.uid()) where id = p_id returning id into v;
    if v is null then perform private.raise_error('not_found'); end if;
  end if;
  return v;
end
$$;

create function private.wa_delete_template(p_id uuid) returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  if not private.wa_global() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'whatsapp.send')); end if;
  delete from public.wa_templates where id = p_id and code is null;
  if not found then perform private.raise_error('not_found'); end if;
end
$$;

-- ---------------------------------------------------------------- حذف الطالب نهائياً (D233): تُمحى بياناته من الرسائل
do $do$
declare v_def text := pg_get_functiondef('private.erase_student(uuid)'::regprocedure);
        v_at text := 'delete from public.guardian_wa_queue where student_id = s.id;';
begin
  if strpos(v_def, v_at) = 0 then raise exception 'erase_student: موضع التعديل غير موجود'; end if;
  -- student_ids فارغة ولو بقي أخ: لا نص يُعاد إرساله
  execute replace(v_def, v_at, v_at || $x$
  update public.wa_messages set name = 'طالب محذوف', phone = null, body = 'حُذف النص مع بيانات الطالب', error = null, student_ids = '{}'
   where student_ids @> array[s.id];$x$);
end
$do$;

-- ---------------------------------------------------------------- الواجهة العامة
create function public.wa_unrecorded(p_days int default 7) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_unrecorded(p_days) $$;
create function public.wa_staff_options() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_staff_options() $$;
create function public.wa_circle_options() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_circle_options() $$;
create function public.wa_circle_students(p_circles uuid[]) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_circle_students(p_circles) $$;
create function public.wa_preview(p_audience text, p_users uuid[], p_students uuid[], p_body text, p_days int default 7) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_preview(p_audience, p_users, p_students, p_body, p_days) $$;
create function public.wa_send(p_id uuid, p_title text, p_audience text, p_users uuid[], p_students uuid[], p_body text, p_days int default 7) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.wa_send(p_id, p_title, p_audience, p_users, p_students, p_body, p_days) $$;
create function public.wa_retry(p_ids uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.wa_retry(p_ids) $$;
create function public.wa_mark_opened(p_id uuid) returns void
language sql volatile security invoker set search_path = '' as $$ select private.wa_mark_opened(p_id) $$;
create function public.wa_archive(p_days int default 30, p_status text default null, p_source text default null, p_q text default null, p_limit int default 50, p_offset int default 0) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_archive(p_days, p_status, p_source, p_q, p_limit, p_offset) $$;
create function public.wa_templates_list() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_templates_list() $$;
create function public.wa_save_template(p_id uuid, p_title text, p_body text) returns uuid
language sql volatile security invoker set search_path = '' as $$ select private.wa_save_template(p_id, p_title, p_body) $$;
create function public.wa_delete_template(p_id uuid) returns void
language sql volatile security invoker set search_path = '' as $$ select private.wa_delete_template(p_id) $$;
create function public.admin_wa_result(p_batch text, p_rejected jsonb, p_error text, p_unconfirmed boolean) returns void
language sql volatile security invoker set search_path = '' as $$ select private.wa_result(p_batch, p_rejected, p_error, p_unconfirmed) $$;
create function public.admin_wa_open_batches() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.wa_open_batches() $$;
create function public.admin_wa_sync(p_batch text, p_messages jsonb) returns int
language sql volatile security invoker set search_path = '' as $$ select private.wa_sync(p_batch, p_messages) $$;
create function public.admin_wa_missing(p_batch text) returns void
language sql volatile security invoker set search_path = '' as $$ select private.wa_missing(p_batch) $$;
create function public.admin_wa_log_sign(p_letter uuid, p_sender uuid, p_batch text, p_messages jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.wa_log_sign(p_letter, p_sender, p_batch, p_messages) $$;

do $do$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where (n.nspname in ('private', 'public') and p.proname like 'wa\_%') or (n.nspname = 'public' and p.proname like 'admin\_wa\_%')
               or (n.nspname = 'private' and p.proname = 'finished_course_ids') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end
$do$;
grant execute on function private.wa_unrecorded(int), private.wa_staff_options(), private.wa_circle_options(), private.wa_circle_students(uuid[]),
  private.wa_preview(text, uuid[], uuid[], text, int), private.wa_send(uuid, text, text, uuid[], uuid[], text, int), private.wa_retry(uuid[]), private.wa_mark_opened(uuid),
  private.wa_archive(int, text, text, text, int, int), private.wa_templates_list(), private.wa_save_template(uuid, text, text), private.wa_delete_template(uuid),
  public.wa_unrecorded(int), public.wa_staff_options(), public.wa_circle_options(), public.wa_circle_students(uuid[]),
  public.wa_preview(text, uuid[], uuid[], text, int), public.wa_send(uuid, text, text, uuid[], uuid[], text, int), public.wa_retry(uuid[]), public.wa_mark_opened(uuid),
  public.wa_archive(int, text, text, text, int, int), public.wa_templates_list(), public.wa_save_template(uuid, text, text), public.wa_delete_template(uuid) to authenticated;
grant execute on function private.wa_result(text, jsonb, text, boolean), private.wa_open_batches(), private.wa_sync(text, jsonb), private.wa_missing(text), private.wa_log_sign(uuid, uuid, text, jsonb),
  public.admin_wa_result(text, jsonb, text, boolean), public.admin_wa_open_batches(), public.admin_wa_sync(text, jsonb), public.admin_wa_missing(text), public.admin_wa_log_sign(uuid, uuid, text, jsonb) to service_role;
notify pgrst, 'reload schema';
