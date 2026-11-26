-- D183: بيانات الإنتاج تُظهر أن أغلب صفوف «الجديد» هم طلاب قائمون باسم أقصر أو بإملاء مختلف (مثلاً «أحمد وائل محمد الغول» و«أحمد وائل محمدنجيب الغول»
-- بالميلاد نفسه). إنشاء حساب لهم تكرارٌ ممنوع (D118). فتُوسَّع المطابقة بحذر:
--  ١) في المركز نفسه: الاسم الأول والأخير متطابقان (name_matches) **والميلاد مُدخل عند الطرفين ومتساوٍ** ← الطالب نفسه (يُثرى ولا يُعاد تسميته)؛
--  ٢) الاسم يشبه طالباً قائماً في المركز وأحد الميلادين غير مُدخل ← يُرفض الصف للمراجعة، ولا يُنشأ ولا يُحدَّث؛
--  ٣) في مركز آخر: الاسم المطبَّع نفسه (الميلاد متوافق)، أو أول/آخر الاسم مع ميلاد متساوٍ ← يُرفض للمراجعة.
-- يُستبدل المقطع وحده من التعريف الحالي، ويُتحقق من وجود المواضع قبل التنفيذ.
do $patch$
declare
  v_def text;
  a1 text := E'       and (v_birth is null or p.birth_date is null or p.birth_date = v_birth);\n    if coalesce(cardinality(v_ids), 0) > 1 then';
  a2 text := E'    if coalesce(cardinality(v_ids), 0) = 0 then\n';
  a3 text := E'         and private.norm_ar_name(p2.full_name) = private.norm_ar_name(v_name)\n         and (v_birth is null or p2.birth_date is null or p2.birth_date = v_birth)\n';
begin
  v_def := pg_get_functiondef('private.students_form_run(jsonb, boolean, text, text, int)'::regprocedure);
  if position(a1 in v_def) = 0 or position(a2 in v_def) = 0 or position(a3 in v_def) = 0 or position('  v_other_center text;' in v_def) = 0 then
    raise exception 'students_form_run: موضع التعديل غير موجود';
  end if;
  v_def := replace(v_def, '  v_other_center text;', E'  v_other_center text;\n  v_similar text;');
  -- (١) مطابقة الاسم الأول والأخير بميلاد متساوٍ مُدخل، حين لا مطابقة تامة
  v_def := replace(v_def, a1, E'       and (v_birth is null or p.birth_date is null or p.birth_date = v_birth);\n' ||
$blk1$    if coalesce(cardinality(v_ids), 0) = 0 and v_birth is not null then
      select array_agg(s.id) into v_ids
        from public.students s join public.profiles p on p.id = s.profile_id
       where s.home_center_id = v_center and private.name_matches(p.full_name, v_name) and p.birth_date = v_birth;
    end if;
    if coalesce(cardinality(v_ids), 0) > 1 then$blk1$);
  -- (٢) يشبه قائماً في المركز بلا ميلاد يحسم
  v_def := replace(v_def, a2, E'    if coalesce(cardinality(v_ids), 0) = 0 then\n' ||
$blk2$      select p.full_name into v_similar
        from public.students s join public.profiles p on p.id = s.profile_id
       where s.home_center_id = v_center and private.name_matches(p.full_name, v_name) and (v_birth is null or p.birth_date is null) limit 1;
      if v_similar is not null then
        v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error',
          'messages', jsonb_build_array('يشبه طالباً قائماً في المركز («' || v_similar || '») ولا ميلاد يحسم: لم يُنشأ ولم يُحدَّث، راجعه يدوياً')));
        v_n_err := v_n_err + 1; continue;
      end if;
$blk2$);
  -- (٣) مركز آخر: اسم مطبَّع متطابق، أو أول/آخر الاسم مع ميلاد متساوٍ
  v_def := replace(v_def, a3, E'         and ((private.norm_ar_name(p2.full_name) = private.norm_ar_name(v_name) and (v_birth is null or p2.birth_date is null or p2.birth_date = v_birth))\n' ||
E'              or (v_birth is not null and p2.birth_date = v_birth and private.name_matches(p2.full_name, v_name)))\n');
  execute v_def;
end
$patch$;
