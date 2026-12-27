-- D293: حذف مسودة التقرير الإداري والبدء من جديد. التقرير الواحد لكل دورية وفترة ونطاق باقٍ (D290)،
-- والمعتمد لا يُحذف حتى يُعاد فتحه. نص المحذوف يبقى في سجل التدقيق.

-- الإدارة (من يملك الاعتماد) في نطاقاتها، ومدير القسم في قسمه وحده. والسكرتير يُعدّ ولا يحذف.
create function private.weekly_report_delete_scopes() returns text[]
language sql stable security definer set search_path = ''
as $$
  with heads as (
    select coalesce(bool_or(g.role = 'hifz_supervisor'), false) as h, coalesce(bool_or(g.role = 'courses_supervisor'), false) as c
      from public.user_global_roles g where g.user_id = (select auth.uid()))
  select coalesce(array_agg(s), '{}')
    from unnest(private.weekly_report_scopes('weekly_report.manage')) s, heads
   where s = any (private.weekly_report_scopes('weekly_report.approve'))
      or case s when 'hifz' then heads.h when 'course' then heads.c else heads.h and heads.c end
$$;

-- ما تعرضه الواجهة قبل الحذف: هل يُسمح به، وكم رقماً معدّلاً سيُمحى
create function private.weekly_report_draft_info(p_report uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('can_delete', r.status = 'draft' and r.scope = any (private.weekly_report_delete_scopes()),
           'edits', (select count(*) from public.weekly_admin_report_facts f where f.report_id = r.id and f.edited_value is not null))
    from public.weekly_admin_reports r where r.id = p_report
$$;

create function private.delete_weekly_admin_report(p_report uuid, p_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  perform private.weekly_report_guard('weekly_report.manage', p_report);
  r := private.weekly_report_lock(p_report, p_version, 'draft');
  if not r.scope = any (private.weekly_report_delete_scopes()) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'weekly_report.approve'));
  end if;
  -- الأرقام وسجل الطباعة يُحذفان معه، وإشعار طباعته رابط إلى صفحة لم تعد موجودة
  delete from public.notifications where entity_type = 'weekly_admin_report' and entity_id = p_report;
  delete from public.weekly_admin_reports where id = p_report;
  return jsonb_build_object('ok', true);
end
$$;

-- عملية واحدة: إن تعذّر الإنشاء بقيت المسودة كما كانت
create function private.restart_weekly_admin_report(p_report uuid, p_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  perform private.weekly_report_guard('weekly_report.manage', p_report);
  select * into r from public.weekly_admin_reports where id = p_report;
  perform private.delete_weekly_admin_report(p_report, p_version);
  return private.create_weekly_admin_report(r.week_start, r.period_type, r.scope);
end
$$;

create or replace function private.list_weekly_admin_reports() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_scopes text[] := private.weekly_report_scopes('weekly_report.manage');
begin
  if cardinality(v_scopes) = 0 then perform private.raise_error('forbidden', jsonb_build_object('permission', 'weekly_report.manage')); end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'period_type', r.period_type, 'scope', r.scope, 'week_start', r.week_start, 'week_end', r.week_end, 'status', r.status,
             'version', r.version, 'facts_at', r.facts_at,
             'works', jsonb_array_length(r.works), 'updated_at', r.updated_at,
             'author', (select p.full_name from public.profiles p where p.id = r.created_by))
             || private.weekly_report_print_info(r.id) || private.weekly_report_draft_info(r.id) order by r.week_end desc, r.period_type, r.scope)
      from public.weekly_admin_reports r where r.scope = any (v_scopes)), '[]'::jsonb);
end
$$;

do $patch$
declare
  v_def text := pg_get_functiondef('private.get_weekly_admin_report(uuid)'::regprocedure);
  v_new text;
begin
  v_new := replace(v_def, '|| private.weekly_report_print_info(r.id);', '|| private.weekly_report_print_info(r.id) || private.weekly_report_draft_info(r.id);');
  if v_new = v_def then raise exception 'D293: get_weekly_admin_report تغيّرت'; end if;
  execute v_new;
end
$patch$;

create function public.delete_weekly_admin_report(p_report uuid, p_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.delete_weekly_admin_report(p_report, p_version) $$;
create function public.restart_weekly_admin_report(p_report uuid, p_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.restart_weekly_admin_report(p_report, p_version) $$;

revoke all on function private.weekly_report_delete_scopes(), private.weekly_report_draft_info(uuid) from public, anon, authenticated;
revoke all on function private.delete_weekly_admin_report(uuid, int), public.delete_weekly_admin_report(uuid, int),
  private.restart_weekly_admin_report(uuid, int), public.restart_weekly_admin_report(uuid, int) from public, anon;
grant execute on function private.delete_weekly_admin_report(uuid, int), public.delete_weekly_admin_report(uuid, int),
  private.restart_weekly_admin_report(uuid, int), public.restart_weekly_admin_report(uuid, int) to authenticated;
