-- D225 م-3: الذكاء الاصطناعي لخلايا تقرير المعلم غير المفهومة. الحد الشهري (private.ai_usage) يُستهلك هنا قبل كل طلب
-- إلى OpenRouter، لمن يملك رفع تقرير الحلقة نفسها؛ والطلب نفسه من مسار الخادم (المفتاح لا يغادر الخادم).

create function private.teacher_sheet_ai_consume(p_circle uuid, p_n int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s private.ai_settings;
  v_period date := date_trunc('month', now())::date;
  v_used int;
begin
  if not private.has_circle_perm('reports.import_teacher_sheet', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.import_teacher_sheet'));
  end if;
  if p_n is null or p_n not between 1 and 50 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('cells')));
  end if;
  select * into s from private.ai_settings where id for update;
  if not s.enabled or s.key_enc is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'ai_disabled')); end if;
  insert into private.ai_usage (period, requests) values (v_period, 0) on conflict (period) do nothing;
  select requests into v_used from private.ai_usage where period = v_period for update;
  if v_used + 1 > s.monthly_limit then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'ai_limit_reached')); end if;
  -- طلب واحد إلى OpenRouter لكل دفعة خلايا
  update private.ai_usage set requests = requests + 1 where period = v_period;
  return jsonb_build_object('used', v_used + 1, 'limit', s.monthly_limit);
end
$$;

revoke all on function private.teacher_sheet_ai_consume(uuid, int) from public, anon, authenticated;
grant execute on function private.teacher_sheet_ai_consume(uuid, int) to authenticated;
create function public.teacher_sheet_ai_consume(p_circle uuid, p_n int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.teacher_sheet_ai_consume(p_circle, p_n) $$;
revoke all on function public.teacher_sheet_ai_consume(uuid, int) from public, anon;
grant execute on function public.teacher_sheet_ai_consume(uuid, int) to authenticated;
