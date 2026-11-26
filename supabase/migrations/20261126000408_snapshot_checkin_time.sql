-- D185 (ملاحظة المالك 2026-11-26: «سُجّل حضورك الساعة» بلا ساعة في التطبيق): لقطة التطبيق دون اتصال كانت تحمل إقرار المعلم
-- بلا وقته، فيعرض التطبيق الكلمة وحدها بعد المزامنة. يُضاف entered_at (إضافة مفتاح؛ النسخ المثبتة تتجاهله).
do $patch$
declare
  v_def text;
  v_n int;
  v_pat constant text := '''work_date'', ta.work_date, ''status'', ta.status)';
begin
  select pg_get_functiondef('private.teacher_offline_snapshot'::regproc) into v_def;
  v_n := (length(v_def) - length(replace(v_def, v_pat, ''))) / length(v_pat);
  if v_n <> 1 then raise exception 'D185: teacher_offline_snapshot فيها % موضعاً للنمط، والمتوقع 1', v_n; end if;
  execute replace(v_def, v_pat, '''work_date'', ta.work_date, ''status'', ta.status, ''entered_at'', ta.entered_at)');
end
$patch$;
