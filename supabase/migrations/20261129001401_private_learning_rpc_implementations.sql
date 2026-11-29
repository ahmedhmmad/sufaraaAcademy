-- Keep the public RPC signatures and grants, with privileged implementations in private.
-- Parsed SQL bodies bind to the implementation at definition time. The catalog
-- needs EXECUTE on its implementation for anon, without USAGE on private.

alter function public.admin_claim_subscription_confirmation() set schema private;
create function public.admin_claim_subscription_confirmation()
returns jsonb
language sql security invoker set search_path = ''
return private.admin_claim_subscription_confirmation();
revoke all on function public.admin_claim_subscription_confirmation() from public, anon, authenticated, service_role;
grant execute on function public.admin_claim_subscription_confirmation() to service_role;

alter function public.admin_finish_subscription_confirmation(uuid,text,text,integer) set schema private;
create function public.admin_finish_subscription_confirmation(p_attempt uuid, p_status text, p_provider_id text, p_http_status integer)
returns boolean
language sql security invoker set search_path = ''
return private.admin_finish_subscription_confirmation($1, $2, $3, $4);
revoke all on function public.admin_finish_subscription_confirmation(uuid,text,text,integer) from public, anon, authenticated, service_role;
grant execute on function public.admin_finish_subscription_confirmation(uuid,text,text,integer) to service_role;

alter function public.admin_learning_meeting_claim(text) set schema private;
create function public.admin_learning_meeting_claim(p_provider text)
returns jsonb
language sql security invoker set search_path = ''
return private.admin_learning_meeting_claim($1);
revoke all on function public.admin_learning_meeting_claim(text) from public, anon, authenticated, service_role;
grant execute on function public.admin_learning_meeting_claim(text) to service_role;

alter function public.admin_learning_meeting_finish(uuid,uuid,text,text,text) set schema private;
create function public.admin_learning_meeting_finish(p_id uuid, p_attempt uuid, p_status text, p_url text, p_ref text)
returns void
language sql security invoker set search_path = ''
return private.admin_learning_meeting_finish($1, $2, $3, $4, $5);
revoke all on function public.admin_learning_meeting_finish(uuid,uuid,text,text,text) from public, anon, authenticated, service_role;
grant execute on function public.admin_learning_meeting_finish(uuid,uuid,text,text,text) to service_role;

alter function public.admin_learning_teams_claim() set schema private;
create function public.admin_learning_teams_claim()
returns jsonb
language sql security invoker set search_path = ''
return private.admin_learning_teams_claim();
revoke all on function public.admin_learning_teams_claim() from public, anon, authenticated, service_role;
grant execute on function public.admin_learning_teams_claim() to service_role;

alter function public.admin_learning_teams_finish(uuid,text) set schema private;
create function public.admin_learning_teams_finish(p_slot uuid, p_url text)
returns void
language sql security invoker set search_path = ''
return private.admin_learning_teams_finish($1, $2);
revoke all on function public.admin_learning_teams_finish(uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.admin_learning_teams_finish(uuid,text) to service_role;

alter function public.admin_learning_whatsapp_claim() set schema private;
create function public.admin_learning_whatsapp_claim()
returns jsonb
language sql security invoker set search_path = ''
return private.admin_learning_whatsapp_claim();
revoke all on function public.admin_learning_whatsapp_claim() from public, anon, authenticated, service_role;
grant execute on function public.admin_learning_whatsapp_claim() to service_role;

alter function public.admin_learning_whatsapp_finish(uuid,integer,text) set schema private;
create function public.admin_learning_whatsapp_finish(p_id uuid, p_attempt integer, p_status text)
returns void
language sql security invoker set search_path = ''
return private.admin_learning_whatsapp_finish($1, $2, $3);
revoke all on function public.admin_learning_whatsapp_finish(uuid,integer,text) from public, anon, authenticated, service_role;
grant execute on function public.admin_learning_whatsapp_finish(uuid,integer,text) to service_role;

alter function public.learning_admin_applications(uuid,text) set schema private;
create function public.learning_admin_applications(p_student uuid DEFAULT NULL::uuid, p_status text DEFAULT 'open'::text)
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_admin_applications($1, $2);
revoke all on function public.learning_admin_applications(uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_admin_applications(uuid,text) to authenticated;

alter function public.learning_admin_publish_slots(uuid,uuid,timestamp without time zone,text,integer,integer,integer) set schema private;
create function public.learning_admin_publish_slots(p_circle uuid, p_teacher uuid, p_local timestamp without time zone, p_timezone text, p_minutes integer, p_capacity integer, p_weeks integer)
returns integer
language sql security invoker set search_path = ''
return private.learning_admin_publish_slots($1, $2, $3, $4, $5, $6, $7);
revoke all on function public.learning_admin_publish_slots(uuid,uuid,timestamp without time zone,text,integer,integer,integer) from public, anon, authenticated, service_role;
grant execute on function public.learning_admin_publish_slots(uuid,uuid,timestamp without time zone,text,integer,integer,integer) to authenticated;

alter function public.learning_admin_schedule(uuid) set schema private;
create function public.learning_admin_schedule(p_circle uuid DEFAULT NULL::uuid)
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_admin_schedule($1);
revoke all on function public.learning_admin_schedule(uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_admin_schedule(uuid) to authenticated;

alter function public.learning_application_options() set schema private;
create function public.learning_application_options()
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_application_options();
revoke all on function public.learning_application_options() from public, anon, authenticated, service_role;
grant execute on function public.learning_application_options() to authenticated;

alter function public.learning_book(uuid,uuid) set schema private;
create function public.learning_book(p_slot uuid, p_student uuid)
returns void
language sql security invoker set search_path = ''
return private.learning_book($1, $2);
revoke all on function public.learning_book(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_book(uuid,uuid) to authenticated;

alter function public.learning_cancel_application(uuid) set schema private;
create function public.learning_cancel_application(p_application uuid)
returns void
language sql security invoker set search_path = ''
return private.learning_cancel_application($1);
revoke all on function public.learning_cancel_application(uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_cancel_application(uuid) to authenticated;

alter function public.learning_catalog() set schema private;
create function public.learning_catalog()
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_catalog();
revoke all on function public.learning_catalog() from public, anon, authenticated, service_role;
grant execute on function public.learning_catalog() to anon, authenticated;

alter function public.learning_catalog_admin() set schema private;
create function public.learning_catalog_admin()
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_catalog_admin();
revoke all on function public.learning_catalog_admin() from public, anon, authenticated, service_role;
grant execute on function public.learning_catalog_admin() to authenticated;

alter function public.learning_catalog_save(uuid,integer,text,jsonb) set schema private;
create function public.learning_catalog_save(p_program uuid, p_version integer, p_action text, p_offer jsonb)
returns void
language sql security invoker set search_path = ''
return private.learning_catalog_save($1, $2, $3, $4);
revoke all on function public.learning_catalog_save(uuid,integer,text,jsonb) from public, anon, authenticated, service_role;
grant execute on function public.learning_catalog_save(uuid,integer,text,jsonb) to authenticated;

alter function public.learning_link_meeting_host(text,uuid,text) set schema private;
create function public.learning_link_meeting_host(p_provider text, p_teacher uuid, p_email text)
returns void
language sql security invoker set search_path = ''
return private.learning_link_meeting_host($1, $2, $3);
revoke all on function public.learning_link_meeting_host(text,uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_link_meeting_host(text,uuid,text) to authenticated;

alter function public.learning_manage_slot(uuid,uuid,text,text) set schema private;
create function public.learning_manage_slot(p_slot uuid, p_student uuid, p_action text, p_url text)
returns void
language sql security invoker set search_path = ''
return private.learning_manage_slot($1, $2, $3, $4);
revoke all on function public.learning_manage_slot(uuid,uuid,text,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_manage_slot(uuid,uuid,text,text) to authenticated;

alter function public.learning_manual_reminder(uuid,uuid) set schema private;
create function public.learning_manual_reminder(p_slot uuid, p_student uuid)
returns boolean
language sql security invoker set search_path = ''
return private.learning_manual_reminder($1, $2);
revoke all on function public.learning_manual_reminder(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_manual_reminder(uuid,uuid) to authenticated;

alter function public.learning_meeting_settings() set schema private;
create function public.learning_meeting_settings()
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_meeting_settings();
revoke all on function public.learning_meeting_settings() from public, anon, authenticated, service_role;
grant execute on function public.learning_meeting_settings() to authenticated;

alter function public.learning_publish_slots(uuid,timestamp without time zone,text,integer,integer,integer,text) set schema private;
create function public.learning_publish_slots(p_circle uuid, p_local timestamp without time zone, p_timezone text, p_minutes integer, p_capacity integer, p_weeks integer, p_teams_url text)
returns integer
language sql security invoker set search_path = ''
return private.learning_publish_slots($1, $2, $3, $4, $5, $6, $7);
revoke all on function public.learning_publish_slots(uuid,timestamp without time zone,text,integer,integer,integer,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_publish_slots(uuid,timestamp without time zone,text,integer,integer,integer,text) to authenticated;

alter function public.learning_reschedule_slot(uuid,timestamp without time zone,text,integer,timestamp with time zone,timestamp with time zone) set schema private;
create function public.learning_reschedule_slot(p_slot uuid, p_local timestamp without time zone, p_timezone text, p_minutes integer, p_expected timestamp with time zone, p_expected_end timestamp with time zone)
returns void
language sql security invoker set search_path = ''
return private.learning_reschedule_slot($1, $2, $3, $4, $5, $6);
revoke all on function public.learning_reschedule_slot(uuid,timestamp without time zone,text,integer,timestamp with time zone,timestamp with time zone) from public, anon, authenticated, service_role;
grant execute on function public.learning_reschedule_slot(uuid,timestamp without time zone,text,integer,timestamp with time zone,timestamp with time zone) to authenticated;

alter function public.learning_review_application(uuid,text,uuid,text,text) set schema private;
create function public.learning_review_application(p_application uuid, p_action text, p_circle uuid, p_note text, p_reference text)
returns void
language sql security invoker set search_path = ''
return private.learning_review_application($1, $2, $3, $4, $5);
revoke all on function public.learning_review_application(uuid,text,uuid,text,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_review_application(uuid,text,uuid,text,text) to authenticated;

alter function public.learning_schedule() set schema private;
create function public.learning_schedule()
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_schedule();
revoke all on function public.learning_schedule() from public, anon, authenticated, service_role;
grant execute on function public.learning_schedule() to authenticated;

alter function public.learning_set_meeting_provider(text) set schema private;
create function public.learning_set_meeting_provider(p_provider text)
returns void
language sql security invoker set search_path = ''
return private.learning_set_meeting_provider($1);
revoke all on function public.learning_set_meeting_provider(text) from public, anon, authenticated, service_role;
grant execute on function public.learning_set_meeting_provider(text) to authenticated;

alter function public.learning_slot_booking_policy(uuid,uuid) set schema private;
create function public.learning_slot_booking_policy(p_slot uuid, p_student uuid)
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_slot_booking_policy($1, $2);
revoke all on function public.learning_slot_booking_policy(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_slot_booking_policy(uuid,uuid) to authenticated;

alter function public.learning_slot_provider(uuid,uuid) set schema private;
create function public.learning_slot_provider(p_slot uuid, p_student uuid)
returns text
language sql stable security invoker set search_path = ''
return private.learning_slot_provider($1, $2);
revoke all on function public.learning_slot_provider(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_slot_provider(uuid,uuid) to authenticated;

alter function public.learning_submit_application(text,uuid,text,text,text,numeric,text) set schema private;
create function public.learning_submit_application(p_code text, p_student uuid, p_email text, p_language text, p_pricing text, p_amount numeric, p_currency text)
returns uuid
language sql security invoker set search_path = ''
return private.learning_submit_application($1, $2, $3, $4, $5, $6, $7);
revoke all on function public.learning_submit_application(text,uuid,text,text,text,numeric,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_submit_application(text,uuid,text,text,text,numeric,text) to authenticated;

alter function public.learning_teams_link_host(uuid,uuid) set schema private;
create function public.learning_teams_link_host(p_teacher uuid, p_host uuid)
returns void
language sql security invoker set search_path = ''
return private.learning_teams_link_host($1, $2);
revoke all on function public.learning_teams_link_host(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.learning_teams_link_host(uuid,uuid) to authenticated;

alter function public.learning_teams_settings() set schema private;
create function public.learning_teams_settings()
returns jsonb
language sql stable security invoker set search_path = ''
return private.learning_teams_settings();
revoke all on function public.learning_teams_settings() from public, anon, authenticated, service_role;
grant execute on function public.learning_teams_settings() to authenticated;

alter function public.learning_whatsapp_preference(boolean,text) set schema private;
create function public.learning_whatsapp_preference(p_enabled boolean, p_timezone text)
returns jsonb
language sql security invoker set search_path = ''
return private.learning_whatsapp_preference($1, $2);
revoke all on function public.learning_whatsapp_preference(boolean,text) from public, anon, authenticated, service_role;
grant execute on function public.learning_whatsapp_preference(boolean,text) to authenticated;

alter function public.my_learning_applications() set schema private;
create function public.my_learning_applications()
returns jsonb
language sql stable security invoker set search_path = ''
return private.my_learning_applications();
revoke all on function public.my_learning_applications() from public, anon, authenticated, service_role;
grant execute on function public.my_learning_applications() to authenticated;

notify pgrst, 'reload schema';
