-- إصلاح D289: إنشاء التقرير وتحديث أرقامه كانا يفشلان من الموقع بـ«DELETE requires a WHERE clause».
-- اتصال الموقع (authenticator) يحمّل safeupdate الذي يرفض delete بلا where، واتصال postgres لا يحمّله.
create or replace function private.weekly_admin_load_facts(p_report uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  select * into r from public.weekly_admin_reports where id = p_report;
  create temp table if not exists pg_temp.weekly_facts_new (center_id uuid, center_name text, kind text, metric text, value int) on commit drop;
  truncate pg_temp.weekly_facts_new;
  insert into pg_temp.weekly_facts_new select * from private.weekly_admin_facts(r.week_start, r.week_end);

  delete from public.weekly_admin_report_facts f
   where f.report_id = p_report
     and not exists (select 1 from pg_temp.weekly_facts_new n where n.center_id = f.center_id and n.kind = f.kind)
     and not exists (select 1 from public.weekly_admin_report_facts e
                      where e.report_id = p_report and e.center_id = f.center_id and e.kind = f.kind and e.edited_value is not null);
  update public.weekly_admin_report_facts f set site_value = 0
   where f.report_id = p_report and not exists (select 1 from pg_temp.weekly_facts_new n where n.center_id = f.center_id and n.kind = f.kind);
  insert into public.weekly_admin_report_facts (report_id, center_id, center_name, kind, metric, site_value)
    select p_report, n.center_id, n.center_name, n.kind, n.metric, n.value from pg_temp.weekly_facts_new n
  on conflict (report_id, kind, center_id, metric) do update set site_value = excluded.site_value, center_name = excluded.center_name;
end
$$;
