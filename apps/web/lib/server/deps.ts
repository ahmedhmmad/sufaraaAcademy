// الاعتماديات الحقيقية لمنسّق العمليات: Supabase Auth و RPC.
import { AppError, mapPgError } from '@/lib/errors';
import type { AdminDeps, AuthorizeResult, ClaimResult, Json } from './admin-operation';
import { createAdminClient, type AdminClient } from './admin-client';
import { createUserClient } from './user-client';

export function createDeps(admin: AdminClient = createAdminClient()): AdminDeps {
  return {
    async getUser(token) {
      const { data, error } = await createUserClient(token).auth.getUser(token);
      if (error || !data.user) return null;
      return { id: data.user.id };
    },

    async authorize(token, args) {
      const { data, error } = await createUserClient(token).rpc('authorize_admin_action', {
        p_operation: args.operation,
        p_center: args.centerId,
        p_payload: args.payload,
        p_idempotency_key: args.idempotencyKey,
      });
      if (error) throw mapPgError(error);
      return data as AuthorizeResult;
    },

    async claim(intentId, actorId, payload) {
      const { data, error } = await admin.rpc('admin_claim_intent', {
        p_id: intentId,
        p_actor: actorId,
        p_payload: payload,
      });
      if (error) throw mapPgError(error);
      return data as ClaimResult;
    },

    async finish(intentId, result: Json) {
      const { error } = await admin.rpc('admin_finish_intent', { p_intent: intentId, p_result: result });
      if (error) throw mapPgError(error);
    },

    async fail(intentId, errorJson: Json) {
      const { error } = await admin.rpc('admin_fail_intent', { p_intent: intentId, p_error: errorJson });
      if (error) throw new AppError('internal', { stage: 'fail_intent' });
    },
  };
}
