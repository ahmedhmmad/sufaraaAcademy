-- الختم المؤكَّد لا يبقى «بانتظار التأكيد»: position_progress يحسب الموضع وحده، فبقيت العلامة قائمة بعد تأكيد الجزء الأخير (الأجزاء الثلاثون كلها).
do $patch$
declare
  v_def text := pg_get_functiondef('private.recompute_student_progress(uuid)'::regprocedure);
  v_old constant text := '(r ->> ''khatm_pending'')::boolean, v_last, now(),';
  v_new constant text := '(r ->> ''khatm_pending'')::boolean
            and (select count(distinct juz) from public.student_juz_completions where student_id = p_student) < 30, v_last, now(),';
  v_n int := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
begin
  if v_n <> 1 then raise exception 'khatm_pending: % موضعاً والمتوقع 1', v_n; end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;

-- من أُكّد ختمه وبقيت علامته
update public.student_progress sp set juz_completion_pending = false
 where sp.juz_completion_pending
   and (select count(distinct c.juz) from public.student_juz_completions c where c.student_id = sp.student_id) >= 30;
