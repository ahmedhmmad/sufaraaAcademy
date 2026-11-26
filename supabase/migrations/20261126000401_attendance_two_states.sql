-- D185 (1) (بطلب المالك 2026-11-26): حضور الطالب حالتان فقط: حاضر وغائب.
-- المسجَّل سابقاً «متأخر» أو «معذور» يُحوَّل إلى «حاضر» (لا رجعة، بقرار المالك)، والقيد حالتان.
-- النسخة المثبتة من تطبيق المعلم قد ترسل late/excused (D176 (3)): يحفظها المشغّل حاضراً قبل فحص القيد،
-- فلا تُرفض عملياتها المعلقة. حضور المعلم (teacher_attendance) لا يتغير.

create function private.student_attendance_two_states() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.status in ('late', 'excused') then
    new.status := 'present';
  end if;
  return new;
end
$$;

revoke all on function private.student_attendance_two_states() from public, anon;

create trigger student_attendance_two_states
  before insert or update of status on public.student_attendance
  for each row execute function private.student_attendance_two_states();

update public.student_attendance set status = 'present' where status in ('late', 'excused');

alter table public.student_attendance drop constraint if exists student_attendance_status_check;
alter table public.student_attendance add constraint student_attendance_status_check check (status in ('present', 'absent'));
