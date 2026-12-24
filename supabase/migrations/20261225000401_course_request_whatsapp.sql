-- spec/125 §5-4: واتساب لمعتمِد خطوة مدير قسم الدورات (أو من صُعّدت إليه)، ولمدير الأكاديمية عند الاعتماد، عبر صف D283.

-- هل الطلب الآن عند خطوة مدير قسم الدورات
create function private.course_request_at_department(p_request uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.workflow_instances i
                  where i.entity_type = 'course_request' and i.entity_id = p_request and i.status = 'in_progress'
                    and private.workflow_current_step(i) -> 'approver_permissions' ? 'courses.request_approve')
$$;

create trigger notifications_course_request_wa after insert on public.notifications for each row
  when (new.kind in ('approval_pending', 'course_request_approved') and new.entity_type = 'course_request')
  execute function private.queue_staff_wa();

-- خطوة مشرف المركز بلا واتساب: يُحذف صفها قبل أن يُرسل (مشغّلان لا يصح فيهما استعلام في WHEN)
do $patch$
declare v_def text; v_new text;
begin
  v_def := pg_get_functiondef('private.queue_staff_wa()'::regprocedure);
  v_new := replace(v_def, 'where exists (select 1 from public.profiles p where p.id = new.user_id and p.account_kind = ''staff'');',
    'where exists (select 1 from public.profiles p where p.id = new.user_id and p.account_kind = ''staff'')
       and (new.entity_type is distinct from ''course_request'' or new.kind <> ''approval_pending''
            or private.course_request_at_department(new.entity_id));');
  if v_new = v_def then raise exception 'patch queue_staff_wa'; end if;
  execute v_new;

  -- ما بُتّ فيه قبل الإرسال لا يُرسل
  v_def := pg_get_functiondef('private.staff_wa_stale(public.staff_wa_queue)'::regprocedure);
  v_new := replace(v_def, 'else false end', 'when q.kind = ''approval_pending'' and q.entity_type = ''course_request'' then not private.course_request_at_department(q.entity_id)
    else false end');
  if v_new = v_def then raise exception 'patch staff_wa_stale'; end if;
  execute v_new;
end
$patch$;

revoke all on function private.course_request_at_department(uuid) from public, anon, authenticated;
