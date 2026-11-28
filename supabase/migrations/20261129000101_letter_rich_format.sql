-- D202 (spec/87، بطلب المالك 2026-11-29: «حجم الخط، ودمج خلايا الجدول، والإمكانات المتطورة»): التنسيق المتقدم في نص الكتاب والتعميم والمحضر.
-- حقول اختيارية تُضاف إلى الكتل نفسها، فالكتاب الذي لا يستعملها لا يتغير، وx يبقى نصاً بعريضه وتسطيره لمن لا يعرفها (التطبيق القديم):
--   الكتلة النصية: r قطع منسَّقة، وalign (يمين/وسط/يسار/ضبط)، وind إزاحة 0–4، وlh تباعد (1، 1.15، 1.5، 2)، وlv مستوى العنوان 1–3؛
--   كتلتان جديدتان: hr خط فاصل، وpb فاصل صفحة (x فارغ)؛
--   الجدول: m خلايا مدموجة [صف، عمود، امتداد الصفوف، امتداد الأعمدة]، وhd=0 بلا صف رأس، وcs تنسيق خلايا (محاذاة، تظليل، قطع منسَّقة).
-- الأحجام والألوان من قوائم ثابتة (lib/letters.ts: LETTER_SIZES وLETTER_COLORS وLETTER_HIGHLIGHTS وLETTER_CELL_BG)، والرسم يهرّب النص دائماً.
-- كل كتلة بمفاتيحها المعروفة فقط. التحويل إلى رقم داخل CASE بعد التحقق من النوع (ترتيب OR غير مضمون في SQL)، والمقارنة بـcoalesce فلا تمرّ قيمة null.

/** رقم من قائمة ثابتة (false لغير الرقم) */
create or replace function private.json_num_in(v jsonb, allowed numeric[]) returns boolean
language sql immutable set search_path = ''
as $$
  select case when jsonb_typeof(v) = 'number' then (v #>> '{}')::numeric = any (allowed) else false end
$$;

/** نص من قائمة ثابتة (false لغير النص) */
create or replace function private.json_str_in(v jsonb, allowed text[]) returns boolean
language sql immutable set search_path = ''
as $$
  select case when jsonb_typeof(v) = 'string' then (v #>> '{}') = any (allowed) else false end
$$;

/** عدد صحيح بين حدين (false لغير الرقم الصحيح) */
create or replace function private.json_int_between(v jsonb, lo int, hi int) returns boolean
language sql immutable set search_path = ''
as $$
  select case when jsonb_typeof(v) = 'number' and (v #>> '{}')::numeric = floor((v #>> '{}')::numeric)
              then (v #>> '{}')::numeric between lo and hi else false end
$$;

/** قطع النص المنسَّقة: مصفوفة كائنات بمفاتيح معروفة فقط، ونصها كله لا يتجاوز p_max */
create or replace function private.letter_runs_ok(p jsonb, p_max int) returns boolean
language sql immutable set search_path = ''
as $$
  select case when jsonb_typeof(p) <> 'array' then false else
    jsonb_array_length(p) between 1 and 400
    and not exists (
      select 1 from jsonb_array_elements(p) r
      where case when jsonb_typeof(r) <> 'object' then true else
              jsonb_typeof(r -> 'x') is distinct from 'string'
              or exists (select 1 from jsonb_object_keys(r) k where k not in ('x', 'b', 'u', 'i', 's', 'z', 'c', 'hl'))
              or exists (select 1 from jsonb_each(r) e where e.key in ('b', 'u', 'i', 's') and e.value <> '1'::jsonb)
              or (r ? 'z' and not private.json_num_in(r -> 'z', array[10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32]::numeric[]))
              or (r ? 'c' and not private.json_str_in(r -> 'c', array['navy', 'gold', 'goldBright', 'ink', 'muted']))
              or (r ? 'hl' and not private.json_str_in(r -> 'hl', array['goldSoft', 'goldLight', 'navyLight']))
            end)
    and (select coalesce(sum(char_length(r ->> 'x')), 0) from jsonb_array_elements(p) r) <= p_max
  end
$$;

/** كتلة واحدة من نص الكتاب */
create or replace function private.letter_block_ok(b jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select case
    when jsonb_typeof(b) <> 'object' then false
    when coalesce(b ->> 't', '') in ('h', 'p', 'li', 'ul') then
      jsonb_typeof(b -> 'x') = 'string' and char_length(b ->> 'x') <= 4000
      and not exists (select 1 from jsonb_object_keys(b) k where k not in ('t', 'x', 'align', 'r', 'ind', 'lh', 'lv'))
      and (not b ? 'align' or private.json_str_in(b -> 'align', array['center', 'right', 'left', 'justify']))
      and (not b ? 'r' or private.letter_runs_ok(b -> 'r', 4000))
      and (not b ? 'ind' or private.json_int_between(b -> 'ind', 0, 4))
      and (not b ? 'lh' or private.json_num_in(b -> 'lh', array[1, 1.15, 1.5, 2]::numeric[]))
      and (not b ? 'lv' or (b ->> 't' = 'h' and private.json_int_between(b -> 'lv', 1, 3)))
    when b ->> 't' in ('hr', 'pb') then
      not exists (select 1 from jsonb_object_keys(b) k where k not in ('t', 'x'))
      and (not b ? 'x' or b -> 'x' = '""'::jsonb)
    when b ->> 't' = 'img' then private.json_int_between(b -> 'n', 1, 20) and not exists (select 1 from jsonb_object_keys(b) k where k not in ('t', 'n'))
    when b ->> 't' = 'tbl' then
      jsonb_typeof(b -> 'rows') = 'array' and jsonb_array_length(b -> 'rows') between 1 and 300
      and not exists (select 1 from jsonb_object_keys(b) k where k not in ('t', 'rows', 'm', 'hd', 'cs'))
      and not exists (select 1 from jsonb_array_elements(b -> 'rows') r
                      where case when jsonb_typeof(r) <> 'array' then true else
                              jsonb_array_length(r) not between 1 and 15
                              or exists (select 1 from jsonb_array_elements(r) c where jsonb_typeof(c) <> 'string' or char_length(c #>> '{}') > 500)
                            end)
      and (not b ? 'hd' or b -> 'hd' = '0'::jsonb)
      and (not b ? 'm' or (jsonb_typeof(b -> 'm') = 'array' and jsonb_array_length(b -> 'm') <= 2250
           and not exists (select 1 from jsonb_array_elements(b -> 'm') m
                           where case when jsonb_typeof(m) <> 'array' or jsonb_array_length(m) <> 4 then true else
                                   not (private.json_int_between(m -> 0, 0, 299) and private.json_int_between(m -> 1, 0, 14)
                                        and private.json_int_between(m -> 2, 1, 300) and private.json_int_between(m -> 3, 1, 15))
                                 end)))
      and (not b ? 'cs' or (jsonb_typeof(b -> 'cs') = 'array' and jsonb_array_length(b -> 'cs') <= 4500
           and not exists (select 1 from jsonb_array_elements(b -> 'cs') s
                           where case when jsonb_typeof(s) <> 'object' then true else
                                   not (private.json_int_between(s -> 'r', 0, 299) and private.json_int_between(s -> 'c', 0, 14))
                                   or exists (select 1 from jsonb_object_keys(s) k where k not in ('r', 'c', 'a', 'bg', 'runs'))
                                   or (s ? 'a' and not private.json_str_in(s -> 'a', array['right', 'center', 'left']))
                                   or (s ? 'bg' and not private.json_str_in(s -> 'bg', array['gold', 'goldSoft', 'navyLight', 'white']))
                                   or (s ? 'runs' and not private.letter_runs_ok(s -> 'runs', 500))
                                 end)))
    else false
  end
$$;

create or replace function private.letter_body_ok(p_body jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select not exists (select 1 from jsonb_array_elements(p_body) b where not coalesce(private.letter_block_ok(b), false))
$$;

revoke all on function private.json_num_in(jsonb, numeric[]), private.json_str_in(jsonb, text[]), private.json_int_between(jsonb, int, int),
  private.letter_runs_ok(jsonb, int), private.letter_block_ok(jsonb) from public, anon;
grant execute on function private.json_num_in(jsonb, numeric[]), private.json_str_in(jsonb, text[]), private.json_int_between(jsonb, int, int),
  private.letter_runs_ok(jsonb, int), private.letter_block_ok(jsonb) to authenticated;
