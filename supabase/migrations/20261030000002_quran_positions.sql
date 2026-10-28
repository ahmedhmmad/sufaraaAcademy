-- الموضع القرآني (السورة والآية) في سجل العمل: المرجع الكامل للسور (114 سورة، 6236 آية) وحدّ الجزء الأخير.
-- قرار المالك (2026-10-28): التطبيق يسجّل السورة والآية وعدد صفحات الحفظ؛ كل 20 صفحة جزء، والجزء الأخير (30) 24 صفحة.
-- ref.surahs يصبح كاملاً (أعداد الآيات وحدود الفهرس العام). ref.ayahs (الصفحة والجزء والحزب) يبقى بيانات اختبارية
-- ولا يعتمد عليه تسجيل الموضع: الفهرس العام = أول فهرس للسورة + رقم الآية - 1.

insert into ref.surahs (number, name_ar, ayah_count, first_index, last_index) values
  (1, 'الفاتحة', 7, 1, 7),
  (2, 'البقرة', 286, 8, 293),
  (3, 'آل عمران', 200, 294, 493),
  (4, 'النساء', 176, 494, 669),
  (5, 'المائدة', 120, 670, 789),
  (6, 'الأنعام', 165, 790, 954),
  (7, 'الأعراف', 206, 955, 1160),
  (8, 'الأنفال', 75, 1161, 1235),
  (9, 'التوبة', 129, 1236, 1364),
  (10, 'يونس', 109, 1365, 1473),
  (11, 'هود', 123, 1474, 1596),
  (12, 'يوسف', 111, 1597, 1707),
  (13, 'الرعد', 43, 1708, 1750),
  (14, 'إبراهيم', 52, 1751, 1802),
  (15, 'الحجر', 99, 1803, 1901),
  (16, 'النحل', 128, 1902, 2029),
  (17, 'الإسراء', 111, 2030, 2140),
  (18, 'الكهف', 110, 2141, 2250),
  (19, 'مريم', 98, 2251, 2348),
  (20, 'طه', 135, 2349, 2483),
  (21, 'الأنبياء', 112, 2484, 2595),
  (22, 'الحج', 78, 2596, 2673),
  (23, 'المؤمنون', 118, 2674, 2791),
  (24, 'النور', 64, 2792, 2855),
  (25, 'الفرقان', 77, 2856, 2932),
  (26, 'الشعراء', 227, 2933, 3159),
  (27, 'النمل', 93, 3160, 3252),
  (28, 'القصص', 88, 3253, 3340),
  (29, 'العنكبوت', 69, 3341, 3409),
  (30, 'الروم', 60, 3410, 3469),
  (31, 'لقمان', 34, 3470, 3503),
  (32, 'السجدة', 30, 3504, 3533),
  (33, 'الأحزاب', 73, 3534, 3606),
  (34, 'سبأ', 54, 3607, 3660),
  (35, 'فاطر', 45, 3661, 3705),
  (36, 'يس', 83, 3706, 3788),
  (37, 'الصافات', 182, 3789, 3970),
  (38, 'ص', 88, 3971, 4058),
  (39, 'الزمر', 75, 4059, 4133),
  (40, 'غافر', 85, 4134, 4218),
  (41, 'فصلت', 54, 4219, 4272),
  (42, 'الشورى', 53, 4273, 4325),
  (43, 'الزخرف', 89, 4326, 4414),
  (44, 'الدخان', 59, 4415, 4473),
  (45, 'الجاثية', 37, 4474, 4510),
  (46, 'الأحقاف', 35, 4511, 4545),
  (47, 'محمد', 38, 4546, 4583),
  (48, 'الفتح', 29, 4584, 4612),
  (49, 'الحجرات', 18, 4613, 4630),
  (50, 'ق', 45, 4631, 4675),
  (51, 'الذاريات', 60, 4676, 4735),
  (52, 'الطور', 49, 4736, 4784),
  (53, 'النجم', 62, 4785, 4846),
  (54, 'القمر', 55, 4847, 4901),
  (55, 'الرحمن', 78, 4902, 4979),
  (56, 'الواقعة', 96, 4980, 5075),
  (57, 'الحديد', 29, 5076, 5104),
  (58, 'المجادلة', 22, 5105, 5126),
  (59, 'الحشر', 24, 5127, 5150),
  (60, 'الممتحنة', 13, 5151, 5163),
  (61, 'الصف', 14, 5164, 5177),
  (62, 'الجمعة', 11, 5178, 5188),
  (63, 'المنافقون', 11, 5189, 5199),
  (64, 'التغابن', 18, 5200, 5217),
  (65, 'الطلاق', 12, 5218, 5229),
  (66, 'التحريم', 12, 5230, 5241),
  (67, 'الملك', 30, 5242, 5271),
  (68, 'القلم', 52, 5272, 5323),
  (69, 'الحاقة', 52, 5324, 5375),
  (70, 'المعارج', 44, 5376, 5419),
  (71, 'نوح', 28, 5420, 5447),
  (72, 'الجن', 28, 5448, 5475),
  (73, 'المزمل', 20, 5476, 5495),
  (74, 'المدثر', 56, 5496, 5551),
  (75, 'القيامة', 40, 5552, 5591),
  (76, 'الإنسان', 31, 5592, 5622),
  (77, 'المرسلات', 50, 5623, 5672),
  (78, 'النبأ', 40, 5673, 5712),
  (79, 'النازعات', 46, 5713, 5758),
  (80, 'عبس', 42, 5759, 5800),
  (81, 'التكوير', 29, 5801, 5829),
  (82, 'الانفطار', 19, 5830, 5848),
  (83, 'المطففين', 36, 5849, 5884),
  (84, 'الانشقاق', 25, 5885, 5909),
  (85, 'البروج', 22, 5910, 5931),
  (86, 'الطارق', 17, 5932, 5948),
  (87, 'الأعلى', 19, 5949, 5967),
  (88, 'الغاشية', 26, 5968, 5993),
  (89, 'الفجر', 30, 5994, 6023),
  (90, 'البلد', 20, 6024, 6043),
  (91, 'الشمس', 15, 6044, 6058),
  (92, 'الليل', 21, 6059, 6079),
  (93, 'الضحى', 11, 6080, 6090),
  (94, 'الشرح', 8, 6091, 6098),
  (95, 'التين', 8, 6099, 6106),
  (96, 'العلق', 19, 6107, 6125),
  (97, 'القدر', 5, 6126, 6130),
  (98, 'البينة', 8, 6131, 6138),
  (99, 'الزلزلة', 8, 6139, 6146),
  (100, 'العاديات', 11, 6147, 6157),
  (101, 'القارعة', 11, 6158, 6168),
  (102, 'التكاثر', 8, 6169, 6176),
  (103, 'العصر', 3, 6177, 6179),
  (104, 'الهمزة', 9, 6180, 6188),
  (105, 'الفيل', 5, 6189, 6193),
  (106, 'قريش', 4, 6194, 6197),
  (107, 'الماعون', 7, 6198, 6204),
  (108, 'الكوثر', 3, 6205, 6207),
  (109, 'الكافرون', 6, 6208, 6213),
  (110, 'النصر', 3, 6214, 6216),
  (111, 'المسد', 5, 6217, 6221),
  (112, 'الإخلاص', 4, 6222, 6225),
  (113, 'الفلق', 5, 6226, 6230),
  (114, 'الناس', 6, 6231, 6236)
on conflict (number) do update set name_ar = excluded.name_ar, ayah_count = excluded.ayah_count,
  first_index = excluded.first_index, last_index = excluded.last_index;

do $$
begin
  if (select count(*) from ref.surahs) <> 114 or (select sum(ayah_count) from ref.surahs) <> 6236 then
    raise exception 'ref.surahs incomplete';
  end if;
end $$;

-- تحويل (سورة، آية) إلى الفهرس العام؛ null إن كانت الآية خارج السورة
create function public.quran_index(p_surah int, p_ayah int) returns int
language sql stable security invoker set search_path = ''
as $$ select s.first_index + p_ayah - 1 from ref.surahs s where s.number = p_surah and p_ayah between 1 and s.ayah_count $$;
revoke all on function public.quran_index(int, int) from public, anon;
grant execute on function public.quran_index(int, int) to authenticated;

-- حدّ الجزء الأخير (30): centers.settings.last_juz_quarters (96 = 24 صفحة)، وبقية الأجزاء settings.juz_quarters (80 = 20 صفحة)
create or replace function private.recompute_student_progress(p_student uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_limit int;
  v_last_limit int;
  v_start smallint;
  v_total_new int;
  v_total_rev int;
  v_last date;
  v_k int;
  v_last_at int;
  v_last_carry int;
  v_in_juz int;
  v_cur smallint;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  v_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  if v_limit is null or v_limit < 1 then v_limit := 80; end if;
  v_last_limit := coalesce((select (settings ->> 'last_juz_quarters')::int from public.centers where id = s.home_center_id), 96);
  if v_last_limit is null or v_last_limit < 1 then v_last_limit := 96; end if;
  select coalesce(start_juz, 1) into v_start from public.student_progress where student_id = p_student;
  v_start := coalesce(v_start, 1);

  select coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
         coalesce(sum(quarters) filter (where kind = 'review'), 0),
         max(work_date) filter (where kind in ('new_memorization', 'review'))
    into v_total_new, v_total_rev, v_last
  from public.student_work where student_id = p_student and voided_at is null;

  select count(*), max(at_total_quarters), 0 into v_k, v_last_at, v_last_carry from public.student_juz_completions where student_id = p_student;
  if v_k > 0 then
    select c.at_total_quarters, c.carry_quarters into v_last_at, v_last_carry
    from public.student_juz_completions c where c.student_id = p_student order by c.juz desc limit 1;
    v_in_juz := v_last_carry + greatest(v_total_new - v_last_at, 0);
  else
    v_in_juz := v_total_new;
  end if;
  v_cur := least(v_start + v_k, 30);
  if v_cur = 30 then v_limit := v_last_limit; end if;

  update public.student_juz_completions set inconsistent = (at_total_quarters > v_total_new) where student_id = p_student;

  insert into public.student_progress as sp (student_id, center_id, start_juz, total_new_quarters, total_review_quarters, current_juz,
                                             quarters_in_current_juz, juz_limit_quarters, juz_completion_pending, last_work_date, recomputed_at)
  values (p_student, s.home_center_id, v_start, v_total_new, v_total_rev, v_cur, v_in_juz, v_limit, v_in_juz >= v_limit, v_last, now())
  on conflict (student_id) do update set
    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,
    total_review_quarters = excluded.total_review_quarters, current_juz = excluded.current_juz,
    quarters_in_current_juz = excluded.quarters_in_current_juz, juz_limit_quarters = excluded.juz_limit_quarters,
    juz_completion_pending = excluded.juz_completion_pending, last_work_date = excluded.last_work_date, recomputed_at = excluded.recomputed_at;
end
$$;

-- السماح بضبط حد الجزء الأخير في إعدادات المركز
create or replace function private.validate_center_settings(p_settings jsonb) returns void
language plpgsql immutable set search_path = ''
as $$
declare k text;
begin
  if jsonb_typeof(p_settings) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings')));
  end if;
  for k in select jsonb_object_keys(p_settings) loop
    if k in ('allow_supervisor_manage', 'quantity_mismatch_alert') then
      if jsonb_typeof(p_settings -> k) <> 'boolean' then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    elsif k in ('recitation_edit_days', 'sync_backdate_days') then
      if jsonb_typeof(p_settings -> k) <> 'number' or (p_settings ->> k)::numeric not between 0 and 90 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    elsif k in ('max_quarters', 'juz_quarters', 'last_juz_quarters') then
      if jsonb_typeof(p_settings -> k) <> 'number' or (p_settings ->> k)::numeric not between 4 and 400
         or (p_settings ->> k)::numeric <> trunc((p_settings ->> k)::numeric) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    else
      perform private.raise_error('validation_failed', jsonb_build_object('unknown_setting', k));
    end if;
  end loop;
end
$$;
