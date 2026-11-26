-- D183: أداء المطابقة. حساب norm_ar_name وname_matches لكل طالب عند كل صف يتجاوز مهلة PostgREST على بيانات الإنتاج (1200 طالب × 330 صفاً).
-- تُبنى مرة واحدة في بداية كل استدعاء جدولٌ مؤقت بالاسم المطبَّع وأول الاسم وآخره والميلاد، وتُجرى كل المطابقات عليه (المنطق نفسه بلا تغيير).
-- يُستبدل المقطع وحده من التعريف الحالي، ويُتحقق من وجود كل موضع قبل التنفيذ.
do $patch$
declare
  v_def text;
  a_decl text := '  v_similar text;';
  a_row text := E'    v_birth := nullif(r ->> ''birth_date'', '''')::date;\n';
  a_loop text := '  for r in select * from jsonb_array_elements(p_rows) loop';
  a_exact text := $a$    select array_agg(s.id) into v_ids
      from public.students s join public.profiles p on p.id = s.profile_id
     where s.home_center_id = v_center
       and private.norm_ar_name(p.full_name) = private.norm_ar_name(v_name)
       and (v_birth is null or p.birth_date is null or p.birth_date = v_birth);
    if coalesce(cardinality(v_ids), 0) = 0 and v_birth is not null then
      select array_agg(s.id) into v_ids
        from public.students s join public.profiles p on p.id = s.profile_id
       where s.home_center_id = v_center and private.name_matches(p.full_name, v_name) and p.birth_date = v_birth;
    end if;$a$;
  a_similar text := $a$      select p.full_name into v_similar
        from public.students s join public.profiles p on p.id = s.profile_id
       where s.home_center_id = v_center and private.name_matches(p.full_name, v_name) and (v_birth is null or p.birth_date is null) limit 1;$a$;
  a_other text := $a$      select ce.name into v_other_center
        from public.students s2 join public.profiles p2 on p2.id = s2.profile_id join public.centers ce on ce.id = s2.home_center_id
       where s2.home_center_id <> v_center
         and ((private.norm_ar_name(p2.full_name) = private.norm_ar_name(v_name) and (v_birth is null or p2.birth_date is null or p2.birth_date = v_birth))
              or (v_birth is not null and p2.birth_date = v_birth and private.name_matches(p2.full_name, v_name)))
       limit 1;$a$;
begin
  v_def := pg_get_functiondef('private.students_form_run(jsonb, boolean, text, text, int)'::regprocedure);
  if position(a_decl in v_def) = 0 or position(a_row in v_def) = 0 or position(a_loop in v_def) = 0 or position(a_exact in v_def) = 0
     or position(a_similar in v_def) = 0 or position(a_other in v_def) = 0 then
    raise exception 'students_form_run: موضع التعديل غير موجود';
  end if;
  v_def := replace(v_def, a_decl, E'  v_similar text;\n  v_nm text;\n  v_tk text[];');
  v_def := replace(v_def, a_loop, $b$  drop table if exists pg_temp.sf_names;
  create temp table sf_names on commit drop as
    select x.*, cardinality(x.tk) as ntok, x.tk[1] as first_tok, x.tk[cardinality(x.tk)] as last_tok from (
      select s.id, s.home_center_id as center, private.norm_ar_name(p.full_name) as nm, p.birth_date as birth, p.full_name,
             regexp_split_to_array(private.norm_ar_name(p.full_name), ' ') as tk
        from public.students s join public.profiles p on p.id = s.profile_id) x;
  create index on pg_temp.sf_names (center);

  for r in select * from jsonb_array_elements(p_rows) loop$b$);
  v_def := replace(v_def, a_row, a_row || E'    v_nm := private.norm_ar_name(v_name);\n    v_tk := regexp_split_to_array(v_nm, '' '');\n');
  v_def := replace(v_def, a_exact, $b$    select array_agg(t.id) into v_ids from pg_temp.sf_names t
     where t.center = v_center and t.nm = v_nm and (v_birth is null or t.birth is null or t.birth = v_birth);
    if coalesce(cardinality(v_ids), 0) = 0 and v_birth is not null then
      select array_agg(t.id) into v_ids from pg_temp.sf_names t
       where t.center = v_center and t.birth = v_birth and t.ntok >= 2 and cardinality(v_tk) >= 2
         and t.first_tok = v_tk[1] and t.last_tok = v_tk[cardinality(v_tk)];
    end if;$b$);
  v_def := replace(v_def, a_similar, $b$      select t.full_name into v_similar from pg_temp.sf_names t
       where t.center = v_center
         and (t.nm = v_nm or (t.ntok >= 2 and cardinality(v_tk) >= 2 and t.first_tok = v_tk[1] and t.last_tok = v_tk[cardinality(v_tk)]))
         and (v_birth is null or t.birth is null) limit 1;$b$);
  v_def := replace(v_def, a_other, $b$      select ce.name into v_other_center
        from pg_temp.sf_names t join public.centers ce on ce.id = t.center
       where t.center <> v_center
         and ((t.nm = v_nm and (v_birth is null or t.birth is null or t.birth = v_birth))
              or (v_birth is not null and t.birth = v_birth and t.ntok >= 2 and cardinality(v_tk) >= 2
                  and t.first_tok = v_tk[1] and t.last_tok = v_tk[cardinality(v_tk)]))
       limit 1;$b$);
  execute v_def;
end
$patch$;
