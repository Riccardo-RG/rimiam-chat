# Railway deployment preparation

Updated **2026-12-01**. Use the [release runbook](RELEASE_RUNBOOK.md) for recovery/activation and the [external-service manifest](DEPLOY_EXTERNAL_SERVICES.md) for optional capabilities.

## Current setup

The hosted Web client and its worker share PostgreSQL. The manual guide covers preparing a reviewed commit for a Web-only upload. [Web beta](https://rimiam-chat-web-production.up.railway.app/) · [Manual release guide](DEPLOY_WEB_MANUALE.md)

| Date in 2026 | Scope and verification |
| --- | --- |
| 1 December · guided navigation and workspace deletion | Railway marked Web `0e24be3c-c581-4119-aa15-652b2e080cf2` and worker `4b28e11c-7362-468c-be2e-f3acd38b5845` successful for commit `20aecee7b2b478feaba8022099f0af1a13e1aced`. The volume backup `rimiam-release-backups/pre-079-20261201T142619Z-r1CkW7.dump` restored through 078 in an isolated database. Production checksums for 079 and 080 matched the source, both tables existed, the deletion history trigger was enabled and the worker reported queue readiness. The public release `3d91dcd7-d8e8-487b-aac9-b8b8c6adfb14` used `no-store`, health returned 200, anonymous guide and workspace reads returned 401, and OpenAPI exposed the guide and deletion contract. In the authenticated beta, the profile reopened the five-step group tour and Finish left the space’s model and instructions visible. Deletion and member exit were exercised on local groups. Railway rejected the revoked project token and the local credential file was removed. |
| 1 December · individual diary notes and panel accents | Railway marked Web `4a92ee24-2533-4be6-a69d-812f520c9144` and worker `747bb56c-0efd-4813-bcf6-99bcb232569b` successful for commit `bcdf535fc9bb22c169ee92b3c8d524bad885f10c`. Before migration, the volume backup `rimiam-release-backups/pre-078-20261201T095416Z-hNS2f0.dump` was restored in isolation. The worker applied 078 and reached queue readiness. Production ledger checksums, columns, constraint, scoped foreign key and index matched the migration. The public Web served release `2ff82d5b-4acc-498f-a92c-89bbc18460dc` with caching disabled, health returned 200, anonymous workspace listing returned 401, and OpenAPI exposed individual diary selection. An authenticated personal diary showed the whole-diary switch and the action on an individual note. Writes and context effects were tested locally. Railway confirmed removal of the temporary project token, and the local credential file was removed. |
| 30 November · Web sign-in and journal drafts | Railway marked Web deployment `fc46d4be-a087-42cb-8106-193c135b2b72` successful for commit `e6c7f33e92cdfaf32c0f27082b82b165c825e60a`. The public release endpoint returned `2fbec555-e348-4557-9c6d-8e15383d37cc` with `Cache-Control: no-store`. Health returned 200 and anonymous workspace listing returned 401. A sign-in tab opened on the previous build switched automatically. At 390 × 844 and 1440 × 900 the logo linked to the project, Google sign-in was visible and the email field used username autofill. Neither viewport overflowed horizontally. An authenticated user opened the personal journal, entered a sample and cancelled it. Journal draft recovery through a required update and account isolation were verified on the local release build. This Web-only deployment used the existing worker and schema 077. Railway confirmed revocation of the temporary project token. |
| 30 November · diaries | Web and worker deployed from `a265112c988dfce4432bd8dd6e21699a03e3f23e`. Railway marked Web `a68c563f-1159-4442-89ed-108e3b0ef21e` and worker `030bdf07-589a-42a4-9e9c-ccba1e02a56b` successful. The worker reported queue readiness. A pre-077 logical backup on the Postgres volume (`rimiam-release-backups/pre-077-20261130T125647Z.dump`) restored in an isolated database with schema 076. The production 077 checksum matches the source and both diary tables exist. Public health returned 200, the published contract contains both diary operations, and anonymous access returned 401. The Web served `69cea862-7099-478c-acdf-e536cfafb512` with caching disabled. An authenticated browser opened the personal diary and cancelled a new note. Space diary writes, isolation, context controls and registration were exercised locally. The temporary production token was revoked and the CLI rejected further access. |
| 30 November · sign-in | Web deployed from [f82d6c5](https://github.com/Riccardo-RG/rimiam-chat/commit/f82d6c598598b795942034d28f2316e3d7bd7d62). Railway deployment `80391c97-7ea7-491a-b314-aec77b6340fc` succeeded. The public release ID is `1eb0927e-ec30-4d4f-acb8-2c279d69e778` with caching disabled. Two anonymous Chromium sessions confirmed the new sign-in copy and Google button at 390 × 844 in Italian and 1440 × 900 in English. Both layouts fit without horizontal scrolling or JavaScript errors. Health returned 200. The temporary project token was revoked. Local release checks passed 643 automated tests and 15 browser scenarios. Worker and database remain at `e58b07d` and schema 076. |
| 30 November | Web deployed from [54ff5e1](https://github.com/Riccardo-RG/rimiam-chat/commit/54ff5e14c449b26a218d39be7f650df5777ada8d). Railway marked deployment `1dd2be05-bfeb-4d80-a2a5-2a9fb4f5cf34` active. The public release endpoint served `c429245f-0517-4b5e-9321-d148221d1a84` with caching disabled. The public service worker matched the commit byte for byte. Chrome reached sign-in, health returned 200, and anonymous workspace and personal requests returned 401. The project token was revoked. Production still uses schema 076 and the worker from 26 November. The [Web](https://github.com/Riccardo-RG/rimiam-chat/actions/runs/46321242043) and [Flutter](https://github.com/Riccardo-RG/rimiam-chat/actions/runs/46321242050) CI workflows passed. Flutter source was published on GitHub. |
| 26 November | Web and worker deployed from [e58b07d](https://github.com/Riccardo-RG/rimiam-chat/commit/e58b07d2650cb7112015c1ff493dba7d7c4e9639). The pre-migration backup restored successfully in isolation. Production reached `076_library_copy_visibility.sql` with zero missing initial visibility events. The worker reported ready queues. Web health returned 200 and anonymous workspace and personal listings returned 401. The served release ID was `9ac7c22f-642c-4ffe-bb0f-38a20e56c267`. Mobile distribution is separate. |
| 21 November | Web and worker ran through migration 075. The worker reported queue readiness. The signed-in Home showed conversations, personal tools and the daily agenda in order. Public health returned 200 and private lists returned 401 to anonymous requests. The release endpoint served its identifier with caching disabled. A database archive passed a complete read. An isolated restore and physical iPhone acceptance remain open. Native builds were tested locally. [Physical iPhone guide](PROVA_IPHONE.md) |
| 20 November | The Studio Web release passed responsive login and registration checks. Profile controls shipped through migration 063, followed by Google identity and calendar integration through 072. The Google handoff requested identity scopes for sign-in. Calendar access was in external testing. Completing consent and reading a real private event remained pending, as did Microsoft registration. A later Web release updated touch controls, the Home calendar entry and assistant settings. The Safari toolbar evidence uses synthetic accounts on a simulator. [Responsive checks](../design/reviews/2026-11-20-studio/README.md) · [Published login](../design/reviews/2026-11-20-mobile-check/railway-login.jpg) · [Safari toolbar](../design/reviews/2026-11-20-mobile-check/safari-13-pro-toolbar.webp) · [Google setup](GOOGLE_INTEGRATIONS.md#self-hosting-with-google) |
| 19 November | Web and worker shipped the agenda, direct conversation and personal utility contracts through migration 062. Pre- and post-migration workspace and message counts matched. Signed-in Home, protected API routes, health and worker readiness were checked. |
| 18 November | Two test accounts verified sign-in, invitation, shared history after reload and a real assistant response. Subsequent releases added in-app invitations, grouped chat messages, a more compact composer and explicit assistant requests. In the hosted client, both `/file` and `/documenti` opened the document collection. Local Chromium and WebKit tests exercised sending and selected-message replies using a deterministic provider. Real-device push delivery remained open. [Device acceptance](CI.md) |

## Supported configuration path

Use the dashboard settings below. Railway's current [IaC documentation](https://docs.railway.com/infrastructure-as-code#iac-vs-config-as-code) says new services cannot use legacy `railway.toml` / `railway.json`, and legacy support ends **2026-12-01**. Therefore this preparation adds neither file. The replacement requires `railway/iac` and CLI tooling; installing that SDK is unnecessary for this three-service deployment and is not part of this checkpoint. No new application dependency or platform abstraction is introduced.

## Deployment specification

Create one project/environment for the initial private beta, after the account owner approves billing and the concrete release. Reuse its generated HTTPS domain for staging; do not duplicate three always-running services merely to get a second environment. Keep the current Render host/DNS until Railway acceptance and a separately authorized cutover.

| Setting            | Web                                                      | Worker                                     | PostgreSQL                                      |
| ------------------ | -------------------------------------------------------- | ------------------------------------------ | ----------------------------------------------- |
| Suggested name     | `rimiam-chat-web`                                        | `rimiam-chat-worker`                       | `Postgres`                                      |
| Source             | Exact authorized Web release snapshot                    | Same snapshot                              | Railway PostgreSQL template                     |
| Build              | Root `Dockerfile`; root context; no custom build command | Same                                       | Provider template                               |
| Start command      | `/app/scripts/render-web.sh`                             | `/app/scripts/render-worker.sh`            | Template default                                |
| Region             | Pick a region close to users                            | Same as Web                                | Same as Web and worker, including the volume    |
| Replicas           | 1                                                        | 1                                          | Single node for this beta                       |
| Serverless/sleep   | **Off**                                                  | **Off**                                    | **Off**                                         |
| Public networking  | Generated HTTPS domain                                   | None                                       | None; private connection only                   |
| Healthcheck        | `/api/health`, timeout 300 seconds                       | No HTTP healthcheck: no HTTP server exists | Template default                                |
| Restart            | Always                                                   | Always                                     | Template default; verify restart behavior       |
| Persistent storage | None                                                     | None                                       | Template's persistent volume, scheduled backups |

The [existing image](../../Dockerfile) includes Node 24, Python PDF/DOCX extraction and FFmpeg. Its historically named [Web](../../scripts/render-web.sh) and [worker](../../scripts/render-worker.sh) scripts are host-independent. Both apply checksum-protected migrations under the existing [PostgreSQL advisory lock](../../src/migrate.ts) before starting; do not add another migration command. This is not an automatic rollback strategy.

Railway [detects the root Dockerfile](https://docs.railway.com/builds/dockerfiles) and supports [overriding its start command](https://docs.railway.com/deployments/start-command). Build there from the approved source so the host builds for its own architecture. Do not upload an ARM-only Mac image: Railway's [platform support clarification](https://station.railway.com/questions/service-isn-t-starting-no-long-just-st-aae9dba1) identifies AMD64. A separately prepared image must include `linux/amd64`; actual remote build/runtime compatibility remains a deployment check.

Set `RAILWAY_DEPLOYMENT_DRAINING_SECONDS=30` on Web and worker to allow shutdown before forced termination; this is an operational starting value, not proof that every in-flight job finishes. Durable recovery remains authoritative. See [deployment lifecycle](https://docs.railway.com/deployments/reference). Leave autodeploy/PR environments off until a concrete publication/release workflow is authorized. Do not connect an older `main` deployment by accident or upload the dirty development directory; publish only the reviewed Web snapshot, excluding personal files, secrets and unrelated native changes.

## Initial environment: external effects disabled

Apply these to **both Web and worker before their first start**. Names match [.env.example](../../.env.example); credentials belong only in Railway's secret variables.

| Variable                               | Initial value / source                                                                                |
| -------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `DATABASE_URL`                         | `${{Postgres.DATABASE_URL}}`, the template's private connection; never its public URL                 |
| `BETTER_AUTH_URL`                      | Exact generated Web HTTPS origin, without a path; same value on both services                         |
| `BETTER_AUTH_SECRET`                   | Same securely generated secret on both; preserve the original when restoring existing encrypted state |
| `LOCAL_MAIL`                           | `false`                                                                                               |
| `MAIL_PROVIDER`                        | `unconfigured`                                                                                        |
| `AI_MODE`                              | `unconfigured`                                                                                        |
| `AI_MAX_INVOCATIONS_PER_MINUTE`        | `0`                                                                                                   |
| `AI_MAX_INVOCATIONS_PER_DAY`           | `0`                                                                                                   |
| `AI_MAX_WORKSPACE_INVOCATIONS_PER_DAY` | `0`                                                                                                   |
| `RESEARCH_PROVIDER`                    | `unconfigured`                                                                                        |
| `TRANSCRIPTION_PROVIDER`               | `unconfigured`                                                                                        |
| `WEB_PUSH_ENABLED`                     | `false`                                                                                               |
| `APP_REVISION`                         | Exact deployed commit SHA, once selected                                                              |

The Dockerfile sets `NODE_ENV=production`, Python path and telemetry configuration; the Web script listens on Railway's injected `PORT` at `0.0.0.0`. No standalone API process, Redis or additional queue service is required for this Web deployment.

Initially **omit all provider credentials**, including OpenAI/Anthropic, Resend, Brave, Google sign-in/Calendar/Gmail, LiveKit/storage and VAPID keys. Do not copy the whole local `.env` or old Render environment. Zero AI admission limits are dispatch guards, not dollar budgets or context limits. Starting a worker can still recover domain work and change its operational state: unconfigured providers are **not** a general read-only/dry-run mode. In particular, do not start it against restored data before the runbook's queue/unknown-outcome review.

Without provider activation, this stage validates hosting, database connectivity and application startup only. Fresh users cannot complete email verification; Emme must report unavailable/Needs Input instead of fabricating a response. Do not bypass verification to make staging appear functional.

## Data, persistence and backup boundary

- **Fresh Railway database ≠ recovered Render data.** A new database contains no previous accounts, Workspaces, history or queue. The local development database is not a verified replacement for the missing Render database. A fresh beta is a separate explicitly approved start; it must never be presented as migration/recovery of earlier conversations.
- For recovery, establish a usable authorized Render backup and the original encryption secret first. Restore into an isolated target, compare identities/history/checksums, run the [read-only preflight](../../scripts/release-preflight.ts), then authorize migrations and startup. Never combine histories by copying arbitrary rows or run a new worker against the old remote database merely to test connectivity.
- Use the maintained [PostgreSQL template](https://docs.railway.com/databases/postgresql), with a persistent volume and private `DATABASE_URL`. Local verification used PostgreSQL **18.3**; prefer the maintained 18.x template if offered and verify its actual version before migration. A different major requires a targeted compatibility check. Do not replace the template's image/mount/start settings with an improvised database maintenance setup.
- Place all services and the database volume in the [same region](https://docs.railway.com/deployments/regions) before retaining data. Verify the mounted database directory and volume capacity through the template rather than guessing a PostgreSQL-version-specific mount path. Monitor capacity: original documents/voice messages and domain history use PostgreSQL. Core chat does not need a separate object store; call recordings later do.
- Enable daily and weekly [volume backups](https://docs.railway.com/volumes/backups), plus a pre-migration backup, within the approved budget. Current retention is six days for daily snapshots and 27 days for weekly snapshots. Perform a restore rehearsal before claiming recovery readiness. Railway snapshots restore within the same project/environment; keep a protected logical export for provider-independent recovery. Do not destroy the original database/volume after a successful import or assume a container/image rollback reverses database changes.

## Staged activation and acceptance

For the initial CLI upload, run from the verified snapshot's `source` directory with a `RAILWAY_TOKEN` scoped to this environment. Check the snapshot against its manifest and confirm the target IDs in the dashboard before each upload. Do not place the token in shell history, logs or repository files.

```sh
railway up --detach --project "$PROJECT_ID" --environment "$ENVIRONMENT_ID" --service "$WEB_SERVICE_ID"
# After the Web deployment is healthy:
railway up --detach --project "$PROJECT_ID" --environment "$ENVIRONMENT_ID" --service "$WORKER_SERVICE_ID"
```

For personal utilities and chat reminders, coordinate Web and worker rollout. Quiesce the old worker and writes during migration, apply 042–044 in order, and start the matching binaries before enabling traffic. An old binary cannot safely schedule the new occurrences. Check one due reminder in a group and another in Personal with two accounts, including which opted-in devices receive a notice.

Confirm the new Web origin returns 200 from `/api/health` and 401 for an unauthenticated Workspace request. Check the worker deployment reaches queue readiness before enabling providers. An assigned hostname alone does not establish a running deployment.

1. **Owner/account gate:** account terms, plan, region, spend alert/hard-limit choice and exact release authorization. Then create/configure the three services, keeping application startup blocked until variables and the fresh-versus-restored data choice are settled. No provider is enabled by this document.
2. **Infrastructure stage:** approve startup; verify the deployed source revision, database version, migrations through the last file in the release, Web health, worker logs/recovery and absence of unexpected effects. `/api/health` checks PostgreSQL but does not prove the worker or AI works. Railway [healthchecks](https://docs.railway.com/deployments/healthchecks) gate deployment only, not continuing availability. Check database-backed continuity after one controlled restart.
3. **Minimum useful chat, separate activation:** configure Resend (`MAIL_PROVIDER=resend`, `MAIL_FROM`, `RESEND_API_KEY`, verified sender) for real signup/recovery/invitations. Configure OpenAI (`AI_MODE=openai`, `AI_MODEL`, `OPENAI_API_KEY`) and the trial safeguards below, then redeploy both. Review backlog first and verify credentials privately. Keep additional providers disabled unless their capabilities are part of the trial.
4. **Two-user acceptance:** real email verification and invitation, common Workspace, persistent Conversation/reconnect, one useful real Emme response and a bounded shared-control Active Work. Record actual errors, usage and recoverability separately from deterministic/local evidence. Push and every optional integration require their own activation and live checks in the [service manifest](DEPLOY_EXTERNAL_SERVICES.md).
5. **Cutover:** after acceptance, authorize the intended application hostname/DNS and update `BETTER_AUTH_URL`, OAuth callbacks and related origin-dependent settings together. Keep the old host/data recoverable and avoid two active workers operating on the same preserved database. Do not move the landing page or make the repository public implicitly.

## Cost and observability

On 18 November 2026 the hosted worker’s admission limits changed without a schema migration. Operators can configure the per-minute, deployment-wide and per-workspace limits independently. Limits count admitted provider calls across capabilities. A chat turn can use several calls, and the provider prices the tokens used.

When using `AI_MODEL=gpt-4.1-mini`, set the public `AI_USAGE_RATES_JSON` tariff below on Web and worker so the [on-demand report](BETA_FEEDBACK.md) can estimate priced shared Conversation and Active Work calls. Update the model key and rates together when changing models. The [model pricing](https://developers.openai.com/api/docs/models/gpt-4.1-mini) was checked on 2026-11-18. OpenAI lists [14 January 2027](https://developers.openai.com/api/docs/deprecations) for this snapshot's retirement, so plan to change the configured model before that date.

```json
[
  {
    "provider": "openai",
    "model": "gpt-4.1-mini",
    "inputPerMillionUsd": 0.4,
    "cachedInputPerMillionUsd": 0.1,
    "outputPerMillionUsd": 1.6,
    "verifiedOn": "2026-11-18"
  }
]
```

Review subscription charges, compute, storage, backups and network usage before enabling a hosted beta. Estimate the baseline from observed idle usage and repeat the measurement under a representative workload. Provider charges are accounted for separately. [Railway plans and usage pricing](https://docs.railway.com/pricing/plans)

Review the consequences of a spending alert and a hard limit before enabling either. Reaching a Railway compute hard limit takes workloads offline. External providers manage their own budgets. Keep the worker always running for timers, recovery and scheduled follow-ups. [Railway cost control](https://docs.railway.com/pricing/cost-control) · [Serverless behavior](https://docs.railway.com/deployments/serverless)

Inspect service CPU/RAM/restarts, database volume growth, deployment/worker errors and aggregate queue/unknown outcomes; use the existing preflight/runbook rather than logging messages, transcripts, tokens or reset links. Review usage after the first acceptance session and after a day of idle operation. Automated observability monitors may require a higher plan; they are not assumed included. The initial remote build, two-account smoke check, OpenAI response and email delivery are recorded above. Backup restore, worker restart/recovery under load, real-device notifications and broader user acceptance remain open.
