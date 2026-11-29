-- الاسم الفرعي للدورة في «يومي» (بطلب المالك 2026-11-30): دورتان بالاسم نفسه للمعلم نفسه (القراءة العربية للثامن أ والتاسع أ)
-- تتميزان بالاسم الفرعي (circles.group_note، D114). تحمل حلقات list_teacher_day (والملغاة منها) الحقل note
-- فتعرض الواجهة «الاسم - الفرعي». يُعدَّل نص الدالة القائمة بنمط D171 ويُتحقق من عدد المواضع، فلا يُعاد تعريفها كاملة.
do $patch$
declare
  v_def text;
  v_n int;
  v_pat constant text := '''id'', c\.id, ''name'', c\.name, ';
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'list_teacher_day' and n.nspname = 'private';
  if v_def is null then raise exception 'الدالة private.list_teacher_day غير موجودة'; end if;
  select count(*) into v_n from regexp_matches(v_def, v_pat, 'g');
  if v_n <> 2 then raise exception 'private.list_teacher_day فيها % موضعاً لاسم الحلقة والمتوقع 2', v_n; end if;
  execute regexp_replace(v_def, v_pat, '''id'', c.id, ''name'', c.name, ''note'', c.group_note, ', 'g');
end
$patch$;
