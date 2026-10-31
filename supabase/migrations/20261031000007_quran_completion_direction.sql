-- D78: إتمام القرآن = الأجزاء الثلاثون كلها، ودعم اتجاهي الحفظ (تصاعدي وتنازلي) (مراجعة 2026-10-31)
-- كان التقدم يسير من start_juz صعوداً ويتوقف عند الجزء 30، و«أتم القرآن» في التقرير الشهري = تأكيد الجزء 30؛
-- فالطالب الذي بدأ من الجزء 26 «يختم» بعد خمسة أجزاء، ولا دعم لمن يحفظ من جزء عمّ نزولاً.
-- الآن:
--   * لكل طالب اتجاه (direction): asc (1 ← 30) أو desc (30 ← 1)، ونقطة بداية start_juz. التسلسل يدور على الأجزاء الثلاثين كلها:
--     تصاعدي من 26: 26..30 ثم 1..25؛ تنازلي من 30: 30..1؛ تنازلي من 5: 5..1 ثم 30..6.
--   * الإتمام الآلي مع ترحيل الفائض (D53) لكل أجزاء التسلسل إلا آخرها (الختم)، فيؤكده المعلم يدوياً كما كان.
--   * حد الجزء بحسب رقمه: الجزء 30 بحد last_juz_quarters (24 صفحة)، والباقي juz_quarters (D52).
--   * completed_quran = تأكيد الأجزاء الثلاثين كلها (مميَّزة، غير موسومة بعدم الاتساق)، ويُحفظ في student_progress مع عددها.
--   * التقرير الشهري يأخذ completed_quran من هذه القاعدة. التقارير المعتمدة لا يُعاد حسابها (كما في D75).
-- ويُصلح هنا أيضاً بناء التقرير الشهري المتزامن لأول مرة (كان أحدهما يفشل بخطأ داخلي).

alter table public.student_progress
  add column direction text not null default 'asc' check (direction in ('asc', 'desc')),
  add column juz_completed_count smallint not null default 0,
  add column completed_quran boolean not null default false;

-- الجزء في الموضع k (من 0) من تسلسل الطالب
create function private.juz_at(p_start int, p_direction text, p_k int) returns smallint
language sql immutable set search_path = ''
as $$
  select (case when p_direction = 'desc' then ((p_start - 1 - p_k) % 30 + 30) % 30 else (p_start - 1 + p_k) % 30 end + 1)::smallint
$$;

-- موضع الجزء في تسلسل الطالب (0..29)
create function private.juz_position(p_start int, p_direction text, p_juz int) returns int
language sql immutable set search_path = ''
as $$
  select case when p_direction = 'desc' then ((p_start - p_juz) % 30 + 30) % 30 else ((p_juz - p_start) % 30 + 30) % 30 end
$$;

create function private.student_completed_quran(p_student uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select (select count(distinct c.juz) from public.student_juz_completions c where c.student_id = p_student and not c.inconsistent) = 30
$$;

revoke all on function private.juz_at(int, text, int), private.juz_position(int, text, int), private.student_completed_quran(uuid)
  from public, anon, authenticated;

create or replace function private.recompute_student_progress(p_student uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_limit int;
  v_base_limit int;
  v_last_limit int;
  v_start smallint;
  v_dir text;
  v_total_new int;
  v_total_rev int;
  v_last date;
  v_k int;
  v_last_at int;
  v_last_carry int;
  v_in_juz int;
  v_cur smallint;
  v_by uuid;
  v_done int;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  v_base_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  if v_base_limit is null or v_base_limit < 1 then v_base_limit := 80; end if;
  v_last_limit := coalesce((select (settings ->> 'last_juz_quarters')::int from public.centers where id = s.home_center_id), 96);
  if v_last_limit is null or v_last_limit < 1 then v_last_limit := 96; end if;
  select coalesce(start_juz, 1), coalesce(direction, 'asc') into v_start, v_dir from public.student_progress where student_id = p_student;
  v_start := coalesce(v_start, 1);
  v_dir := coalesce(v_dir, 'asc');

  select coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
         coalesce(sum(quarters) filter (where kind = 'review'), 0),
         max(work_date) filter (where kind in ('new_memorization', 'review'))
    into v_total_new, v_total_rev, v_last
  from public.student_work where student_id = p_student and voided_at is null;

  loop
    select count(*) into v_k from public.student_juz_completions where student_id = p_student;
    if v_k > 0 then
      -- آخر إتمام في تسلسل الطالب (بالموضع لا برقم الجزء: التنازلي ينقص، والتسلسل يدور)
      select c.at_total_quarters, c.carry_quarters into v_last_at, v_last_carry
      from public.student_juz_completions c where c.student_id = p_student
      order by private.juz_position(v_start, v_dir, c.juz) desc limit 1;
      v_in_juz := v_last_carry + greatest(v_total_new - v_last_at, 0);
    else
      v_in_juz := v_total_new;
    end if;
    v_cur := private.juz_at(v_start, v_dir, least(v_k, 29));
    v_limit := case when v_cur = 30 then v_last_limit else v_base_limit end;
    -- آخر أجزاء التسلسل (الختم) يؤكده المعلم يدوياً؛ وبعد الثلاثين لا شيء
    exit when v_k >= 29 or v_in_juz < v_limit;
    v_by := coalesce((select auth.uid()),
                     (select w.entered_by from public.student_work w where w.student_id = p_student order by w.created_at desc limit 1),
                     s.profile_id);
    insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
    values (p_student, s.home_center_id, v_cur, v_total_new, v_in_juz - v_limit, v_by);
  end loop;

  update public.student_juz_completions set inconsistent = (at_total_quarters > v_total_new) where student_id = p_student;
  select count(distinct juz) into v_done from public.student_juz_completions where student_id = p_student;

  insert into public.student_progress as sp (student_id, center_id, start_juz, direction, total_new_quarters, total_review_quarters, current_juz,
                                             quarters_in_current_juz, juz_limit_quarters, juz_completion_pending, last_work_date, recomputed_at,
                                             juz_completed_count, completed_quran)
  values (p_student, s.home_center_id, v_start, v_dir, v_total_new, v_total_rev, v_cur, v_in_juz, v_limit,
          v_k < 30 and v_in_juz >= v_limit, v_last, now(), v_done, private.student_completed_quran(p_student))
  on conflict (student_id) do update set
    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,
    total_review_quarters = excluded.total_review_quarters, current_juz = excluded.current_juz,
    quarters_in_current_juz = excluded.quarters_in_current_juz, juz_limit_quarters = excluded.juz_limit_quarters,
    juz_completion_pending = excluded.juz_completion_pending, last_work_date = excluded.last_work_date, recomputed_at = excluded.recomputed_at,
    juz_completed_count = excluded.juz_completed_count, completed_quran = excluded.completed_quran;
end
$$;

-- تأكيد إتمام الجزء الأخير من التسلسل (الختم): كان يفترض أن الأخير هو الجزء 30
create or replace function private.confirm_juz_completion(p_student uuid, p_carry_quarters int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  sp public.student_progress;
  v_excess int;
begin
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('juz.confirm_completion', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'juz.confirm_completion'));
  end if;
  perform private.recompute_student_progress(p_student);
  select * into sp from public.student_progress where student_id = p_student for update;
  if (select count(*) from public.student_juz_completions where student_id = p_student) >= 30 then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'juz_already_confirmed'));
  end if;
  if not sp.juz_completion_pending then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'juz_not_complete'));
  end if;
  v_excess := sp.quarters_in_current_juz - sp.juz_limit_quarters;
  if p_carry_quarters is null or p_carry_quarters < 0 or p_carry_quarters > v_excess then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('carry_quarters'), 'max', v_excess));
  end if;
  begin
    insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
    values (p_student, sp.center_id, sp.current_juz, sp.total_new_quarters, p_carry_quarters, (select auth.uid()));
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'juz_already_confirmed'));
  end;
  perform private.recompute_student_progress(p_student);
  return (select to_jsonb(x) from public.student_progress x where x.student_id = p_student);
end
$$;

-- نقطة البداية والاتجاه: قبل أي إتمام فقط (كما كانت نقطة البداية)
drop function public.set_student_start_juz(uuid, int);
drop function private.set_student_start_juz(uuid, int);

create function private.set_student_start_juz(p_student uuid, p_juz int, p_direction text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_dir text;
begin
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('plans.manage', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'plans.manage'));
  end if;
  v_dir := coalesce(p_direction, (select direction from public.student_progress where student_id = p_student), 'asc');
  if p_juz is null or p_juz not between 1 and 30 or v_dir not in ('asc', 'desc') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('juz', 'direction')));
  end if;
  if exists (select 1 from public.student_juz_completions where student_id = p_student) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'juz_completions_exist'));
  end if;
  insert into public.student_progress (student_id, center_id, start_juz, direction, current_juz)
  values (p_student, s.home_center_id, p_juz, v_dir, p_juz)
  on conflict (student_id) do update set start_juz = excluded.start_juz, direction = excluded.direction;
  perform private.recompute_student_progress(p_student);
  return (select to_jsonb(x) from public.student_progress x where x.student_id = p_student);
end
$$;
create function public.set_student_start_juz(p_student uuid, p_juz int, p_direction text default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.set_student_start_juz(p_student, p_juz, p_direction) $$;
revoke all on function private.set_student_start_juz(uuid, int, text), public.set_student_start_juz(uuid, int, text) from public, anon;
grant execute on function private.set_student_start_juz(uuid, int, text), public.set_student_start_juz(uuid, int, text) to authenticated;

-- التقرير الشهري: «أتم القرآن» = الأجزاء الثلاثون كلها؛ والبناء المتزامن لأول مرة لا يفشل
create or replace function private.build_monthly_report(p_circle uuid, p_period date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  r public.monthly_reports;
  v_start date;
  v_end date;
  v_teacher uuid := (select auth.uid());
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  if p_period is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period'))); end if;
  v_start := date_trunc('month', p_period)::date;
  v_end := (v_start + interval '1 month')::date;

  -- الإنشاء أولاً بلا تعارض (طلبان متزامنان: أحدهما ينشئ، والآخر ينتظره ثم يحدّث المسودة نفسها)
  insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
  values (p_circle, c.center_id, coalesce(
            (select ct.user_id from public.circle_teachers ct where ct.circle_id = p_circle and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
            v_teacher), v_start)
  on conflict (circle_id, period) do nothing;
  select * into r from public.monthly_reports where circle_id = p_circle and period = v_start for update;
  if r.status = 'approved' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved'));
  end if;

  insert into public.monthly_report_rows (report_id, student_id, new_quarters, review_quarters, attendance_days, completed_quran)
  select r.id, e.student_id,
    coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = p_circle
              and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0),
    coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = p_circle
              and w.kind = 'review' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0),
    (select count(*) from public.student_attendance a where a.student_id = e.student_id and a.circle_id = p_circle
       and a.status in ('present', 'late') and a.work_date >= v_start and a.work_date < v_end),
    private.student_completed_quran(e.student_id)
  from public.enrollments e
  where e.circle_id = p_circle and e.start_date < v_end and (e.end_date is null or e.end_date >= v_start)
  on conflict (report_id, student_id) do update set
    new_quarters = excluded.new_quarters, review_quarters = excluded.review_quarters,
    attendance_days = excluded.attendance_days, completed_quran = excluded.completed_quran;

  delete from public.monthly_report_rows rr where rr.report_id = r.id
    and not exists (select 1 from public.enrollments e where e.student_id = rr.student_id and e.circle_id = p_circle
                    and e.start_date < v_end and (e.end_date is null or e.end_date >= v_start));
  return private.get_monthly_report(r.id);
end
$$;

-- إعادة الحساب للطلاب الموجودين بالقاعدة الجديدة
do $$
declare r record;
begin
  for r in select id from public.students loop
    perform private.recompute_student_progress(r.id);
  end loop;
end $$;
