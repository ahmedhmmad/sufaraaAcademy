-- D185 (ملاحظة المالك 2026-11-26: «شاشة الإحصائيات تستغرق وقتاً أطول من اللازم»): get_leaderboard كان يفحص الصلاحية لكل طالب نشط
-- في الأكاديمية (has_permission وhas_circle_perm لكل صف، ~4 ثوانٍ للمعلم على الإنتاج). تُحسب الآن المراكز والحلقات المسموحة مرة واحدة،
-- ويُصفّى الطلاب بها؛ والنتيجة نفسها (طالب مركز يملك فيه stats.read، أو مسجَّل في حلقة يملك فيها stats.read).
do $patch$
declare
  v_def text;
  v_n int;
  r record;
begin
  select pg_get_functiondef('private.get_leaderboard'::regproc) into v_def;
  for r in select * from (values
      ('  v_circle uuid := p_circle;',
       '  v_circle uuid := p_circle;' || chr(10) || '  v_ok_centers uuid[];' || chr(10) || '  v_ok_circles uuid[];'),
      ('  select coalesce(jsonb_agg(x order by (x ->> ''score'')',
       '  -- D185: الصلاحية مرة لكل مركز ولكل حلقة فيها تسجيل نشط، لا لكل طالب' || chr(10)
       || '  v_ok_centers := array(select c.id from public.centers c where private.has_permission(''stats.read'', c.id));' || chr(10)
       -- من جدول الحلقات (عشرات) لا التسجيلات (مئات: يُدفع الشرط إلى كل صف)، ولا حاجة إليها لمن يرى كل المراكز
       || '  v_ok_circles := case when cardinality(v_ok_centers) = (select count(*) from public.centers) then ''{}''::uuid[]'
       || ' else array(select ci.id from public.circles ci where private.has_circle_perm(''stats.read'', ci.id)) end;' || chr(10)
       || '  select coalesce(jsonb_agg(x order by (x ->> ''score'')'),
      ('and (private.has_permission(''stats.read'', s.home_center_id)
           or exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = ''active''
                        and private.has_circle_perm(''stats.read'', e.circle_id)))',
       'and (s.home_center_id = any (v_ok_centers)
           or exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = ''active''
                        and e.circle_id = any (v_ok_circles)))')
    ) x(pat, rep) loop
    v_n := (length(v_def) - length(replace(v_def, r.pat, ''))) / length(r.pat);
    if v_n <> 1 then raise exception 'D185: get_leaderboard فيها % موضعاً للنمط %، والمتوقع 1', v_n, left(r.pat, 60); end if;
    v_def := replace(v_def, r.pat, r.rep);
  end loop;
  execute v_def;
end
$patch$;
