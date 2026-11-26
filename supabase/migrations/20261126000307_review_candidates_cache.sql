-- D184: أداء المرشحين. تُستدعى review_candidates داخل students_form_run لكل صف محجوز (عشرات الصفوف)، وحساب norm_ar_name لكل طالب في كل مرة
-- تجاوز مهلة الـAPI على الإنتاج. تقرأ الآن من الجدول المؤقت sf_names الذي تبنيه students_form_run مرة واحدة (الاسم المطبَّع وأول الاسم وآخره)،
-- وتُحدَّد مطابقة الهوية بالفهرس الفريد على البصمة. تُستدعى من داخل students_form_run وحدها.
create or replace function private.review_candidates(p_center uuid, p_name text, p_birth date, p_hash text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_nm text := private.norm_ar_name(p_name);
  v_tk text[] := regexp_split_to_array(private.norm_ar_name(p_name), ' ');
  v_sq text := replace(private.norm_ar_name(p_name), ' ', '');
  v_by_hash uuid;
begin
  if p_hash is not null then
    select s.id into v_by_hash from public.profiles p join public.students s on s.profile_id = p.id where p.national_id_hash = p_hash limit 1;
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.rank, x.full_name) from (
      select t.id as student_id, t.full_name, t.birth as birth_date, ce.name as center_name, t.center as center_id, (t.center = p_center) as same_center,
             (select c.name from public.enrollments e join public.circles c on c.id = e.circle_id where e.student_id = t.id and e.status = 'active' limit 1) as circle,
             case when t.id = v_by_hash then 'id' when t.nm = v_nm then 'exact' when t.sq = v_sq then 'spacing' else 'first_last' end as match,
             (case when t.center = p_center then 0 else 10 end
              + case when t.id = v_by_hash then 0 when t.nm = v_nm then 1 when t.sq = v_sq then 2 else 3 end) as rank
        from pg_temp.sf_names t join public.centers ce on ce.id = t.center
       where t.id = v_by_hash or t.nm = v_nm or t.sq = v_sq
          or (cardinality(v_tk) >= 2 and t.ntok >= 2 and t.first_tok = v_tk[1] and t.last_tok = v_tk[cardinality(v_tk)]
              and (p_birth is null or t.birth is null or t.birth = p_birth))
       order by 9, t.full_name limit 6) x), '[]'::jsonb);
end
$$;
