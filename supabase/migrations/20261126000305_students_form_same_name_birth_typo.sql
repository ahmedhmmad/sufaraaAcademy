-- D183: على بيانات الإنتاج يظهر الاسم نفسه (حتى لو اختلف الفصل بين «عبد الرحمن» و«عبدالرحمن») بميلاد مختلف بخطأ إدخال (يوم/شهر مقلوبان مثلاً)
-- لطلاب هم أنفسهم، وإنشاء حساب لهم تكرارٌ ممنوع. فالاسم المتطابق (بعد إزالة الفراغات، من ثلاث كلمات فأكثر) في المركز أو في مركز آخر
-- يُرفض للمراجعة ولو اختلف الميلاد. (يخفّف استثناء D118 للاستيراد وحده: إنشاء طالب بالاسم نفسه بميلاد مختلف يبقى ممكناً يدوياً.)
do $patch$
declare
  v_def text;
  a_decl text := '  v_tk text[];';
  a_cache text := E'      select s.id, s.home_center_id as center, private.norm_ar_name(p.full_name) as nm, p.birth_date as birth, p.full_name,\n';
  a_row text := E'    v_tk := regexp_split_to_array(v_nm, '' '');\n';
  a_similar text := $a$         and (t.nm = v_nm or (t.ntok >= 2 and cardinality(v_tk) >= 2 and t.first_tok = v_tk[1] and t.last_tok = v_tk[cardinality(v_tk)]))
         and (v_birth is null or t.birth is null) limit 1;$a$;
  a_other text := $a$         and ((t.nm = v_nm and (v_birth is null or t.birth is null or t.birth = v_birth))$a$;
begin
  v_def := pg_get_functiondef('private.students_form_run(jsonb, boolean, text, text, int)'::regprocedure);
  if position(a_decl in v_def) = 0 or position(a_cache in v_def) = 0 or position(a_row in v_def) = 0
     or position(a_similar in v_def) = 0 or position(a_other in v_def) = 0 then
    raise exception 'students_form_run: موضع التعديل غير موجود';
  end if;
  v_def := replace(v_def, a_decl, E'  v_tk text[];\n  v_sq text;');
  v_def := replace(v_def, a_cache, a_cache || E'             replace(private.norm_ar_name(p.full_name), '' '', '''') as sq,\n');
  v_def := replace(v_def, a_row, a_row || E'    v_sq := replace(v_nm, '' '', '''');\n');
  v_def := replace(v_def, a_similar, $b$         and (
               ((t.nm = v_nm or (t.ntok >= 2 and cardinality(v_tk) >= 2 and t.first_tok = v_tk[1] and t.last_tok = v_tk[cardinality(v_tk)]))
                 and (v_birth is null or t.birth is null))
               or (t.sq = v_sq and t.ntok >= 3 and cardinality(v_tk) >= 3)) limit 1;$b$);
  v_def := replace(v_def, a_other, $b$         and ((t.sq = v_sq and t.ntok >= 3 and cardinality(v_tk) >= 3)
              or (t.nm = v_nm and (v_birth is null or t.birth is null or t.birth = v_birth))$b$);
  execute v_def;
end
$patch$;
