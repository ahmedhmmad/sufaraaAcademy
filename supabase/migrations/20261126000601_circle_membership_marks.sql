-- D189 (spec/81، بطلب المالك 2026-11-26): علامات أحوال الطلاب وتشكّل الحلقة في التقرير الشهري.
-- لكل طالب في الحلقة خلال الشهر: كيف دخلها (مستمر، جديد، منتقل من حلقة في المركز، منتقل من مركز آخر، عائد إليها)
-- وكيف خرج منها إن خرج (انتقل منها، انقطع)، وملخص حركة الحلقة (العدد أول الشهر وآخره، ونسبة الثبات، والتكرار).
-- الحساب من سجل التسجيلات وحده (enrollments لا تُحذف عند النقل: يُغلق القديم ويُفتح جديد، D103/D154)، بلا جداول جديدة.

-- نافذة النقل: تسجيل سابق انتهى قبل بدء هذا بـ31 يوماً على الأكثر يُعدّ انتقالاً منه (والأقدم ليس انتقالاً)
create function private.circle_month_membership(p_circle uuid, p_from date, p_to date)
returns table (student_id uuid, kind_in text, from_place text, kind_out text, to_place text, studied_elsewhere boolean)
language sql stable security definer set search_path = ''
as $$
  with en as (   -- تسجيلات الحلقة المتقاطعة مع الشهر
    select e.* from public.enrollments e
    where e.circle_id = p_circle and e.start_date <= p_to and (e.end_date is null or e.end_date >= p_from)
  ),
  st as (
    select x.student_id,
           (array_agg(x.id order by x.start_date, x.created_at))[1] as first_id,
           bool_or(x.end_date is null or x.end_date > p_to) as stays,
           (array_agg(x.id order by x.end_date desc nulls first))[1] as last_id
    from en x group by x.student_id
  )
  select st.student_id,
    case
      when f.start_date < p_from then 'continuing'
      when exists (select 1 from public.enrollments o where o.student_id = st.student_id and o.circle_id = p_circle
                     and o.id <> f.id and o.start_date <= f.start_date and o.end_date is not null and o.end_date <= f.start_date) then 'returning'
      when tr.id is not null then case when tr.center_id <> f.center_id then 'from_center' else 'from_circle' end
      when s.joined_at >= p_from then 'new'
      else 'joined'   -- طالب قديم في الأكاديمية بدأ تسجيله هنا هذا الشهر (المستورَدون مثلاً): يُعامل مستمراً بقرار المالك
    end,
    case when f.start_date >= p_from and tr.id is not null
              and not exists (select 1 from public.enrollments o where o.student_id = st.student_id and o.circle_id = p_circle
                                and o.id <> f.id and o.start_date <= f.start_date and o.end_date is not null and o.end_date <= f.start_date)
         then case when tr.center_id <> f.center_id then (select ce.name from public.centers ce where ce.id = tr.center_id)
                   else (select ci.name from public.circles ci where ci.id = tr.circle_id) end end,
    case when st.stays then null when nx.id is not null then 'transferred' else 'left' end,
    case when not st.stays and nx.id is not null
         then case when nx.center_id <> l.center_id then (select ce.name from public.centers ce where ce.id = nx.center_id)
                   else (select ci.name from public.circles ci where ci.id = nx.circle_id) end end,
    exists (select 1 from public.enrollments o where o.student_id = st.student_id and o.circle_id <> p_circle and o.start_date < f.start_date)
  from st
  join public.enrollments f on f.id = st.first_id
  join public.enrollments l on l.id = st.last_id
  join public.students s on s.id = st.student_id
  -- آخر تسجيل في حلقة أخرى انتهى قُبيل بدء تسجيله هنا
  left join lateral (
    select o.* from public.enrollments o
    where o.student_id = st.student_id and o.circle_id <> p_circle and o.end_date is not null
      and o.start_date <= f.start_date and o.end_date between f.start_date - 31 and f.start_date
    order by o.end_date desc, o.created_at desc limit 1
  ) tr on true
  -- أول تسجيل في حلقة أخرى بدأ عند خروجه منها أو بُعيده
  left join lateral (
    select o.* from public.enrollments o
    where not st.stays and o.student_id = st.student_id and o.circle_id <> p_circle
      and o.start_date between l.end_date and l.end_date + 31
    order by o.start_date, o.created_at limit 1
  ) nx on true
$$;

-- ملخص الحركة: أول الشهر + الداخلون − الخارجون = آخر الشهر، والثبات من طلاب آخر الشهر السابق
create function private.circle_month_movement(p_circle uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'start', count(*) filter (where m.kind_in in ('continuing', 'joined')),
    'new', count(*) filter (where m.kind_in = 'new'),
    'from_circle', count(*) filter (where m.kind_in = 'from_circle'),
    'from_center', count(*) filter (where m.kind_in = 'from_center'),
    'returning', count(*) filter (where m.kind_in = 'returning'),
    'transferred', count(*) filter (where m.kind_out = 'transferred'),
    'left', count(*) filter (where m.kind_out = 'left'),
    'end', count(*) filter (where m.kind_out is null),
    'prev', count(*) filter (where m.kind_in = 'continuing'),
    'retained', count(*) filter (where m.kind_in = 'continuing' and m.kind_out is null),
    'studied_elsewhere', count(*) filter (where m.studied_elsewhere)
  )
  from private.circle_month_membership(p_circle, p_from, p_to) m
$$;

revoke all on function private.circle_month_membership(uuid, date, date), private.circle_month_movement(uuid, date, date) from public, anon, authenticated;

-- تصدير الشهر: علامة لكل صف و«movement» للملخص. استبدال في نص الدالة القائم (كما في D171) فلا يُفقد ما عُدّل فيها
do $patch$
declare
  v_def text;
  v_n int;
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'get_circle_month_export' and n.nspname = 'private';
  if v_def is null then raise exception 'D189: private.get_circle_month_export غير موجودة'; end if;

  select count(*) into v_n from regexp_matches(v_def, '''student_id'', s\.id,', 'g');
  if v_n <> 1 then raise exception 'D189: موضع student_id في التصدير % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, '''student_id'', s.id,',
    '''student_id'', s.id, ''membership'', (select jsonb_build_object(''in'', m.kind_in, ''from'', m.from_place, ''out'', m.kind_out, ''to'', m.to_place) from private.circle_month_membership(c.id, v_from, v_to) m where m.student_id = s.id),');

  select count(*) into v_n from regexp_matches(v_def, '''rows'', coalesce\(\(', 'g');
  if v_n <> 1 then raise exception 'D189: موضع rows في التصدير % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, '''rows'', coalesce((', '''movement'', private.circle_month_movement(c.id, v_from, v_to), ''rows'', coalesce((');

  execute v_def;
end
$patch$;
