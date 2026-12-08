-- صندوق مشرف المركز (المستوى الأول): تُصفّى الشهادات بالحالة والمركز في الاستعلام نفسه قبل أي حد (لا بعد قصّ list_certificates العام)،
-- ويُعاد معرّف الاختبار للتجميع بالمعرّف لا بالعنوان. وصندوق الإدارة يعيد معرّف الاختبار والبرنامج للتجميع نفسه.
create function private.center_pending_certificates() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'serial', c.serial, 'student', p.full_name, 'center_id', c.center_id,
                   'center', ce.name, 'exam_id', c.related_entity_id, 'exam', c.data_snapshot ->> 'exam', 'program', c.data_snapshot ->> 'program',
                   'grade', c.data_snapshot ->> 'grade', 'score', c.data_snapshot ->> 'score') order by ce.name, c.related_entity_id, p.full_name), '[]'::jsonb)
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.status = 'pending_center' and private.current_user_active() and private.is_center_supervisor((select auth.uid()), c.center_id)
$$;
create function public.center_pending_certificates() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.center_pending_certificates() $$;
revoke all on function private.center_pending_certificates(), public.center_pending_certificates() from public, anon;
grant execute on function private.center_pending_certificates(), public.center_pending_certificates() to authenticated;

create or replace function private.certificate_approval_data() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('certificates.approve', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
  end if;
  return jsonb_build_object(
    'pending', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'serial', c.serial, 'student', p.full_name, 'title', c.template_snapshot ->> 'title',
                   'center', ce.name, 'related', coalesce(c.data_snapshot ->> 'course', c.data_snapshot ->> 'exam', c.justification),
                   'grade', c.data_snapshot ->> 'grade', 'score', c.data_snapshot ->> 'score', 'requested_by', r.full_name,
                   'exam_id', case when c.related_entity_type = 'exam' then c.related_entity_id end, 'center_id', c.center_id) order by ce.name, p.full_name)
        from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
        join public.centers ce on ce.id = c.center_id left join public.profiles r on r.id = c.requested_by
       where c.status = 'pending_signatures'), '[]'::jsonb),
    'signatories', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', p.full_name, 'title', g.title, 'has_signature', g.signature_key is not null) order by p.full_name)
        from public.signatories g join public.profiles p on p.id = g.user_id where g.active), '[]'::jsonb));
end
$$;
