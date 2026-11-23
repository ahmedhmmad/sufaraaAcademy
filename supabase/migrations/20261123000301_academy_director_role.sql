-- D155 (spec/64 §8.1، إجابة المالك 2026-11-23): دور عام جديد «مدير الأكاديمية» في الإدارة العليا مع المشرف العام والسكرتير العام.
-- صلاحياته صلاحيات المشرف العام نفسها (ملف البذرة المولَّد 20261123000302)، ومسمّاه قابل للتسمية (D116).

alter table public.user_global_roles drop constraint user_global_roles_role_check;
alter table public.user_global_roles add constraint user_global_roles_role_check check (role in (
  'admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant'));

alter table public.role_permissions drop constraint role_permissions_role_check;
alter table public.role_permissions add constraint role_permissions_role_check check (role in (
  'admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
  'center_supervisor', 'teacher', 'student', 'guardian'));

alter table public.role_titles drop constraint role_titles_role_check;
alter table public.role_titles add constraint role_titles_role_check check (role in (
  'admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
  'center_supervisor', 'teacher', 'staff', 'centers_amir'));
insert into public.role_titles (role, title) values ('academy_director', 'مدير الأكاديمية') on conflict (role) do nothing;
