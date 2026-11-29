-- التقرير الشهري: نطاق التثبيت «من … إلى …» كالحفظ (بعد D200 صار للتثبيت موضع سورة وآية).
-- أول آية بداية تثبيت في الشهر وآخر آية نهاية له، في مفتاحين مستقلين عن نطاق الحفظ الجديد.
-- استبدال في نص الدالة القائم (كما في D171 وD189) فلا يُفقد ما عُدّل فيها.
do $patch$
declare
  v_def text;
  v_n int;
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'get_circle_month_export' and n.nspname = 'private';
  if v_def is null then raise exception 'tathbeet_range: private.get_circle_month_export غير موجودة'; end if;

  select count(*) into v_n from regexp_matches(v_def, '''memorized_juz'', nullif\(', 'g');
  if v_n <> 1 then raise exception 'tathbeet_range: موضع memorized_juz في التصدير % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, '''memorized_juz'', nullif(',
    '''tathbeet_from_idx'', (select w.start_idx from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = ''tathbeet''
                         and w.voided_at is null and w.start_idx is not null and w.work_date between v_from and v_to
                       order by w.work_date, w.entered_at limit 1),
          ''tathbeet_to_idx'', (select w.end_idx from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = ''tathbeet''
                       and w.voided_at is null and w.end_idx is not null and w.work_date between v_from and v_to
                     order by w.work_date desc, w.entered_at desc limit 1),
          ''memorized_juz'', nullif(');

  execute v_def;
end
$patch$;
