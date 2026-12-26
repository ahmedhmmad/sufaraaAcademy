-- spec/129 (D291): مدير التحفيظ ومدير الدورات يُعدّ كل منهما التقارير الإدارية لقسمه وحده، وطباعته تصل إلى مدير الأكاديمية.
-- الصلاحية بمؤهِّل النوع (h/c) في 20261227000101؛ وهنا تفحص كل دالة نطاق التقرير نفسه، لا الصلاحية وحدها.

-- ---------------------------------------------------------------- النطاقات المسموحة
-- «كلاهما» لمن يملك النوعين (الإدارة والسكرتير بلا مؤهِّل، أو من يجمع القسمين)
create function private.weekly_report_scopes(p_perm text) returns text[]
language plpgsql stable security definer set search_path = ''
as $$
declare
  h boolean;
  c boolean;
begin
  if not private.current_user_active() then return '{}'; end if;
  h := private.has_permission(p_perm, null, 'hifz');
  c := private.has_permission(p_perm, null, 'course');
  return array_remove(array[case when h and c then 'both' end, case when h then 'hifz' end, case when c then 'course' end], null);
end
$$;

create function private.weekly_report_guard(p_perm text, p_report uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_scopes text[] := private.weekly_report_scopes(p_perm);
  v_scope text;
begin
  if cardinality(v_scopes) > 0 then
    select scope into v_scope from public.weekly_admin_reports where id = p_report;
    if not found then perform private.raise_error('not_found'); end if;
  end if;
  if v_scope is null or not v_scope = any (v_scopes) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', p_perm));
  end if;
end
$$;

-- ---------------------------------------------------------------- آخر طباعة من مدير القسم
-- جدول مستقل: تسجيل الطباعة لا يغيّر نسخة التقرير (version) التي يحررها غيره
create table public.weekly_admin_report_prints (
  report_id uuid primary key references public.weekly_admin_reports (id) on delete cascade,
  printed_at timestamptz not null default now(),
  printed_by uuid not null,
  -- بصمة ما طُبع، ليُعرف أن التقرير تغيّر بعدها
  content text not null
);
alter table public.weekly_admin_report_prints enable row level security;
alter table public.weekly_admin_report_prints force row level security;
revoke all on public.weekly_admin_report_prints from anon, authenticated;

-- بصمة ما يظهر على الورق: النص، والمخفي، والقيم النهائية ونجمتها. الاعتماد وتحديث لم يغيّر رقماً لا يغيّرانها
create function private.weekly_report_content(p_report uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select md5(jsonb_build_array(r.summary, r.works, r.next_steps, r.notes, to_jsonb(r.hidden), (
           select jsonb_agg(jsonb_build_array(f.kind, f.center_id, f.center_name, f.metric, coalesce(f.edited_value, f.site_value), f.edited_value is not null)
                    order by f.kind, f.center_id, f.metric)
             from public.weekly_admin_report_facts f where f.report_id = r.id))::text)
    from public.weekly_admin_reports r where r.id = p_report
$$;

create function private.weekly_report_print_info(p_report uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce((
    select jsonb_build_object('printed_at', x.printed_at, 'printed_by', (select p.full_name from public.profiles p where p.id = x.printed_by),
             'printed_stale', x.content is distinct from private.weekly_report_content(x.report_id))
      from public.weekly_admin_report_prints x where x.report_id = p_report),
    '{"printed_at": null, "printed_by": null, "printed_stale": false}'::jsonb)
$$;

-- تُستدعى عند PDF ونسخة الطباعة وExcel. تسجّل طباعة مدير القسم وحده، وتُشعر مدير الأكاديمية أول مرة وعند طباعة نسخة تغيّرت.
create function private.record_weekly_admin_print(p_report uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.weekly_admin_reports;
  v_uid uuid := (select auth.uid());
  v_old text;
  v_new text;
  v_user uuid;
begin
  perform private.weekly_report_guard('weekly_report.manage', p_report);
  -- «عرض ك» للقراءة فقط؛ والإدارة والسكرتير طباعتهم لا تُسجَّل
  if private.view_as_active()
     or not exists (select 1 from public.user_global_roles g where g.user_id = v_uid and g.role in ('hifz_supervisor', 'courses_supervisor'))
     or private.has_permission('weekly_report.approve', null) then
    return jsonb_build_object('recorded', false);
  end if;
  -- القفل يمنع إشعارين لطباعتين متزامنتين
  select * into r from public.weekly_admin_reports where id = p_report for update;
  v_new := private.weekly_report_content(p_report);
  select content into v_old from public.weekly_admin_report_prints where report_id = p_report;
  insert into public.weekly_admin_report_prints (report_id, printed_by, content) values (p_report, v_uid, v_new)
    on conflict (report_id) do update set printed_at = now(), printed_by = excluded.printed_by, content = excluded.content;
  if v_old is distinct from v_new then
    for v_user in select g.user_id from public.user_global_roles g
                   where g.role = 'academy_director' and g.user_id <> v_uid
                     and private.has_permission_for(g.user_id, 'weekly_report.manage', null, null, r.scope) loop
      perform private.notify(v_user, 'admin_report_printed',
        case when v_old is not null then 'طُبعت نسخة معدّلة من تقرير إداري' when r.status = 'draft' then 'تقرير إداري بانتظار الاعتماد' else 'طُبع تقرير إداري معتمد' end,
        'التقرير الإداري ' || case r.period_type when 'week' then 'الأسبوعي' when 'month' then 'الشهري' else 'السنوي' end
          || case r.scope when 'hifz' then ': حلقات التحفيظ' when 'course' then ': الدورات' else '' end
          || '، من ' || r.week_start || ' إلى ' || r.week_end
          || '. طبعه ' || coalesce((select p.full_name from public.profiles p where p.id = v_uid), '—'),
        '/reports/weekly/' || p_report, 'weekly_admin_report', p_report);
    end loop;
  end if;
  return jsonb_build_object('recorded', true);
end
$$;

-- ---------------------------------------------------------------- القائمة والإنشاء
create or replace function private.list_weekly_admin_reports() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_scopes text[] := private.weekly_report_scopes('weekly_report.manage');
begin
  if cardinality(v_scopes) = 0 then perform private.raise_error('forbidden', jsonb_build_object('permission', 'weekly_report.manage')); end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'period_type', r.period_type, 'scope', r.scope, 'week_start', r.week_start, 'week_end', r.week_end, 'status', r.status,
             'works', jsonb_array_length(r.works), 'updated_at', r.updated_at,
             'author', (select p.full_name from public.profiles p where p.id = r.created_by))
             || private.weekly_report_print_info(r.id) order by r.week_end desc, r.period_type, r.scope)
      from public.weekly_admin_reports r where r.scope = any (v_scopes)), '[]'::jsonb);
end
$$;

-- ---------------------------------------------------------------- فحص النطاق في بقية الدوال
do $patch$
declare
  f regprocedure;
  v_def text;
  v_new text;
begin
  foreach f in array array[
    'private.get_weekly_admin_report(uuid)', 'private.save_weekly_admin_report(uuid,int,text,jsonb,jsonb,text)', 'private.refresh_weekly_admin_facts(uuid,int)',
    'private.set_weekly_admin_facts(uuid,text,uuid,jsonb,jsonb,text)', 'private.set_weekly_admin_hidden(uuid,int,text[])',
    'private.approve_weekly_admin_report(uuid,int)', 'private.reopen_weekly_admin_report(uuid,int,text)']::regprocedure[] loop
    v_def := pg_get_functiondef(f);
    v_new := regexp_replace(v_def, 'weekly_report_guard\((''weekly_report\.[a-z]+'')\)', 'weekly_report_guard(\1, p_report)');
    if v_new = v_def then raise exception 'spec/129: % تغيّرت', f; end if;
    execute v_new;
  end loop;

  v_def := pg_get_functiondef('private.create_weekly_admin_report(date,text,text)'::regprocedure);
  -- الصلاحية أولاً (كما كانت)، ثم صحة المدخلات، ثم النطاق
  v_new := replace(v_def, 'perform private.weekly_report_guard(''weekly_report.manage'');',
    'if not coalesce(p_scope = any (private.weekly_report_scopes(''weekly_report.manage'')), false)
     and (cardinality(private.weekly_report_scopes(''weekly_report.manage'')) = 0 or p_scope in (''hifz'', ''course'', ''both'')) then
    perform private.raise_error(''forbidden'', jsonb_build_object(''permission'', ''weekly_report.manage''));
  end if;');
  if v_new = v_def then raise exception 'spec/129: create_weekly_admin_report تغيّرت'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.get_weekly_admin_report(uuid)'::regprocedure);
  v_new := replace(v_def, 'private.has_permission(''weekly_report.approve'', null)', 'r.scope = any (private.weekly_report_scopes(''weekly_report.approve''))');
  if v_new = v_def then raise exception 'spec/129: get_weekly_admin_report (الاعتماد) تغيّرت'; end if;
  v_def := v_new;
  -- مدير القسم لا تُعرض عليه أعمال تقارير «كلاهما»
  v_new := replace(v_def, 'and (r.scope = ''both'' or q.scope in (r.scope, ''both''))', 'and (r.scope = ''both'' or q.scope in (r.scope, ''both'')) and q.scope = any (private.weekly_report_scopes(''weekly_report.manage''))');
  if v_new = v_def then raise exception 'spec/129: get_weekly_admin_report (الأعمال) تغيّرت'; end if;
  v_def := v_new;
  v_new := replace(v_def, 'from public.weekly_admin_report_facts f where f.report_id = r.id), ''[]''::jsonb));', 'from public.weekly_admin_report_facts f where f.report_id = r.id), ''[]''::jsonb)) || private.weekly_report_print_info(r.id);');
  if v_new = v_def then raise exception 'spec/129: get_weekly_admin_report (الطباعة) تغيّرت'; end if;
  execute v_new;
end
$patch$;
drop function private.weekly_report_guard(text);

-- ---------------------------------------------------------------- الواجهة العامة
create function public.record_weekly_admin_print(p_report uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.record_weekly_admin_print(p_report) $$;
-- نطاقات المستخدم الحالي، لنموذج الإنشاء والتصفية (العرض فقط)
create function private.my_weekly_report_scopes() returns text[]
language sql stable security definer set search_path = '' as $$ select private.weekly_report_scopes('weekly_report.manage') $$;
create function public.my_weekly_report_scopes() returns text[]
language sql stable security invoker set search_path = '' as $$ select private.my_weekly_report_scopes() $$;

revoke all on function private.weekly_report_scopes(text), private.weekly_report_guard(text, uuid), private.weekly_report_content(uuid),
  private.weekly_report_print_info(uuid) from public, anon, authenticated;
revoke all on function private.record_weekly_admin_print(uuid), public.record_weekly_admin_print(uuid),
  private.my_weekly_report_scopes(), public.my_weekly_report_scopes() from public, anon;
grant execute on function private.record_weekly_admin_print(uuid), public.record_weekly_admin_print(uuid),
  private.my_weekly_report_scopes(), public.my_weekly_report_scopes() to authenticated;
