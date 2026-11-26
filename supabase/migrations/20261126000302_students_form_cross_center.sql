-- D183: لا حساب مكرر لطالب موجود في مركز آخر. المطابقة تبقى داخل المركز (D118)، لكن صفاً «جديداً» باسم طالب قائم في مركز آخر
-- (الاسم المطبَّع نفسه، والميلاد إن توفر عند الطرفين) يُرفض بسبب واضح ولا يُنشأ له حساب: يُنقل الطالب أو يُصحَّح المركز في الملف.
-- يُستبدل المقطع وحده من التعريف الحالي، ويُتحقق من وجود موضعيه قبل التنفيذ.
do $patch$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('private.students_form_run(jsonb, boolean, text, text, int)'::regprocedure);
  if position('  v_hash_owner uuid;' in v_def) = 0 or position('      -- هل الهوية لطالب آخر؟' in v_def) = 0 then
    raise exception 'students_form_run: موضع التعديل غير موجود';
  end if;
  v_def := replace(v_def, '  v_hash_owner uuid;', E'  v_hash_owner uuid;\n  v_other_center text;');
  v_def := replace(v_def, '      -- هل الهوية لطالب آخر؟', $blk$      -- موجود بالاسم نفسه في مركز آخر؟ لا حساب مكرر (D118، أمر المالك): يُعرض للمراجعة
      select ce.name into v_other_center
        from public.students s2 join public.profiles p2 on p2.id = s2.profile_id join public.centers ce on ce.id = s2.home_center_id
       where s2.home_center_id <> v_center
         and private.norm_ar_name(p2.full_name) = private.norm_ar_name(v_name)
         and (v_birth is null or p2.birth_date is null or p2.birth_date = v_birth)
       limit 1;
      if v_other_center is not null then
        v_out := v_out || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'status', 'error',
          'messages', jsonb_build_array('موجود بالاسم نفسه في «' || v_other_center || '»: لم يُنشأ حساب جديد (انقله إلى المركز أو صحّح المركز في الملف)')));
        v_n_err := v_n_err + 1; continue;
      end if;
      -- هل الهوية لطالب آخر؟$blk$);
  execute v_def;
end
$patch$;
