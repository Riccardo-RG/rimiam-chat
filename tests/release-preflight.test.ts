import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { createHash, randomUUID } from "node:crypto";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import pg from "pg";
import { readOperations, readWorkerQueue } from "../scripts/operations-report";
import {
  configurationPresence,
  migrationChecks,
  preflightConnection,
  preflightMain,
  runReleasePreflight,
} from "../scripts/release-preflight";

afterEach(() => vi.restoreAllMocks());

describe("read-only release preflight", () => {
  it("requires explicit remote inspection and rejects connection-string host overrides", () => {
    expect(() =>
      preflightConnection("postgres://test:secret@db.example.test/app"),
    ).toThrow("REMOTE_DATABASE_READ_REQUIRES_EXPLICIT_FLAG");
    expect(
      preflightConnection(
        "postgres://test:secret@db.example.test/app?sslmode=verify-full",
        { allowRemoteRead: true },
      ).target,
    ).toBe("remote-explicit");
    expect(() =>
      preflightConnection(
        "postgres://test:secret@127.0.0.1/app?host=db.example.test",
        { allowRemoteRead: true },
      ),
    ).toThrow("DATABASE_URL_QUERY_OPTION_REJECTED");
    expect(() =>
      preflightConnection(
        "postgres://test:secret@127.0.0.1/app?options=-csearch_path=other",
      ),
    ).toThrow("DATABASE_URL_QUERY_OPTION_REJECTED");
    expect(() =>
      preflightConnection("https://db.example.test/app", {
        allowRemoteRead: true,
      }),
    ).toThrow("DATABASE_URL_INVALID");
    expect(() => preflightConnection("postgres:///app")).toThrow(
      "DATABASE_URL_INVALID",
    );
  });

  it("selects only the isolated local test database without a DNS hostname override", () => {
    const value = preflightConnection(
      "postgres://test:secret@localhost:54329/app",
      { testDatabase: true },
    );
    const url = new URL(value.connectionString);
    expect(url.hostname).toBe("127.0.0.1");
    expect(url.pathname).toBe("/miriam_test");
    expect(() =>
      preflightConnection("postgres://test:secret@db.example.test/app", {
        testDatabase: true,
        allowRemoteRead: true,
      }),
    ).toThrow("REMOTE_DATABASE_READ_REQUIRES_EXPLICIT_FLAG");
  });

  it("reports presence only and sanitizes failures without echoing credentials or arguments", async () => {
    const secret = "must-never-appear-in-a-report";
    const flags = configurationPresence({
      OPENAI_API_KEY: secret,
      BETTER_AUTH_SECRET: secret,
      MAIL_FROM: "private@example.test",
      AI_MODE: "unconfigured",
      WEB_PUSH_ENABLED: "true",
      NATIVE_PUSH_ENABLED: "true",
      APNS_PRIVATE_KEY: secret,
      FCM_PROJECT_ID: "test-installation",
    });
    expect(flags.variablesPresent.OPENAI_API_KEY).toBe(true);
    expect(flags.variablesPresent.ANTHROPIC_API_KEY).toBe(false);
    expect(flags.webPushEnabled).toBe(true);
    expect(flags.nativePushEnabled).toBe(true);
    expect(flags.variablesPresent.APNS_PRIVATE_KEY).toBe(true);
    expect(flags.variablesPresent.FCM_PROJECT_ID).toBe(true);
    expect(flags.variablesPresent.FCM_PRIVATE_KEY).toBe(false);
    expect(JSON.stringify(flags)).not.toContain(secret);
    expect(JSON.stringify(flags)).not.toContain("private@example.test");
    const output = vi.spyOn(console, "error").mockImplementation(() => {});
    expect(
      await preflightMain([], {
        DATABASE_URL: `postgres://person:${secret}@db.example.test/app`,
      }),
    ).toBe(1);
    expect(output).toHaveBeenCalledWith(
      expect.stringContaining("REMOTE_DATABASE_READ_REQUIRES_EXPLICIT_FLAG"),
    );
    expect(JSON.stringify(output.mock.calls)).not.toContain(secret);
    expect(JSON.stringify(output.mock.calls)).not.toContain("db.example.test");
    output.mockClear();
    expect(await preflightMain([secret], {})).toBe(1);
    expect(JSON.stringify(output.mock.calls)).not.toContain(secret);
  });

  it("checks exact migration bytes, pending files and unknown recorded names without disclosing them", async () => {
    const dir = await mkdtemp(join(tmpdir(), "rimiam-preflight-"));
    try {
      await writeFile(join(dir, "001_first.sql"), "SELECT 1;\n");
      await writeFile(join(dir, "002_second.sql"), "SELECT 2;\n");
      await writeFile(join(dir, "003-third.sql"), "SELECT 3;\n");
      await writeFile(join(dir, "notes.txt"), "Not a migration");
      const report = await migrationChecks(
        [
          {
            name: "001_first.sql",
            checksum: createHash("sha256").update("SELECT 1;\n").digest("hex"),
          },
          { name: "002_second.sql", checksum: "mismatched" },
          {
            name: "private-unknown-ledger-entry",
            checksum: "not-repository-code",
          },
        ],
        dir,
      );
      expect(report).toEqual({
        localFiles: 3,
        recorded: 3,
        pending: ["003-third.sql"],
        mismatched: ["002_second.sql"],
        unrecognizedAppliedCount: 1,
      });
      expect(JSON.stringify(report)).not.toContain(
        "private-unknown-ledger-entry",
      );
    } finally {
      await rm(dir, { recursive: true });
    }
  });

  it("collects aggregates under PostgreSQL read-only enforcement without provider calls or private rows", async () => {
    const fetch = vi
      .spyOn(globalThis, "fetch")
      .mockRejectedValue(new Error("External calls forbidden"));
    const options = {
      connectionString: process.env.DATABASE_URL!,
      testDatabase: true,
      environment: { OPENAI_API_KEY: "synthetic-secret-not-to-echo" },
    };
    expect(await runReleasePreflight(options)).not.toHaveProperty("operations");
    const report = await runReleasePreflight({ ...options, operations: true });
    expect(report.readOnlyTransaction).toBe(true);
    expect(report.operations).toMatchObject({ available: true, hours: 168 });
    expect(report.target).toBe("loopback");
    expect(report.migrations.ledgerPresent).toBe(true);
    expect(report.migrations.mismatched).toEqual([]);
    expect(report.queue).toMatchObject({ available: true });
    expect(report.domainStates.account_delivery).toMatchObject({
      available: true,
    });
    expect(report.domainStates.email_send).toMatchObject({ available: true });
    expect(report.domainStates.call_recording).toMatchObject({
      available: true,
    });
    expect(report.followups).toMatchObject({ available: true });
    expect(JSON.stringify(report)).not.toContain(
      "synthetic-secret-not-to-echo",
    );
    expect(JSON.stringify(report)).not.toMatch(
      /\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b/i,
    );
    expect(JSON.stringify(report)).not.toContain("@example.test");
    expect(fetch).not.toHaveBeenCalled();
  });

  it("counts partial shared costs and response times without disclosing content or treating a locked last attempt as exhausted", async () => {
    const client = new pg.Client(
      preflightConnection(process.env.DATABASE_URL, { testDatabase: true }),
    );
    await client.connect();
    try {
      // Fixtures never commit or leave the isolated test database.
      await client.query("BEGIN ISOLATION LEVEL REPEATABLE READ");
      const before = await readOperations(client);
      const actor = randomUUID(),
        space = randomUUID(),
        personal = randomUUID();
      const code = (id: string) =>
        createHash("sha256").update(id).digest("hex").slice(0, 16);
      await client.query(
        `INSERT INTO "user"(id,name,email,"emailVerified","createdAt","updatedAt",eligible)
          VALUES ($1,'private-sentinel',$2,true,now(),now(),true)`,
        [actor, `${actor}@example.test`],
      );
      await client.query(
        `INSERT INTO workspace (id,name,created_by,personal_owner_id)
          VALUES ($1,'private-sentinel',$3,NULL),($2,'private-sentinel',$3,$3)`,
        [space, personal, actor],
      );
      await client.query(
        `WITH attempts AS (
          INSERT INTO shared_ai_usage_attempt(id, workspace_id, operation, provider, model, started_at)
          SELECT gen_random_uuid(), CASE WHEN n=5 THEN $2::uuid ELSE $1::uuid END,
            'conversation','openai','private-sentinel-'||n,
            now()-CASE WHEN n=4 THEN interval '8 days' ELSE interval '1 hour' END
          FROM generate_series(1,5) n RETURNING id,model,started_at
        )
        INSERT INTO shared_ai_usage_result(attempt_id,outcome,input_tokens,output_tokens,estimated_usd,finished_at)
        SELECT id, CASE WHEN model='private-sentinel-2' THEN 'failed' ELSE 'returned' END,
          CASE WHEN model='private-sentinel-1' THEN 500 END,
          CASE WHEN model='private-sentinel-1' THEN 40 END,
          CASE WHEN model='private-sentinel-1' THEN 0.0007 END,
          started_at+interval '2 seconds' FROM attempts WHERE model<>'private-sentinel-3'`,
        [space, personal],
      );
      const source = randomUUID(),
        reply = randomUUID(),
        turn = randomUUID();
      await client.query(
        `INSERT INTO message(id,workspace_id,sequence,author_id,content,actor_kind,created_at)
          VALUES ($2,$1,1,$4,'private-sentinel','human',now()-interval '10 seconds'),
            ($3,$1,2,NULL,'private-sentinel','miriam',now())`,
        [space, source, reply, actor],
      );
      await client.query(
        `INSERT INTO interpretation(id,workspace_id,source_id,generation,status,created_at)
          VALUES ($1,$2,$3,2,'completed',now()-interval '10 seconds')`,
        [turn, space, source],
      );
      await client.query(
        `INSERT INTO interpretation_input(workspace_id,interpretation_id,generation,round,context,created_at)
          VALUES ($1,$2,1,1,'{}',now()-interval '8 seconds'), ($1,$2,2,1,'{}',now()-interval '3 seconds')`,
        [space, turn],
      );
      await client.query(
        `INSERT INTO miriam_response(workspace_id,message_id,interpretation_id,generation,source_ids)
          VALUES ($1,$2,$3,2,'{}')`,
        [space, reply, turn],
      );
      const report = await readOperations(client);
      expect(report.sharedUsage.total.attempts).toBe(
        before.sharedUsage.total.attempts + 3,
      );
      expect(
        report.sharedUsage.spaces.find((row) => row.space_code === code(space)),
      ).toMatchObject({
        attempts: 3,
        failed: 1,
        unresolved: 1,
        missing_tokens: 2,
        input_tokens: "500",
        output_tokens: "40",
        priced_attempts: 1,
        estimated_subtotal_usd: "0.000700000000",
        returned_call_samples: 1,
        returned_call_p50_ms: 2000,
        returned_call_p95_ms: 2000,
      });
      expect(report.publishedChatReplies.reply_samples).toBe(
        before.publishedChatReplies.reply_samples + 1,
      );
      expect(report.publishedChatReplies.first_input_samples).toBe(
        before.publishedChatReplies.first_input_samples + 1,
      );

      const unknown = async () =>
        (await readWorkerQueue(client)).find(
          (row) => row.task === "unrecognized",
        );
      const previous = await unknown();
      // Local uncommitted Graphile fixtures include one final attempt in progress.
      await client.query(
        `WITH task AS (
          INSERT INTO graphile_worker._private_tasks(identifier) VALUES ($1) RETURNING id
        )
        INSERT INTO graphile_worker._private_jobs(task_id,run_at,updated_at,attempts,max_attempts,locked_at,last_error)
        SELECT id,now()-age,now()-age,attempt,1,lock_time,'private-sentinel' FROM task CROSS JOIN (VALUES
          (interval '3 days',1,NULL),(interval '1 hour',1,NULL),(interval '2 hours',1,now()),
          (interval '1 minute',0,NULL)
        ) AS f(age,attempt,lock_time)`,
        [`private-sentinel-${actor}`],
      );
      const queue = await unknown();
      expect(queue).toMatchObject({
        exhausted: (previous?.exhausted ?? 0) + 2,
        exhausted_recent_24h: (previous?.exhausted_recent_24h ?? 0) + 1,
        exhausted_older: (previous?.exhausted_older ?? 0) + 1,
        locked: (previous?.locked ?? 0) + 1,
        oldest_due_seconds: Math.max(previous?.oldest_due_seconds ?? 0, 60),
      });
      const serialized = JSON.stringify({ report, queue });
      for (const value of [
        actor,
        space,
        personal,
        code(personal),
        "private-sentinel",
      ]) {
        expect(serialized).not.toContain(value);
      }
    } finally {
      await client.query("ROLLBACK");
      await client.end();
    }
  });
});
