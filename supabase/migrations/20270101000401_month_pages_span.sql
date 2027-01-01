-- D312 (قرار المالك 2027-01-01، يعدّل D5 وD52 في مجموع الشهر): صفحات الحفظ في الشهر = الفرق بين أول بداية وآخر نهاية
-- (الناس ← الشمس = 10)، لا مجموع الرصدات: ما رُصد بينهما مرتين يبقى سجلاً للرجوع إليه ولا يُجمع. ورصد المعلم لا يتغير.
-- ضمانة: حيث لا يمثّل الفرق ما حُفظ تُحسب الآيات المرصودة نفسها مرة واحدة:
--   رُصد شيء خارج ما بين البداية والنهاية، أو سار الطالب عكس اتجاهه، أو قفزة (أكثر من 3 أضعاف المرصود وبفارق يزيد على 10 صفحات).
-- من ديسمبر 2026؛ وما قبله، وما جاء من ملف تقرير المعلم، وما رُصد بلا آيات: بعدده المكتوب. والتقارير المعتمدة لا تتغير.

-- صفحات المصحف من أوله إلى كل آية: حصة الآية من صفحتها (كاقتراح الصفحات عند الرصد، D174)، وحدود سورتها
create table ref.ayah_pages (idx int primary key, upto numeric not null, surah int not null, surah_first int not null, surah_last int not null);
insert into ref.ayah_pages (idx, upto, surah, surah_first, surah_last)
  select a.idx, sum(1.0 / p.n) over (order by a.idx), s.number, s.first_index, s.last_index
    from ref.quran_ayahs a join (select page, count(*) n from ref.quran_ayahs group by page) p using (page)
    join ref.surahs s on s.number = a.surah;
analyze ref.ayah_pages;
alter table ref.ayah_pages enable row level security;
alter table ref.ayah_pages force row level security;
revoke all on ref.ayah_pages from public, anon, authenticated;
grant select on ref.ayah_pages to authenticated;
create policy ayah_pages_read on ref.ayah_pages for select to authenticated using (true);

-- آيات نطاق؛ والعابر إلى سورة قبله (D161): باقي سورة البداية، والسور بينهما، وأول سورة النهاية.
-- a وb صفا البداية والنهاية (تعبير واحد بلا استعلام، فيُدمج في الحساب الجماعي)
create function private.ayah_span(a ref.ayah_pages, b ref.ayah_pages) returns int4multirange
language sql immutable as $$
  select case
    when a.idx is null or b.idx is null then null
    when b.idx >= a.idx then int4multirange(int4range(a.idx, b.idx + 1))
    when a.surah = b.surah then int4multirange(int4range(b.idx, a.idx + 1))
    else int4multirange(int4range(a.idx, a.surah_last + 1), int4range(b.surah_last + 1, a.surah_first), int4range(b.surah_first, b.idx + 1)) end
$$;

create function private.span_pages(p_span int4multirange) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(b.upto - coalesce(a.upto, 0)), 0)
    from unnest(p_span) r join ref.ayah_pages b on b.idx = upper(r) - 1 left join ref.ayah_pages a on a.idx = lower(r) - 1
$$;

-- أرباع الحفظ الجديد بين تاريخين لطلاب (في حلقات أو مركز، أو كلها): لكل شهر وحلقة وبرنامج على حدة، ثم مجموع الطالب في الحلقة
create function private.new_quarters_rows(p_students uuid[], p_circles uuid[], p_center uuid, p_from date, p_to date)
returns table (student_id uuid, circle_id uuid, quarters numeric)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  return query
  with g as materialized (
    select w.student_id, w.circle_id, date_trunc('month', w.work_date)::date m, sum(w.quarters) entered, bool_or(w.import_job_id is not null) imported,
           coalesce(sum(w.quarters) filter (where a.idx is null or b.idx is null), 0) no_pos,
           (array_agg(a order by w.work_date, w.entered_at) filter (where a.idx is not null and b.idx is not null))[1] s,
           (array_agg(b order by w.work_date desc, w.entered_at desc) filter (where a.idx is not null and b.idx is not null))[1] e,
           range_agg(private.ayah_span(a, b)) cov
      from public.student_work w
      left join ref.ayah_pages a on a.idx = w.start_idx
      left join ref.ayah_pages b on b.idx = w.end_idx
     where w.student_id = any (p_students) and w.kind = 'new_memorization' and w.voided_at is null and w.work_date between p_from and p_to
       and (p_circles is null or w.circle_id = any (p_circles)) and (p_center is null or w.center_id = p_center)
     group by w.student_id, w.circle_id, 3, w.program
  ), h as materialized (
    select g.*, coalesce(sp.direction, 'asc') dir, private.ayah_span(g.s, g.e) span, (g.s).idx si, (g.e).idx ei, (g.s).surah ss, (g.e).surah es
      from g left join public.student_progress sp on sp.student_id = g.student_id
  ), k as (
    select h.student_id, h.circle_id, h.entered, h.no_pos, h.imported or h.m < date '2026-12-01' or h.si is null as_entered,
           case when (h.ei < h.si and h.es = h.ss) or (h.es <> h.ss and (h.ei < h.si) <> (h.dir = 'desc')) or o.pages > 0.05
                     or (f.pages > 3 * v.pages and f.pages - v.pages > 10) then v.pages else f.pages end pages
      from h
      cross join lateral (select coalesce(sum((select y.upto from ref.ayah_pages y where y.idx = upper(r) - 1)
                            - coalesce((select x.upto from ref.ayah_pages x where x.idx = lower(r) - 1), 0)), 0) pages from unnest(h.span) r) f
      cross join lateral (select coalesce(sum((select y.upto from ref.ayah_pages y where y.idx = upper(r) - 1)
                            - coalesce((select x.upto from ref.ayah_pages x where x.idx = lower(r) - 1), 0)), 0) pages from unnest(h.cov) r) v
      cross join lateral (select coalesce(sum((select y.upto from ref.ayah_pages y where y.idx = upper(r) - 1)
                            - coalesce((select x.upto from ref.ayah_pages x where x.idx = lower(r) - 1), 0)), 0) pages from unnest(h.cov - h.span) r) o
  )
  select k.student_id, k.circle_id, sum(case when k.as_entered then k.entered else greatest(round(k.pages * 4), 1) + k.no_pos end)
    from k group by 1, 2;
end
$$;

create function private.new_quarters_between(p_student uuid, p_circle uuid, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(q.quarters), 0)
    from private.new_quarters_rows(array[p_student], case when p_circle is not null then array[p_circle] end, null, p_from, p_to) q
$$;

-- كل طلاب حلقات أو مركز في الفترة
create function private.new_quarters_sum(p_circles uuid[], p_center uuid, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(q.quarters), 0) from private.new_quarters_rows(
    array(select distinct w.student_id from public.student_work w
           where w.kind = 'new_memorization' and w.voided_at is null and w.work_date between p_from and p_to
             and (p_circles is null or w.circle_id = any (p_circles)) and (p_center is null or w.center_id = p_center)),
    p_circles, p_center, p_from, p_to) q
$$;
revoke all on function private.ayah_span(ref.ayah_pages, ref.ayah_pages), private.span_pages(int4multirange),
  private.new_quarters_rows(uuid[], uuid[], uuid, date, date), private.new_quarters_between(uuid, uuid, date, date),
  private.new_quarters_sum(uuid[], uuid, date, date) from public, anon, authenticated;

-- لشاشة الطالب في التطبيق (دالتها بصلاحية المستدعي): لمن يقرأ رصد الطالب وحده
create function private.app_month_new_quarters(p_student uuid, p_month date) returns numeric
language sql stable security definer set search_path = '' as $$
  select case when private.has_student_perm('recitation.read', p_student)
    then private.new_quarters_between(p_student, null, p_month, private.month_end(p_month)) else 0 end
$$;
revoke all on function private.app_month_new_quarters(uuid, date) from public, anon;
grant execute on function private.app_month_new_quarters(uuid, date) to authenticated;

-- ---------------------------------------------------------------- الدوال التي تجمع حفظ الشهر
do $patch$
declare
  c record;
  v_def text;
  v_n int;
begin
  for c in select * from (values
    -- التقرير المطبوع وExcel: المعتمد بأرقامه المحفوظة، والمسودة من الفرق
    ('private.get_circle_month_export(uuid, date)',
     $a$coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                     and w.kind = 'new_memorization' and w.voided_at is null and w.work_date between v_from and v_to), 0)$a$,
     $b$coalesce((select mr.new_quarters from public.monthly_report_rows mr join public.monthly_reports rep on rep.id = mr.report_id
                                     where rep.circle_id = c.id and rep.period = v_from and rep.period >= date '2026-12-01' and rep.status = 'approved' and mr.student_id = s.id),
                                   private.new_quarters_between(s.id, c.id, v_from, v_to))$b$),
    ('private.refresh_monthly_report_rows(uuid)',
     $a$coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = r.circle_id
              and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= r.period and w.work_date < v_end), 0)$a$,
     $b$private.new_quarters_between(e.student_id, r.circle_id, r.period, v_end - 1)$b$),
    ('private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb)',
     $a$coalesce((select sum(w.quarters) from public.student_work w where w.student_id = v_student and w.circle_id = p_circle
                and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0)$a$,
     $b$private.new_quarters_between(v_student, p_circle, v_start, v_end - 1)$b$),
    ('private.guardian_wa_payload(uuid)',
     $a$coalesce((select sum(w.quarters) from public.student_work w
                                          where w.student_id = q.student_id and w.kind = 'new_memorization' and w.voided_at is null
                                            and w.work_date >= date_trunc('month', q.work_date)::date and w.work_date <= q.work_date), 0)$a$,
     $b$private.new_quarters_between(q.student_id, null, date_trunc('month', q.work_date)::date, q.work_date)$b$),
    ('private.student_month_score(uuid, date, date, jsonb)',
     $a$coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) / 4.0$a$,
     $b$private.new_quarters_between(p_student, null, p_from, p_to) / 4.0$b$),
    ('private.get_leaderboard(date, date, uuid, text, integer, uuid)',
     $a$coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) / 4 as new_p$a$,
     $b$private.new_quarters_between(s.id, null, v_from, v_to) / 4 as new_p$b$),
    ('private.teacher_app_students()',
     $a$coalesce((select sum(w.quarters) from public.student_work w
                                  where w.student_id = s.id and w.kind = 'new_memorization' and w.voided_at is null
                                    and w.work_date >= t.m0 and w.work_date < t.m1), 0)$a$,
     $b$private.new_quarters_between(s.id, null, t.m0::date, t.m1::date - 1)$b$),
    ('public.teacher_app_student(uuid)',
     $a$coalesce((select sum(w.quarters) from public.student_work w
                                     where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_month), 0)$a$,
     $b$private.app_month_new_quarters(p_student, v_month)$b$),
    ('private.circle_achievement(uuid)',
     $a$select coalesce(sum(quarters), 0) / 4.0 into v_actual from public.student_work w
  where w.circle_id = c.id and w.kind = 'new_memorization' and w.voided_at is null and w.work_date between v_from and v_today;$a$,
     $b$v_actual := private.new_quarters_sum(array[c.id], null, v_from, v_today) / 4.0;$b$),
    ('private.stats_metrics(date, date, uuid)',
     $a$'new_quarters', coalesce(w.new_q, 0)$a$, $b$'new_quarters', coalesce((select nq.q from nq where nq.circle_id = ci.id), 0)$b$),
    ('private.stats_metrics(date, date, uuid)', $a$), circle_completions as ($a$,
     $b$), nq as materialized (
      select r.circle_id, sum(r.quarters) q from private.new_quarters_rows(
        array(select distinct w.student_id from public.student_work w where w.kind = 'new_memorization' and w.voided_at is null
                 and w.work_date between v_from and v_to and (p_center is null or w.center_id = p_center)),
        null, p_center, v_from, v_to) r group by 1
    ), circle_completions as ($b$),
    ('private.center_overview(date, date)',
     $a$'new_quarters', coalesce(w.new_q, 0)$a$, $b$'new_quarters', private.new_quarters_sum(null, c.id, v_from, v_to)$b$),
    ('private.teacher_top(uuid[], text, date, date)',
     $a$sum(w.quarters) q from public.student_work w$a$,
     $b$case when p_kind = 'new_memorization' then (select sum(private.new_quarters_between(w.student_id, i.id, p_from, p_to - 1)) from unnest(p_ids) i(id))
                                     else sum(w.quarters) end q from public.student_work w$b$)
  ) v(sig, old, new) loop
    v_def := pg_get_functiondef(c.sig::regprocedure);
    v_n := (length(v_def) - length(replace(v_def, c.old, ''))) / length(c.old);
    if v_n <> 1 then raise exception 'D312: % فيها % موضعاً والمتوقع 1', c.sig, v_n; end if;
    execute replace(v_def, c.old, c.new);
  end loop;
end
$patch$;

create or replace function private.student_plan_done(p_student uuid, p_month date) returns numeric
language sql stable security definer set search_path = '' as $$
  select case when k.kind = 'new_memorization'
    then private.new_quarters_between(p_student, null, date_trunc('month', p_month)::date, private.month_end(p_month))
    else (select coalesce(sum(w.quarters), 0) from public.student_work w
           where w.student_id = p_student and w.voided_at is null and w.kind = k.kind
             and w.work_date >= date_trunc('month', p_month)::date
             and w.work_date < (date_trunc('month', p_month) + interval '1 month')::date) end
    from (select coalesce(private.student_plan_kind_at(p_student, private.month_end(p_month)), 'new_memorization') kind) k
$$;

-- ---------------------------------------------------------------- مسودات ديسمبر وما بعده (المعتمدة لا تُمس)
update public.monthly_report_rows mr
   set new_quarters = private.new_quarters_between(mr.student_id, r.circle_id, r.period, (r.period + interval '1 month')::date - 1)
  from public.monthly_reports r
 where r.id = mr.report_id and r.status = 'draft' and r.period >= date '2026-12-01'
   and mr.new_quarters is distinct from private.new_quarters_between(mr.student_id, r.circle_id, r.period, (r.period + interval '1 month')::date - 1);
