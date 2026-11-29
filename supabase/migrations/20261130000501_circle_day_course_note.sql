-- الاسم الفرعي للدورة في رسائل واتساب (بطلب المالك 2026-11-30، تعديل D114 لرسائل واتساب وحدها):
-- يحمل circle في list_circle_day الحقل note (circles.group_note)، فيكتب زر «مشاركة تقرير اليوم» نص رسالته
-- واسم ملفه «الاسم - الفرعي». يُعدَّل نص الدالة القائمة بنمط D171 ويُتحقق من عدد المواضع، فلا يُعاد تعريفها كاملة.
do $patch$
declare
  v_def text;
  v_n int;
  v_pat constant text := '''circle'', jsonb_build_object\(''id'', c\.id, ''name'', c\.name, ';
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'list_circle_day' and n.nspname = 'private';
  if v_def is null then raise exception 'الدالة private.list_circle_day غير موجودة'; end if;
  select count(*) into v_n from regexp_matches(v_def, v_pat, 'g');
  if v_n <> 1 then raise exception 'private.list_circle_day فيها % موضعاً لاسم الحلقة والمتوقع 1', v_n; end if;
  execute regexp_replace(v_def, v_pat, '''circle'', jsonb_build_object(''id'', c.id, ''name'', c.name, ''note'', c.group_note, ', 'g');
end
$patch$;
