import type pg from "pg";

// Registered names from src/server/worker-runner.ts; unknown names are counted,
// never printed (queue names, payloads and last_error may contain private data).
const workerTasks = [
  "interpret",
  "research",
  "personal_research_brief",
  "account_mail",
  "invitation_mail",
  "calendar_execute",
  "calendar_read",
  "email_send",
  "email_read",
  "followup_due",
  "active_work",
  "document_extract",
  "audio_call",
  "call_transcribe",
  "web_push",
];

export async function readWorkerQueue(client: pg.Client) {
  return (
    await client.query(
      `WITH jobs AS (
        SELECT CASE WHEN task_identifier=ANY($1::text[]) THEN task_identifier ELSE 'unrecognized' END AS task,
          locked_at IS NULL AND attempts<max_attempts AND run_at<=now() AS due,
          locked_at IS NULL AND attempts<max_attempts AND run_at>now() AS scheduled,
          locked_at IS NOT NULL AS locked,
          locked_at IS NULL AND attempts>=max_attempts AS exhausted,
          greatest(run_at,updated_at)>=now()-interval '24 hours' AS recent,
          last_error IS NOT NULL AS prior_error, run_at
        FROM graphile_worker.jobs
      )
      SELECT task,
        count(*)::int AS total,
        count(*) FILTER(WHERE due)::int AS due_unlocked,
        floor(extract(epoch FROM now()-(min(run_at) FILTER(WHERE due))))::double precision AS oldest_due_seconds,
        count(*) FILTER(WHERE scheduled)::int AS scheduled_unlocked,
        count(*) FILTER(WHERE locked)::int AS locked,
        count(*) FILTER(WHERE exhausted)::int AS exhausted,
        count(*) FILTER(WHERE exhausted AND recent)::int AS exhausted_recent_24h,
        count(*) FILTER(WHERE exhausted AND NOT recent)::int AS exhausted_older,
        count(*) FILTER(WHERE prior_error)::int AS with_previous_error
      FROM jobs GROUP BY 1 ORDER BY 1`,
      [workerTasks],
    )
  ).rows;
}

// Keep diagnostics outside the application. Only the preflight CLI calls these
// queries, inside its time-bounded read-only transaction.
export const operationalFields = {
  workspace: ["id", "personal_owner_id"],
  shared_ai_usage_attempt: ["id", "workspace_id", "started_at"],
  shared_ai_usage_result: [
    "attempt_id",
    "outcome",
    "input_tokens",
    "output_tokens",
    "estimated_usd",
    "finished_at",
  ],
  interpretation: ["id", "workspace_id", "source_id", "created_at"],
  interpretation_input: [
    "workspace_id",
    "interpretation_id",
    "round",
    "created_at",
  ],
  miriam_response: ["workspace_id", "interpretation_id", "message_id"],
  message: ["workspace_id", "id", "created_at", "actor_kind", "purpose"],
} as const;

export async function readOperations(client: pg.Client) {
  const hours = 168;
  // Hash each group key in Postgres. Never print UUIDs, names, model strings,
  // rates or individual calls. Preserve nulls and exact numeric subtotals.
  const [total, ...spaces] = (
    await client.query(
      `WITH attempts AS (
        SELECT a.workspace_id,r.attempt_id,r.outcome,r.input_tokens,r.output_tokens,r.estimated_usd,
          CASE WHEN r.outcome='returned' AND r.finished_at>=a.started_at
            THEN extract(epoch FROM r.finished_at-a.started_at)*1000 END AS call_ms
        FROM public.shared_ai_usage_attempt a
        JOIN public.workspace w ON w.id=a.workspace_id AND w.personal_owner_id IS NULL
        LEFT JOIN public.shared_ai_usage_result r ON r.attempt_id=a.id
        WHERE a.started_at BETWEEN now()-$1 * interval '1 hour' AND now()
      )
      SELECT left(encode(sha256(convert_to(workspace_id::text,'UTF8')),'hex'),16) AS space_code,
        count(*)::int AS attempts,
        count(*) FILTER(WHERE outcome='failed')::int AS failed,
        count(*) FILTER(WHERE attempt_id IS NULL)::int AS unresolved,
        count(*) FILTER(WHERE input_tokens IS NULL OR output_tokens IS NULL)::int AS missing_tokens,
        sum(input_tokens) AS input_tokens, sum(output_tokens) AS output_tokens,
        count(estimated_usd)::int AS priced_attempts, sum(estimated_usd) AS estimated_subtotal_usd,
        count(call_ms)::int AS returned_call_samples,
        round(percentile_cont(0.5) WITHIN GROUP (ORDER BY call_ms)) AS returned_call_p50_ms,
        round(percentile_cont(0.95) WITHIN GROUP (ORDER BY call_ms)) AS returned_call_p95_ms
      FROM attempts GROUP BY GROUPING SETS ((workspace_id),())
      ORDER BY grouping(workspace_id) DESC, attempts DESC, space_code`,
      [hours],
    )
  ).rows;

  // Multiple rounds or generations can produce one published response. Keep
  // the first recorded input across retries and measure only human chat turns.
  const replies = (
    await client.query(
      `WITH replies AS MATERIALIZED (
        SELECT extract(epoch FROM reply.created_at-source.created_at)*1000 AS reply_ms,
          extract(epoch FROM (
            SELECT min(inp.created_at) FROM public.interpretation_input inp
            WHERE inp.workspace_id=i.workspace_id AND inp.interpretation_id=i.id AND inp.round=1
              AND inp.created_at BETWEEN i.created_at AND reply.created_at
          )-i.created_at)*1000 AS first_input_ms
        FROM public.miriam_response r
        JOIN public.workspace w ON w.id=r.workspace_id AND w.personal_owner_id IS NULL
        JOIN public.interpretation i ON i.workspace_id=r.workspace_id AND i.id=r.interpretation_id
        JOIN public.message source ON source.workspace_id=i.workspace_id AND source.id=i.source_id
        JOIN public.message reply ON reply.workspace_id=r.workspace_id AND reply.id=r.message_id
        WHERE source.actor_kind='human' AND source.purpose='conversation' AND reply.actor_kind='miriam'
          AND reply.created_at BETWEEN now()-$1 * interval '1 hour' AND now()
      )
      SELECT count(*)::int AS reply_samples,
        round(percentile_cont(0.5) WITHIN GROUP (ORDER BY reply_ms)) AS reply_p50_ms,
        round(percentile_cont(0.95) WITHIN GROUP (ORDER BY reply_ms)) AS reply_p95_ms,
        count(first_input_ms)::int AS first_input_samples,
        round(percentile_cont(0.5) WITHIN GROUP (ORDER BY first_input_ms)) AS first_input_p50_ms,
        round(percentile_cont(0.95) WITHIN GROUP (ORDER BY first_input_ms)) AS first_input_p95_ms
      FROM replies WHERE reply_ms>=0`,
      [hours],
    )
  ).rows[0];
  return {
    available: true,
    hours,
    sharedUsage: { total, spaces },
    publishedChatReplies: replies,
    limitations: [
      "Shared attempts started in the window. USD includes only priced attempts. Missing usage is unknown. This is not a bill or a spending limit.",
      "Chat replies published in the window. First input includes queue and preparation. Reply time includes retries and excludes client rendering.",
    ],
  };
}
