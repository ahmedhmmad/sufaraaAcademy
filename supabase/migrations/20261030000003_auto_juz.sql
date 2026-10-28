-- الانتقال التلقائي إلى الجزء التالي (D53): حين يبلغ تراكم الحفظ الجديد حد الجزء (20 صفحة، والجزء الأخير 24)
-- يُسجَّل إتمامه آلياً ويُرحَّل الفائض كله إلى الجزء التالي، دون أن يؤكده المعلم.
-- الإتمام الآلي يُسجَّل في student_juz_completions كالمؤكد يدوياً (يُوسم للمراجعة إن أُلغي ما بُني عليه ولا يُحذف).
-- تأكيد الإتمام اليدوي يبقى فقط لإتمام الجزء 30 (الختم).
create or replace function private.recompute_student_progress(p_student uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_limit int;
  v_base_limit int;
  v_last_limit int;
  v_start smallint;
  v_total_new int;
  v_total_rev int;
  v_last date;
  v_k int;
  v_last_at int;
  v_last_carry int;
  v_in_juz int;
  v_cur smallint;
  v_by uuid;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  v_base_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  if v_base_limit is null or v_base_limit < 1 then v_base_limit := 80; end if;
  v_last_limit := coalesce((select (settings ->> 'last_juz_quarters')::int from public.centers where id = s.home_center_id), 96);
  if v_last_limit is null or v_last_limit < 1 then v_last_limit := 96; end if;
  select coalesce(start_juz, 1) into v_start from public.student_progress where student_id = p_student;
  v_start := coalesce(v_start, 1);

  select coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
         coalesce(sum(quarters) filter (where kind = 'review'), 0),
         max(work_date) filter (where kind in ('new_memorization', 'review'))
    into v_total_new, v_total_rev, v_last
  from public.student_work where student_id = p_student and voided_at is null;

  loop
    select count(*) into v_k from public.student_juz_completions where student_id = p_student;
    if v_k > 0 then
      select c.at_total_quarters, c.carry_quarters into v_last_at, v_last_carry
      from public.student_juz_completions c where c.student_id = p_student order by c.juz desc limit 1;
      v_in_juz := v_last_carry + greatest(v_total_new - v_last_at, 0);
    else
      v_in_juz := v_total_new;
    end if;
    v_cur := least(v_start + v_k, 30);
    v_limit := case when v_cur = 30 then v_last_limit else v_base_limit end;
    exit when v_cur >= 30 or v_in_juz < v_limit;
    -- بلغ حد الجزء: إتمام آلي وترحيل الفائض
    v_by := coalesce((select auth.uid()),
                     (select w.entered_by from public.student_work w where w.student_id = p_student order by w.created_at desc limit 1),
                     s.profile_id);
    insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
    values (p_student, s.home_center_id, v_cur, v_total_new, v_in_juz - v_limit, v_by);
  end loop;

  update public.student_juz_completions set inconsistent = (at_total_quarters > v_total_new) where student_id = p_student;

  insert into public.student_progress as sp (student_id, center_id, start_juz, total_new_quarters, total_review_quarters, current_juz,
                                             quarters_in_current_juz, juz_limit_quarters, juz_completion_pending, last_work_date, recomputed_at)
  values (p_student, s.home_center_id, v_start, v_total_new, v_total_rev, v_cur, v_in_juz, v_limit, v_in_juz >= v_limit, v_last, now())
  on conflict (student_id) do update set
    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,
    total_review_quarters = excluded.total_review_quarters, current_juz = excluded.current_juz,
    quarters_in_current_juz = excluded.quarters_in_current_juz, juz_limit_quarters = excluded.juz_limit_quarters,
    juz_completion_pending = excluded.juz_completion_pending, last_work_date = excluded.last_work_date, recomputed_at = excluded.recomputed_at;
end
$$;

-- تطبيق القاعدة على الطلاب الموجودين
do $$
declare r record;
begin
  for r in select id from public.students loop
    perform private.recompute_student_progress(r.id);
  end loop;
end $$;
