-- spec/32 ب-1 (D98): صندوق «بانتظار إجرائي»: كل ما ينتظر قرار المستخدم في قائمة واحدة، بالصلاحيات نفسها التي تفحصها دوال القرار.
-- قراءة فقط؛ لا يغيّر أي مسار.

create function private.my_pending_actions() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'since') from (
    -- مسارات الاعتماد (الطلبيات، نتائج الدورات، ...)
    select jsonb_build_object('kind', 'approval', 'type', a ->> 'entity_type', 'title', coalesce(a -> 'entity' ->> 'kind', 'طلب') || ' ' || coalesce(a -> 'entity' ->> 'number', '') || ': ' || coalesce(a -> 'entity' ->> 'title', ''),
                              'detail', 'الخطوة: ' || coalesce(a ->> 'step_name', '') || coalesce(' · ' || (a -> 'entity' ->> 'center'), '') || case when (a ->> 'escalated')::boolean then ' · مُصعَّد' else '' end,
                              'link', coalesce(a -> 'entity' ->> 'link', '/requests'), 'since', a ->> 'since') as x
      from jsonb_array_elements(private.my_pending_approvals(null)) a
    union all
    -- اختبارات بانتظار اعتماد الإنشاء أو اعتماد النتائج
    select jsonb_build_object('kind', 'exam', 'type', e.status, 'title', e.title,
                              'detail', case e.status when 'pending_approval' then 'اختبار بانتظار اعتماد إنشائه' else 'نتائج مرصودة بانتظار الاعتماد' end || ' · ' || c.name,
                              'link', '/exams/' || e.id, 'since', e.updated_at)
      from public.exams e join public.centers c on c.id = e.center_id
     where e.status in ('pending_approval', 'scored') and private.has_permission('exams.approve', e.center_id, private.exam_qualifier(e.kind))
    union all
    -- طلبات الشهادات (D93)
    select jsonb_build_object('kind', 'certificate', 'type', 'certificate', 'title', coalesce(ce.template_snapshot ->> 'title', 'شهادة') || ' · ' || p.full_name,
                              'detail', 'طلب شهادة بانتظار الموافقة · ' || c.name, 'link', '/certificates', 'since', ce.created_at)
      from public.certificates ce join public.centers c on c.id = ce.center_id join public.students s on s.id = ce.student_id join public.profiles p on p.id = s.profile_id
     where ce.status = 'pending_signatures' and private.has_permission('certificates.approve', ce.center_id)
    union all
    -- المصروفات والمكافآت
    select jsonb_build_object('kind', 'expense', 'type', 'expense', 'title', x.title, 'detail', 'مصروف بانتظار الموافقة · ' || x.amount || ' ' || x.currency,
                              'link', '/finance', 'since', x.created_at)
      from public.expenses x where x.status = 'pending' and private.has_permission('expenses.approve', null)
    union all
    select jsonb_build_object('kind', 'reward', 'type', 'student_reward', 'title', r.reason, 'detail', 'مكافأة بانتظار الموافقة · ' || r.amount || ' ' || r.currency,
                              'link', '/finance', 'since', r.created_at)
      from public.student_rewards r where r.status = 'proposed' and private.has_permission('rewards.approve', null)
    union all
    -- التقارير الشهرية المسودة (اعتمادها لمن يدير حلقات المركز)
    select jsonb_build_object('kind', 'monthly_report', 'type', 'monthly_report', 'title', 'التقرير الشهري: ' || ci.name,
                              'detail', to_char(m.period, 'YYYY-MM') || ' · ' || c.name, 'link', '/reports/monthly/' || m.id, 'since', m.updated_at)
      from public.monthly_reports m join public.circles ci on ci.id = m.circle_id join public.centers c on c.id = m.center_id
     where m.status = 'draft' and m.teacher_id is distinct from v_actor and private.has_permission('circles.manage', m.center_id)
  ) t), '[]'::jsonb);
end
$$;
revoke all on function private.my_pending_actions() from public, anon;
grant execute on function private.my_pending_actions() to authenticated;
create function public.my_pending_actions() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_pending_actions() $$;
revoke all on function public.my_pending_actions() from public, anon;
grant execute on function public.my_pending_actions() to authenticated;
