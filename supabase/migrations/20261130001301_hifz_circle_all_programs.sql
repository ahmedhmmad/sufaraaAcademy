-- D229 (بقرار المالك 2026-11-30، يعدّل D104 (1)): حلقة التحفيظ تقبل كل برامج التحفيظ النشطة
-- (تحفيظ يشمل المراجعة، وتثبيت، وقراءة عربية، وتحسين تلاوة، وما تضيفه الإدارة)، بلا اختيار لكل حلقة.
-- كان أكثر حلقات التحفيظ على {hifz} وحده، فرُفض في تقرير المعلم طالب برنامجه «تثبيت» أو «قراءة عربية».
-- التنفيذ: يبقى circles.programs مصدر كل الفحوص القائمة (التسجيل، وتغيير البرنامج، والنقل، والاستيراد)،
-- ويضبطه trigger لكل حلقة تحفيظ بقائمة البرامج النشطة، ويُعاد ضبطه في كل الحلقات عند تغيير «برامج التحفيظ».

-- برامج التحفيظ النشطة (لا كتب الدورات D-course_books: course_program_id)
create function private.hifz_circle_programs() returns text[]
language sql stable security definer set search_path = ''
as $$
  select coalesce(array_agg(h.code order by h.position, h.code), array['hifz'])
    from public.hifz_programs h
   where h.active and h.course_program_id is null
$$;

-- قبل trg_circles_programs (الترتيب أبجدي): حلقة التحفيظ تأخذ القائمة كاملة أياً كان ما أُرسل
create function private.circles_all_hifz_programs() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.type = 'hifz' then
    new.programs := private.hifz_circle_programs();
  end if;
  return new;
end
$$;
create trigger trg_circles_all_hifz_programs before insert or update of programs, type on public.circles
  for each row execute function private.circles_all_hifz_programs();

-- إضافة برنامج أو إيقافه في «برامج التحفيظ» يسري على كل حلقات التحفيظ
create function private.hifz_programs_sync_circles() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update public.circles c set programs = private.hifz_circle_programs()
   where c.type = 'hifz' and c.programs is distinct from private.hifz_circle_programs();
  return null;
end
$$;
create trigger trg_hifz_programs_sync_circles after insert or update or delete on public.hifz_programs
  for each statement execute function private.hifz_programs_sync_circles();

revoke all on function private.hifz_circle_programs(), private.circles_all_hifz_programs(), private.hifz_programs_sync_circles()
  from public, anon, authenticated;

-- الحلقات القائمة
update public.circles set programs = private.hifz_circle_programs() where type = 'hifz';
