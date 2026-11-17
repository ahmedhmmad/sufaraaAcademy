-- D110-ب: «القسم» في الطلبية (تحفيظ أو دورات)، فتصل طلبات القسم إلى رئيسه ويعتمدها إن أُضيفت خطوته في المسار.
-- الخطوة تحمل صلاحية requests.approve:department (لرئيس التحفيظ بمؤهِّل h، ولمدير الدورات بمؤهِّل c)، والمحرك يطابق
-- المؤهِّل مع قسم الطلبية. طلبية بلا قسم: لا مؤهَّل لخطوة القسم فتُصعَّد كالمعتاد (BR-4.3).

alter table public.requests add column department text check (department in ('hifz', 'course'));

-- لقطة المسار تحمل قسم الطلبية في كل خطوة (تُقرأ في الأهلية)
create function private.request_instance_department() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_dept text;
begin
  if new.entity_type = 'request' then
    select r.department into v_dept from public.requests r where r.id = new.entity_id;
    if v_dept is not null then
      new.definition_snapshot := jsonb_set(new.definition_snapshot, '{steps}',
        (select coalesce(jsonb_agg(s || jsonb_build_object('department', v_dept) order by (s ->> 'step_no')::int), '[]'::jsonb)
           from jsonb_array_elements(new.definition_snapshot -> 'steps') s));
    end if;
  end if;
  return new;
end
$$;
create trigger trg_request_instance_department before insert on public.workflow_instances
  for each row execute function private.request_instance_department();

-- الأهلية: نفس D91-4، مع تمرير قسم الخطوة مؤهِّلاً (لا أثر على الصلاحيات بلا مؤهِّل)
create or replace function private.workflow_step_eligible(p_actor uuid, p_aal text, p_step jsonb, p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case
    when p_step ->> 'approver_user_id' is not null then
      p_actor = (p_step ->> 'approver_user_id')::uuid
      and exists (select 1 from public.profiles p where p.id = p_actor and p.active and not p.must_change_password)
    else exists (
      select 1 from jsonb_array_elements_text(p_step -> 'approver_permissions') perm
       where private.has_permission_for(p_actor, perm, case when p_step ->> 'scope' = 'entity_center' then p_center end, p_aal,
                                        p_step ->> 'department'))
  end
$$;

-- رئيس القسم يرى طلبات قسمه (والإدارة وصاحب الطلب ومشرف المركز كما هم)
create function private.dept_sees_request(p_department text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_department is not null and private.current_user_active()
     and private.has_permission_for((select auth.uid()), 'requests.approve:department', null, (select auth.jwt() ->> 'aal'), p_department)
$$;
drop policy requests_select on public.requests;
create policy requests_select on public.requests for select to authenticated
  using (private.can_see_request(center_id, requester_id) or private.dept_sees_request(department));

-- قسم الطلبية يُضبط وهي مسودة أو معادة (كنوعها، 7د)، فيُقرأ عند الإرسال وإنشاء المسار
create function private.set_request_department(p_id uuid, p_department text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_edit_request(r) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create')); end if;
  if r.status not in ('draft', 'returned') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_editable')); end if;
  if p_department is not null and p_department not in ('hifz', 'course') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('department')));
  end if;
  update public.requests set department = p_department where id = p_id returning * into r;
  return to_jsonb(r);
end
$$;
create function public.set_request_department(p_id uuid, p_department text) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_request_department(p_id, p_department) $$;

revoke all on function private.request_instance_department(), private.dept_sees_request(text),
  private.set_request_department(uuid, text), public.set_request_department(uuid, text) from public, anon;
grant execute on function private.dept_sees_request(text), private.set_request_department(uuid, text), public.set_request_department(uuid, text) to authenticated;
