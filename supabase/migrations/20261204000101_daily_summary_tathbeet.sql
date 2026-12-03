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
