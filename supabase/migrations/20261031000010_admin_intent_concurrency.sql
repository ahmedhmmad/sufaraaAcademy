-- authorize_admin_action تحت التزامن (مراجعة 2026-10-31): طلبان متزامنان أولان بمفتاح التكرار نفسه كانا يجدان «لا نية سابقة»
-- معاً فيُدرجان المحاولة 1، ويفشل أحدهما بانتهاك الفرادة كخطأ داخلي (500). الآن قفل استشاري على (الفاعل، المفتاح) طوال
-- المعاملة: الثاني ينتظر، ثم يجد نية الأول فيعيدها (التكرار كما في AC-1.4)، أو in_progress إن بدأ تنفيذها.

create or replace function private.authorize_admin_action(
  p_op text, p_center uuid, p_payload jsonb, p_idempotency_key uuid
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_aal text := (select auth.jwt() ->> 'aal');
  v_hash text := private.payload_hash(p_payload);
  v_prev private.admin_intents;
  v_reason text;
  v_new private.admin_intents;
begin
  if v_actor is null then
    perform private.raise_error('unauthenticated');
  end if;
  if not private.current_user_active() then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'inactive'));
  end if;
  if p_op is null or p_idempotency_key is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('operation', 'idempotency_key')));
  end if;

  -- طلبان متزامنان بالمفتاح نفسه: يُسلسَلان (الثاني ينتظر الأول ثم يرى نيته) بدل أن يتسابقا على الإدراج
  perform pg_advisory_xact_lock(hashtextextended('admin_intent:' || v_actor::text || ':' || p_idempotency_key::text, 0));

  -- التكرار: نفس المفتاح
  select * into v_prev from private.admin_intents
  where actor_id = v_actor and idempotency_key = p_idempotency_key
  order by attempt desc limit 1 for update;

  if found then
    if v_prev.payload_hash <> v_hash or v_prev.operation <> p_op then
      perform private.raise_error('idempotency_key_reused');
    end if;
    if v_prev.status = 'succeeded' then
      return jsonb_build_object('status', 'succeeded', 'intent_id', v_prev.id, 'result', v_prev.result);
    elsif v_prev.status = 'executing' then
      perform private.raise_error('in_progress', jsonb_build_object('intent_status', 'executing'));
    elsif v_prev.status = 'authorized' and v_prev.expires_at > now() then
      return jsonb_build_object('status', 'authorized', 'intent_id', v_prev.id, 'attempt', v_prev.attempt);
    end if;
    -- failed أو expired: محاولة جديدة بعد إعادة التفويض الكامل أدناه
  end if;

  v_reason := private.admin_op_check(v_actor, v_aal, p_op, p_center, p_payload);
  if v_reason is not null then
    if v_reason like 'validation:%' then
      perform private.raise_error('validation_failed', jsonb_build_object('reason', v_reason));
    elsif v_reason = 'not_found' then
      perform private.raise_error('not_found');
    else
      perform private.raise_error('forbidden', jsonb_build_object('reason', v_reason));
    end if;
  end if;

  begin
    insert into private.admin_intents (actor_id, operation, center_id, payload, payload_hash,
                                       idempotency_key, attempt, aal, expires_at)
    values (v_actor, p_op, p_center, p_payload, v_hash, p_idempotency_key,
            coalesce(v_prev.attempt, 0) + 1, v_aal, now() + interval '60 seconds')
    returning * into v_new;
  exception when unique_violation then
    -- احتياط (لا يُتوقع مع القفل): المحاولة نفسها أُدرجت من طلب متزامن
    perform private.raise_error('in_progress', jsonb_build_object('intent_status', 'authorized'));
  end;

  perform audit.log('admin_intent_authorized', 'admin_intents', v_new.id::text, p_center,
                    null, jsonb_build_object('operation', p_op, 'attempt', v_new.attempt));

  return jsonb_build_object('status', 'authorized', 'intent_id', v_new.id, 'attempt', v_new.attempt,
                            'expires_at', v_new.expires_at);
end
$$;
