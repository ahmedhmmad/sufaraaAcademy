-- تقرير المعلم (بلاغ المالك 2026-12-14): نطاق «إلى 43» في كتاب صفحاته 42 كان يُرفض من مُشغِّل student_work
-- فيفشل حفظ الملف كله بلا ذكر الصف. سياق الرفع يحمل عدد صفحات كتاب كل برنامج (book_pages)،
-- فيُنبَّه في الصف نفسه قبل الحفظ. يُستبدل المقطع وحده من التعريف الحالي ويُتحقق من وجوده مرة واحدة.
do $patch$
declare
  v_def text;
  v_a text := 'jsonb_build_object(''code'', h.code, ''name'', h.name, ''measure'', h.measure)';
begin
  v_def := pg_get_functiondef('private.teacher_sheet_context(uuid, date)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 then
    raise exception 'teacher_sheet_context: المقطع المتوقع غير موجود أو مكرر';
  end if;
  v_def := replace(v_def, v_a, 'jsonb_build_object(''code'', h.code, ''name'', h.name, ''measure'', h.measure, ''book_pages'', h.book_pages)');
  execute v_def;
end
$patch$;
