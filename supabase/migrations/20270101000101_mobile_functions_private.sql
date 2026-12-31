-- دوال التطبيق (الإصدار، والقياسات، وإشعارات أندرويد) كانت SECURITY DEFINER في public خلاف القاعدة (01_rls_coverage).
-- التنفيذ ينتقل إلى private، ويبقى في public غلاف بالاسم والمعاملات والصلاحيات نفسها (نمط 20261129001401).
-- غلاف mobile_policy متنه محلَّل (return) لأن الزائر بلا USAGE على private.

alter function public.mobile_policy() set schema private;
create function public.mobile_policy() returns jsonb
language sql stable security invoker set search_path = ''
return private.mobile_policy();
revoke all on function private.mobile_policy(), public.mobile_policy() from public, anon, authenticated, service_role;
grant execute on function private.mobile_policy(), public.mobile_policy() to anon, authenticated;

alter function public.mobile_health() set schema private;
create function public.mobile_health() returns jsonb
language sql stable security invoker set search_path = ''
return private.mobile_health();
revoke all on function private.mobile_health(), public.mobile_health() from public, anon, authenticated, service_role;
grant execute on function private.mobile_health(), public.mobile_health() to authenticated;

alter function public.record_mobile_health(uuid, jsonb) set schema private;
create function public.record_mobile_health(p_device uuid, p_metrics jsonb) returns void
language sql volatile security invoker set search_path = ''
return private.record_mobile_health($1, $2);
revoke all on function private.record_mobile_health(uuid, jsonb), public.record_mobile_health(uuid, jsonb) from public, anon, authenticated, service_role;
grant execute on function private.record_mobile_health(uuid, jsonb), public.record_mobile_health(uuid, jsonb) to authenticated;

alter function public.set_mobile_policy(text, text, text, boolean, text, boolean) set schema private;
create function public.set_mobile_policy(p_latest text, p_minimum text, p_notes text, p_maintenance boolean, p_notice text, p_available boolean) returns void
language sql volatile security invoker set search_path = ''
return private.set_mobile_policy($1, $2, $3, $4, $5, $6);
revoke all on function private.set_mobile_policy(text, text, text, boolean, text, boolean), public.set_mobile_policy(text, text, text, boolean, text, boolean) from public, anon, authenticated, service_role;
grant execute on function private.set_mobile_policy(text, text, text, boolean, text, boolean), public.set_mobile_policy(text, text, text, boolean, text, boolean) to authenticated;

alter function public.open_mobile_notification(uuid) set schema private;
create function public.open_mobile_notification(p_id uuid) returns jsonb
language sql volatile security invoker set search_path = ''
return private.open_mobile_notification($1);
revoke all on function private.open_mobile_notification(uuid), public.open_mobile_notification(uuid) from public, anon, authenticated, service_role;
grant execute on function private.open_mobile_notification(uuid), public.open_mobile_notification(uuid) to authenticated;

alter function public.admin_android_claim(uuid) set schema private;
create function public.admin_android_claim(p_lease uuid) returns table (notification_id uuid, device_id uuid, token text)
language sql volatile security invoker set search_path = ''
as $$ select * from private.admin_android_claim($1) $$;
revoke all on function private.admin_android_claim(uuid), public.admin_android_claim(uuid) from public, anon, authenticated, service_role;
grant execute on function private.admin_android_claim(uuid), public.admin_android_claim(uuid) to service_role;

alter function public.admin_android_claim_v2(uuid) set schema private;
create function public.admin_android_claim_v2(p_lease uuid) returns table (notification_id uuid, device_id uuid, token text, message_title text)
language sql volatile security invoker set search_path = ''
as $$ select * from private.admin_android_claim_v2($1) $$;
revoke all on function private.admin_android_claim_v2(uuid), public.admin_android_claim_v2(uuid) from public, anon, authenticated, service_role;
grant execute on function private.admin_android_claim_v2(uuid), public.admin_android_claim_v2(uuid) to service_role;

alter function public.admin_android_finish(uuid, uuid, uuid, text, text) set schema private;
create function public.admin_android_finish(p_lease uuid, p_notification uuid, p_device uuid, p_result text, p_token text) returns void
language sql volatile security invoker set search_path = ''
return private.admin_android_finish($1, $2, $3, $4, $5);
revoke all on function private.admin_android_finish(uuid, uuid, uuid, text, text), public.admin_android_finish(uuid, uuid, uuid, text, text) from public, anon, authenticated, service_role;
grant execute on function private.admin_android_finish(uuid, uuid, uuid, text, text), public.admin_android_finish(uuid, uuid, uuid, text, text) to service_role;

notify pgrst, 'reload schema';
