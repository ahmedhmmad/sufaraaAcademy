-- D161 (توضيح المالك 2026-11-23، طالبة «من النساء 24 إلى النساء 65» من تقرير مستورد): خريطة المصحف من مصادرها كلها.
-- 1) نطاق التقارير الشهرية المستوردة يُقرأ من «ملاحظات المعلم» بقاعدة الويب نفسها (lib/reports/notes-range.ts): «من <سورة> <آية> إلى <سورة> <آية>».
-- 2) «المحفوظ سابقاً»: المصرَّح به عند الالتحاق (أول N جزءاً في اتجاه الطالب)، ومعه كل جزء يسبق أبكر موضع معروف للطالب في اتجاهه
--    (من نطاقات التقارير المستوردة أو المسجلة): من يحفظ «تنازلي» من الفاتحة ووصل إلى النساء 24 أتمّ ما قبلها، ومن يحفظ «تصاعدي» أتمّ ما بعدها.
-- 3) النسبة لكل جزء من مصدرين: «مستورد» (التقارير) و«مسجَّل» (أعمال النظام)، ليُلوَّن كل منهما بلونه، ويوحّدهما الخيار في الإعدادات.
-- 4) «الحالي»: جزء الموضع التالي للطالب، لا عدّاد التقدم القديم.

-- توحيد الإملاء للمطابقة (كـ norm في notes-range.ts): بلا تشكيل ولا «سورة»، والهمزات والياء والتاء المربوطة
create function private.norm_surah_name(p text) returns text
language sql immutable set search_path = '' as $$
  select btrim(regexp_replace(translate(regexp_replace(regexp_replace(coalesce(p, ''), '[ًٌٍَُِّْٰٟـ]', '', 'g'), '^\s*سورة\s+', ''),
                                         'أإآٱىة', 'اااايه'), '\s+', ' ', 'g'))
$$;

create function private.surah_by_name(p text) returns integer
language sql stable set search_path = '' as $$
  select r.number from ref.surahs r where private.norm_surah_name(r.name_ar) = private.norm_surah_name(p) limit 1
$$;

-- نطاق «من <سورة> <آية> إلى <سورة> <آية>» من نص الملاحظة بفهرسين عامين، أو null إن لم يطابق أو كانت الآية خارج السورة
create function private.notes_range(p_notes text) returns int[]
language plpgsql stable set search_path = '' as $$
declare
  m text[];
  s1 int; s2 int; a1 int; a2 int;
  i1 int; i2 int;
begin
  m := regexp_match(coalesce(p_notes, ''), 'من\s*([^0-9·]+?)\s*([0-9]{1,3})\s*إلى\s*([^0-9·]+?)\s*([0-9]{1,3})');
  if m is null then return null; end if;
  s1 := private.surah_by_name(m[1]); s2 := private.surah_by_name(m[3]);
  a1 := m[2]::int; a2 := m[4]::int;
  if s1 is null or s2 is null then return null; end if;
  select r.first_index + a1 - 1 into i1 from ref.surahs r where r.number = s1 and a1 between 1 and r.ayah_count;
  select r.first_index + a2 - 1 into i2 from ref.surahs r where r.number = s2 and a2 between 1 and r.ayah_count;
  if i1 is null or i2 is null or not private.quran_range_ok(i1, i2) then return null; end if;
  return array[i1, i2];
end
$$;

revoke all on function private.norm_surah_name(text), private.surah_by_name(text), private.notes_range(text) from public, anon;
grant execute on function private.norm_surah_name(text), private.surah_by_name(text), private.notes_range(text) to authenticated;

-- النطاقات بمصدرها وتاريخها: المسجلة في النظام، والمقروءة من التقارير الشهرية (للخريطة وحدها؛ الصلاحية في المستدعي)
create function private.quran_map_ranges(p_student uuid) returns table (src text, d date, s int, e int)
language sql stable set search_path = '' as $$
  select 'recorded', w.work_date, w.start_idx, w.end_idx from public.student_work w
   where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.start_idx is not null and w.end_idx is not null
  union all
  select 'imported', r.period, x.rg[1], x.rg[2] from public.monthly_report_rows mr join public.monthly_reports r on r.id = mr.report_id
   cross join lateral (select private.notes_range(mr.teacher_notes) as rg) x
   where mr.student_id = p_student and x.rg is not null
$$;
revoke all on function private.quran_map_ranges(uuid) from public, anon, authenticated;

create or replace function private.student_quran_map(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_dir text;
  v_declared int;
  v_edge int;       -- أبكر موضع معروف في اتجاه الطالب
  v_last int;       -- آخر آية معروفة (الأحدث)
  v_next int;
begin
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  select coalesce(sp.direction, 'asc') into v_dir from public.student_progress sp where sp.student_id = p_student;
  v_dir := coalesce(v_dir, 'asc');
  select least(greatest(coalesce(d.memorized_juz, 0), 0), 30) into v_declared from public.student_details d where d.student_id = p_student;

  -- أبكر موضع: «تنازلي» (asc) أصغر فهرس بداية، و«تصاعدي» (desc) أكبر فهرس (أقرب إلى الناس)
  select case when v_dir = 'desc' then max(greatest(s, e)) else min(least(s, e)) end into v_edge from private.quran_map_ranges(p_student);
  select e into v_last from private.quran_map_ranges(p_student) order by d desc, (src = 'recorded') desc limit 1;
  v_next := private.next_ayah_idx(v_last, v_dir);

  return jsonb_build_object(
    'direction', v_dir,
    'previous_style', coalesce((select value ->> 'previous_style' from public.app_settings where key = 'quran_map'), 'distinct'),
    'current', case when v_next is not null then private.juz_of_idx(v_next) end,
    -- المصرَّح به عند الالتحاق، وكل جزء كامل قبل أبكر موضع معروف في اتجاه الطالب
    'previous', coalesce((
      select jsonb_agg(j order by j) from generate_series(1, 30) j
       where (v_dir = 'asc' and j <= coalesce(v_declared, 0)) or (v_dir = 'desc' and j >= 31 - coalesce(v_declared, 0))
          or (v_edge is not null and v_dir = 'asc' and private.juz_end(j) < v_edge)
          or (v_edge is not null and v_dir = 'desc' and private.juz_start(j) > v_edge)), '[]'),
    'juz', coalesce((
      select jsonb_agg(jsonb_build_object('juz', j, 'total', private.juz_end(j) - private.juz_start(j) + 1,
                'covered', x.covered, 'recorded', x.recorded, 'imported', x.covered - x.recorded,
                'percent', round(100.0 * x.covered / (private.juz_end(j) - private.juz_start(j) + 1)),
                'recorded_percent', round(100.0 * x.recorded / (private.juz_end(j) - private.juz_start(j) + 1))) order by j)
        from generate_series(1, 30) j
        cross join lateral (
          select count(distinct a)::int as covered, count(distinct a) filter (where q.src = 'recorded')::int as recorded
            from private.quran_map_ranges(p_student) q cross join lateral private.range_ayahs(q.s, q.e) a
           where a between private.juz_start(j) and private.juz_end(j)) x
       where x.covered > 0), '[]'));
end
$$;
