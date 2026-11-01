-- المرحلة 8: تفاصيل شهادة لمن يقرؤها (صفحتها، ومسارا تنزيل PDF وطلب الإصدار يفحصان الوصول بها).
create function private.certificate_detail(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_read_certificate(c.id) then
    to_jsonb(c) - 'seal' - 'pdf_key' || jsonb_build_object('student', p.full_name, 'center', ce.name,
      'has_pdf', c.pdf_key is not null, 'can_revoke', c.status = 'issued' and private.has_permission('certificates.revoke', c.center_id))
  end
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.id = p_cert
$$;
revoke all on function private.certificate_detail(uuid) from public, anon;
grant execute on function private.certificate_detail(uuid) to authenticated;
create function public.certificate_detail(p_cert uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.certificate_detail(p_cert) $$;
revoke all on function public.certificate_detail(uuid) from public, anon;
grant execute on function public.certificate_detail(uuid) to authenticated;
