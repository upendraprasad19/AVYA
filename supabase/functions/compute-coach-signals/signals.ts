// supabase/functions/compute-coach-signals/signals.ts
// The per-user read of compute-coach-signals, in its own module so a test can import it (index.ts serves at module
// scope). It reads the two scores BY NAME and returns exactly those two keys: it works with the old three-column
// compute_coach_signals_for_user and the two-column one of OI-606, and never passes on a third key (the job
// spreads this object into its coach_memory upsert, which fails for every user if it carries a dropped column).
// Pinned by signals_test.ts.

/** The one method of the Supabase client this module calls. */
export interface RpcClient {
  rpc(fn: string, args: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export async function computeSignalsForUser(
  supabase: RpcClient,
  userId: string,
): Promise<{
  dropout_risk_score: number | null;
  pro_upgrade_probability: number | null;
}> {
  // oi79-ok: single-user RPC — computes the two signals for ONE user_id and
  // returns one row. Called inside the per-user loop; cannot approach the cap.
  const { data, error } = await supabase.rpc("compute_coach_signals_for_user", {
    p_user_id: userId,
  });
  if (error) throw error;
  if (!data || !Array.isArray(data) || data.length === 0) {
    return {
      dropout_risk_score: null,
      pro_upgrade_probability: null,
    };
  }
  const r = data[0] as {
    dropout_risk_score: number | null;
    pro_upgrade_probability: number | null;
  };
  return {
    dropout_risk_score: r.dropout_risk_score,
    pro_upgrade_probability: r.pro_upgrade_probability,
  };
}
