-- التثبيت كالمراجعة: موضع (سورة وآية) اختياري مع عدد الصفحات (بعد أن كان يرفض أي موضع).
-- نعدّل نص الدالة القائمة (التي عدّلها D171 بمفتاح فتح الحلقات) بحذف فرع الرفض فقط.
do $patch$
declare
  v_def text;
  v_n int;
  v_pat constant text := '\s+elsif p_kind = ''tathbeet'' and \(p_start_idx is not null or p_end_idx is not null\) then\s+perform private\.raise_error\([^;]*;';
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'create_work_core' and n.nspname = 'private';
  if v_def is null then raise exception 'tathbeet_position: create_work_core غير موجودة'; end if;
  select count(*) into v_n from regexp_matches(v_def, v_pat, 'g');
  if v_n <> 1 then raise exception 'tathbeet_position: وُجد % موضعاً والمتوقع 1', v_n; end if;
  execute regexp_replace(v_def, v_pat, '', 'g');
end
$patch$;
