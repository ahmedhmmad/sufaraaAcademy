-- قيد كلمة المرور المؤقتة (spec/11 §3) يسري على كل الوحدات (مراجعة 2026-10-31):
-- كانت وحدات المراسلات والأرشيف والاحتياجات والبرامج والقوالب والإغلاق وحضور المعلم والاختبارات تكتفي بـ current_user_active()
-- (الحساب مفعَّل)، فيصل صاحب الكلمة المؤقتة إلى ما تحجبه عنه has_permission. الإصلاح في المصدر لا في كل دالة:
--   * current_user_active() = مفعَّل **وبلا كلمة مؤقتة** (كشرط has_permission_for)، فتلتزم كل الدوال والسياسات التي تستدعيها.
--   * current_user_enabled() = مفعَّل فقط، ويُستعمل لما يحتاجه صاحب الكلمة المؤقتة وحده: قراءة ملفه وأدواره وعضوياته
--     (me() وبوابة تغيير كلمة المرور). لا شيء غير ذلك.
-- ويُضاف فحص الحساب النشط إلى resubmit_request و unread_message_count (كانتا بلا فحص).

create function private.current_user_enabled() returns boolean
language sql stable security definer
set search_path = ''
as $$
  select coalesce((select p.active from public.profiles p where p.id = (select auth.uid())), false)
$$;
revoke all on function private.current_user_enabled() from public, anon;
grant execute on function private.current_user_enabled() to authenticated;

create or replace function private.current_user_active() returns boolean
language sql stable security definer
set search_path = ''
as $$
  select coalesce((select p.active and not p.must_change_password from public.profiles p where p.id = (select auth.uid())), false)
$$;

-- قراءة الذات (لـ me() والبوابة) تبقى لصاحب الكلمة المؤقتة؛ وكل ما عداها يتطلب الحساب الصالح
create or replace function private.can_see_profile(p uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select (p = (select auth.uid()) and private.current_user_enabled())
  or (private.current_user_active() and (
    private.has_permission('staff.read', null)
    or private.shares_center_with(p, 'staff.read')
    or exists (select 1 from public.students s where s.profile_id = p and private.has_student_perm('students.read', s.id))
    or exists (select 1 from public.guardian_students g where g.guardian_id = p and private.has_student_perm('students.read', g.student_id))
    or exists (select 1 from public.circle_teachers ct
               where ct.user_id = p and ct.valid_to is null and private.has_circle_perm('circles.read', ct.circle_id))
  ))
$$;

drop policy user_global_roles_select on public.user_global_roles;
create policy user_global_roles_select on public.user_global_roles for select to authenticated
  using ((user_id = (select auth.uid()) and private.current_user_enabled())
         or (private.current_user_active() and private.has_permission('staff.read', null)));

drop policy center_memberships_select on public.center_memberships;
create policy center_memberships_select on public.center_memberships for select to authenticated
  using ((user_id = (select auth.uid()) and private.current_user_enabled())
         or (private.current_user_active() and private.has_permission('staff.read', center_id)));

-- إعادة تقديم طلبية: كانت بلا فحص الحساب النشط
create or replace function private.resubmit_request(p_id uuid, p_title text, p_justification text, p_needed_by date, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_total numeric;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not (r.requester_id = (select auth.uid())
          or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor' and m.center_id = r.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create'));
  end if;
  if r.status <> 'returned' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_returned')); end if;
  delete from public.request_items where request_id = p_id;
  v_total := private.insert_request_items(p_id, p_items);
  update public.requests set status = 'submitted', title = btrim(p_title), justification = nullif(btrim(p_justification), ''), needed_by = p_needed_by,
         estimated_total = v_total, decision_note = null, decided_by = null, decided_at = null
   where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action) values (p_id, (select auth.uid()), 'resubmitted');
  return to_jsonb(r);
end
$$;

create or replace function private.unread_message_count() returns int
language sql stable security definer set search_path = ''
as $$
  select case when not private.current_user_active() then 0 else (
    select count(*)::int from public.messages m
    join public.conversation_participants cp on cp.conversation_id = m.conversation_id and cp.user_id = (select auth.uid())
    where m.sender_id <> (select auth.uid()) and (cp.last_read_at is null or m.created_at > cp.last_read_at)) end
$$;

create or replace function private.messages_signal() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'unread', private.unread_message_count(),
    'latest', case when private.current_user_active() then (
      select max(m.created_at) from public.messages m
      join public.conversation_participants cp on cp.conversation_id = m.conversation_id and cp.user_id = (select auth.uid())) end)
$$;
