-- D114: توحيد الدورات في كتالوج بأكواد (خطة spec/37، اعتمدها المالك 2026-11-17).
-- البرامج (programs) هي الكتالوج: لكل دورة كود (C01…، ويزداد مع كل دورة جديدة)، وكل دورة قائمة تُربط بإحداها،
-- واسمها المعروض = اسم الدورة من الكتالوج + ملاحظة المجموعة («— السابع أ»). البرامج المتفرّقة القديمة تُوقَف.
-- لا يُمس طالب ولا حضور ولا تقرير: يتغير التصنيف والاسم المعروض فقط (والقديم في سجل التدقيق).

alter table public.programs add column code text unique check (code ~ '^C[0-9]{2,3}$');
alter table public.circles add column group_note text check (char_length(btrim(group_note)) between 1 and 60);

-- الكود التالي تلقائياً لكل دورة جديدة في الكتالوج
create function private.program_next_code() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.type = 'course' and new.code is null then
    new.code := 'C' || lpad((coalesce((select max(substring(code from 2)::int) from public.programs where code ~ '^C[0-9]+$'), 0) + 1)::text, 2, '0');
  end if;
  return new;
end
$$;
create trigger trg_program_code before insert on public.programs for each row execute function private.program_next_code();

-- ---------------------------------------------------------------- الكتالوج
do $$
declare
  cat text[][] := array[
    ['C01', 'دورة إتقان سورة الفاتحة'],
    ['C02', 'دورة القراءة العربية'],
    ['C03', 'دورة الأحكام التمهيدية'],
    ['C04', 'دورة التلاوة والتجويد التأسيسية (التأهيلية)'],
    ['C05', 'دورة أحكام التلاوة والتجويد المتقدمة (العليا)'],
    ['C06', 'دورة تأهيل الإجازة بالسند'],
    ['C07', 'برنامج السند المتصل إلى النبي ﷺ'],
    ['C08', 'دورة تلقين جزء عمّ']];
  i int;
begin
  for i in 1 .. array_length(cat, 1) loop
    if exists (select 1 from public.programs where name = cat[i][2]) then
      update public.programs set code = cat[i][1], type = 'course', active = true where name = cat[i][2];
    else
      insert into public.programs (name, type, code) values (cat[i][2], 'course', cat[i][1]);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- تصنيف الدورات القائمة
create temp table course_map (circle_id uuid primary key, code text, note text);
insert into course_map
select c.id,
  case
    when c.name like 'اللغة العربية - %' then 'C02'
    when c.name in ('دورة القراءة العربية', 'دورة قراءة عربية', 'حلقة القراءة العربية', 'قراءة عربية', 'معين الحنفي', 'القراءة العربية') then 'C02'
    when c.name in ('التأهيلية برواية حفص عن عاصم', 'دورة تأهيلية', 'الدورة التأهيلية', 'التأهيلية') then 'C04'
    when c.name in ('دورة أحكام عليا', 'دورة أحكام عليا برواية حفص عن عاصم') then 'C05'
    when c.name in ('دورة الاحكام التأهيلية', 'دورة الأحكام التأهيلية') then 'C03'
    when c.name = 'دورة تلقين جزء عمّ' then 'C08'
  end,
  case
    when c.name like 'اللغة العربية - %' then btrim(substring(c.name from char_length('اللغة العربية - ') + 1))
    when c.name like '%برواية حفص عن عاصم' then 'برواية حفص عن عاصم'
  end
from public.circles c
where c.type = 'course';
delete from course_map where code is null;

-- مجموعتان من الدورة نفسها في المركز نفسه بلا ملاحظة: الملاحظة اسم المعلم (الأول والأخير) ليتميّزا
update course_map m set note = (
    select split_part(p.full_name, ' ', 1) || ' ' || regexp_replace(btrim(p.full_name), '^.* ', '')
    from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
    where ct.circle_id = m.circle_id and ct.kind = 'main' and ct.valid_to is null limit 1)
where m.note is null
  and exists (select 1 from course_map m2 join public.circles c2 on c2.id = m2.circle_id
              join public.circles c1 on c1.id = m.circle_id
              where m2.circle_id <> m.circle_id and m2.code = m.code and c2.center_id = c1.center_id and m2.note is null);
-- وإن بقي التكرار (بلا معلم): الاسم القديم ملاحظةً
update course_map m set note = left((select name from public.circles where id = m.circle_id), 60)
where m.note is null
  and exists (select 1 from course_map m2 join public.circles c2 on c2.id = m2.circle_id
              join public.circles c1 on c1.id = m.circle_id
              where m2.circle_id <> m.circle_id and m2.code = m.code and c2.center_id = c1.center_id and m2.note is null);

update public.circles c
   set program_id = p.id,
       group_note = nullif(btrim(m.note), ''),
       name = left(p.name || coalesce(' — ' || nullif(btrim(m.note), ''), ''), 120)
  from course_map m join public.programs p on p.code = m.code
 where c.id = m.circle_id;
update public.courses k set title = left(c.name, 120) from public.circles c where c.id = k.circle_id and c.id in (select circle_id from course_map);

-- يُسمح لكل مركز بدورات الكتالوج التي فيه
insert into public.center_programs (center_id, program_id)
select distinct c.center_id, c.program_id from public.circles c where c.type = 'course' and c.program_id is not null
on conflict do nothing;

-- البرامج المتفرّقة القديمة من الدورات (بلا كود ولا دورة عليها): تُوقَف
update public.programs p set active = false
 where p.type = 'course' and p.code is null
   and not exists (select 1 from public.circles c where c.program_id = p.id);
drop table course_map;
revoke all on function private.program_next_code() from public, anon, authenticated;
