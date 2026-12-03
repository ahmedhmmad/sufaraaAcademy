-- D247: رسالة «الإنجاز اليومي» لواتساب تجمع كل صنف على حدة (الحفظ، القراءة العربية، المراجعة، التثبيت).
-- teacher_app_home كان يجمع الحفظ والمراجعة والقراءة فقط؛ يُضاف مجموع التثبيت بجانب القراءة.
do $patch$
declare
  v_def text;
  v_old text := '''reading_quarters'', coalesce((select sum(w.quarters) from public.student_work w where w.circle_id = c.id and w.work_date = v_date and w.voided_at is null and w.kind = ''reading''), 0),';
begin
  v_def := pg_get_functiondef('private.teacher_app_home()'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'D247: موضع reading_quarters في teacher_app_home غير متوقع';
  end if;
  execute replace(v_def, v_old, v_old || E'\n' ||
    '          ''tathbeet_quarters'', coalesce((select sum(w.quarters) from public.student_work w where w.circle_id = c.id and w.work_date = v_date and w.voided_at is null and w.kind = ''tathbeet''), 0),');
end
$patch$;

-- D247: الرسالة الشهرية لولي الأمر تجمع القراءة والتثبيت للشهر أيضاً (كانت الحفظ والمراجعة فقط، والدورة بلا صفحات).
do $patch$
declare
  v_def text;
  v_old text := '''month_review_quarters'', coalesce((select sum(w.quarters) from public.student_work w';
  v_sum text := ' coalesce((select sum(w.quarters) from public.student_work w where w.student_id = q.student_id and w.kind = ''%s'' and w.voided_at is null'
             || ' and w.work_date >= date_trunc(''month'', q.work_date)::date and w.work_date <= q.work_date), 0),';
begin
  v_def := pg_get_functiondef('private.guardian_wa_payload(uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'D247: موضع month_review_quarters في guardian_wa_payload غير متوقع';
  end if;
  execute replace(v_def, v_old,
    '''month_reading_quarters'',' || format(v_sum, 'reading') || E'\n         '
    || '''month_tathbeet_quarters'',' || format(v_sum, 'tathbeet') || E'\n         ' || v_old);
end
$patch$;
