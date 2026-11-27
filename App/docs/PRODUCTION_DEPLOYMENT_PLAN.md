# AGRHI release and legacy cache disposal runbook

27 November 2026 · Approval copy. Production and staging execution require separate approval. Keep Terms enforcement inactive, the deletion worker disabled, the FAQ catalog unset and retention schedules stopped until each approval is recorded. No production database inventory, migration, rights change, public legal publication or disposal was performed in this review.

## Deployment order and preflight

1. Record the exact reviewed commit/worktree snapshot, release signing inputs, approved HTTPS API and public origin, DB cluster/environment identity, role owner, backups/WAL/object-store coverage and recovery window. Obtain a schema-only snapshot with owners, grants, indexes, policy/trigger definitions, functions, FK/cascade graph and scheduler inventory. Compare migrations 001–006 to the deployment ledger. Verify ownership relationships and media/replica/CDN paths. Keep passwords and signing information in the approved secret store. Include retailer/public API and object-serving access in the inventory.
2. Apply SQL in order in approved staging. **003** follows 001–002 and adds blocks, account reports/actions, restrictive policies and marketplace triggers. **004** adds deletion fencing, queue, challenge/rate/task storage and moderation FK handling. **005** adds publishing-policy evidence, cascades and the 004 deletion guard. **006** adds the FAQ cache and moderation report expiry index. Verify each up migration and its supported reverse on a fresh copy. Roll back in reverse dependency order with server code compatible with the resulting schema. Down migrations can discard new evidence, tasks or state. Stop writes and make an approved recovery decision before rollback.
3. Verify trusted server and restricted runtime roles independently. RLS/role and grants for Marketplace, moderation cases, account-scoped chat and user safety should match approved purpose. Restrict policy table writes and FAQ seed writes to designated maintenance principals. Give the application only necessary policy reads, acceptance read/insert and FAQ read privileges. Limit worker access to the verified schema, storage and SMTP. Verify public API status and mail against synthetic accounts and a controlled test inbox.
4. Roll out only the remediated application build before any legacy cache retirement. Keep older binaries and automated rollback templates from returning to service. Verify all nodes, jobs and alternate endpoints are updated. Confirm neither query trace nor normal logs contain raw chat content. Confirm Groq effective project controls, `GROQ_BASE_URL` route, SDK debug off, expected request data and approved contract. [Provider verification](THIRD_PARTY_DATA_INVENTORY.md#active-and-conditional-providers)
5. Rehearse the isolated disposal and restore procedure below. Verify role/catalog gates and backup erasure handling before approving any production cleanup or claim of fulfillment. Run latest Play/device checks and approve exact documentation and disclosures before production publication. [Console checklist](GOOGLE_PLAY_CONSOLE_CHECKLIST.md)

## Legacy cache retirement only after explicit destructive approval

**Target table** is `public.qa_cache`. User-owned `chat_sessions` and `chat_messages`, shared `public.ai_public_faq_cache`, moderation and terms tables are outside this operation. Historical cache responses may have been copied into conversations without provenance. Privacy owner review is required for handling those copies, logs and snapshots.

**Read-only preflight.** On an approved connection, verify database/role identity, presence, schema, owners, ACLs and dependencies. Capture aggregate counts, table/index bytes and time only. No row-text SELECT, exports, or prompt samples are needed.

```sql
SELECT current_database(), current_user, to_regclass('public.qa_cache');
SELECT count(*) AS legacy_rows FROM public.qa_cache;
SELECT pg_relation_size('public.qa_cache') AS heap_bytes,
       pg_total_relation_size('public.qa_cache') AS total_bytes;
SELECT tableowner FROM pg_tables WHERE schemaname='public' AND tablename='qa_cache';
SELECT grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema='public' AND table_name='qa_cache';
SELECT conrelid::regclass, confrelid::regclass, conname
FROM pg_constraint
WHERE 'public.qa_cache'::regclass IN (conrelid, confrelid);
SELECT pg_describe_object(classid, objid, objsubid) AS dependent_object, deptype
FROM pg_depend
WHERE refclassid='pg_class'::regclass AND refobjid='public.qa_cache'::regclass;
```

Check grant inheritance, views, triggers, functions, publications, jobs, dashboard queries and other applications. Run exact counts during an approved load window. [Catalog-only estimate script](../../Server/db/maintenance/inspect_legacy_ai_cache.sql)

**Cutover evidence.** Confirm the remediated chat source, startup scripts, image tags and rollback targets. The active server uses `publicFaqCache.js` and no longer has the Node legacy reader/writer or embedding client. Verify no access from application principals after cutover. Where authorized, quarantine the old table via monitored least-privilege changes and check for regressions with synthetic requests. Keep the public FAQ unset until reviewed answers and activation are explicitly approved. [Chat service](../../Server/services/aiChatServices.js) · [FAQ cache](../../Server/services/publicFaqCache.js)

**Disposal commands for approval.** Use an approved maintenance account in the identified database. Enable `ON_ERROR_STOP` in the maintenance client, enter the verified database name for the session setting, then include the checked-in [guarded retirement script](../../Server/db/maintenance/retire_legacy_ai_cache.sql). This command block is an approval template.

```psql
\set ON_ERROR_STOP on
SET agrhi.legacy_ai_cache_retirement = '<verified database name>';
\i Server/db/maintenance/retire_legacy_ai_cache.sql
RESET agrhi.legacy_ai_cache_retirement;
```

Run bounded batches, record only aggregate results and confirm zero with an exact final count. A zero batch during contention may indicate skipped locks, so confirm there are no remaining rows/writers. Review locks, replica lag, WAL growth and vacuum needs. Deleting data can leave dead tuples until vacuum. Short-term inference load may rise because there is no semantic warm-up from legacy prompts. Confirm post-change responses, cost/headroom, ownership/fallback, no raw cache references, zero row count after approved disposal, and the absence of old workers and restore paths that can reintroduce access.

**Backups and restore gate.** Capture catalog/version checks and counts as evidence instead of exporting prompts. Rotate or isolate older approved recovery copies according to their approved retention, including physical snapshots, WAL, replicas, exports and historical matched-question logs. A SQL rollback cannot recover committed deletions. A code rollback must still bypass `qa_cache`.

Restore into a network-isolated environment with application, worker and mail traffic disconnected. For a logical restore, omit the `TABLE DATA public qa_cache` archive entry if present. For a physical or point-in-time restore, keep the restored table inaccessible and rerun the separately approved disposal before any cutover. Replay independently verified account and media erasures since the restore point using an approved, minimal restoration process. Existing completed receipts have detached account identifiers, so they cannot alone reconstruct who must be erased again. Agree on access controls and a retention window for any proposed erasure replay mechanism before implementing it. If an older snapshot cannot be reconciled, keep it isolated and use a later reconciled backup. Test restore against synthetic deleted identities and objects, and open traffic only after zero legacy rows, no erased records/media accessible, current approved schema/grants and remediated code are independently verified.

## Legal pages and application navigation

| Document | Public route strategy and app source | Release checks |
| --- | --- | --- |
| Privacy | Keep approved public `/privacy` HTTPS URL. Flutter signup uses the About privacy sheet and About exposes the policy. Plan to align localized copy and link to the approved public URL from that entry. | Existing Website route renders without authentication. Approve text, contact/legal identity and translations. Verify publicly accessible stable HTML, no login or regional redirect and exact Console URL. |
| Terms and publishing guidelines | Propose current stable aliases `/terms` and `/community-guidelines` and immutable versioned links from [the consolidated draft](UGC_POLICY_DRAFT.md). Combine Community and Marketplace guidelines unless distinct coverage is approved. Flutter publishing uses HTTPS URLs from the version descriptor. Web publishing uses the same descriptor. Signup retains the About links and fetches approved terms only at submission. | Hold new public routes and alias cutover. After approval, use one reviewed locale/version mapping, immutable version URLs and current aliases that cannot alter historical evidence. Add About links for Community and Marketplace guidance. Verify long text, navigation and error handling at 2× text and on narrow screens. |
| Account deletion and support | Keep public `/delete-account` and verified support email. Link Privacy to deletion, add a reciprocal Privacy link in the approved page revision and retain the in-app About deletion entry. The public form uses same-origin API routes. | Verify external unauthenticated GET, direct SPA deep links, the same-origin initiation, verify/confirm/status/cancel, app bearer flow, and keyboard/language support. Keep review of support email ownership and recovery pathway separate. [Disclosure wording](ACCOUNT_DELETION_PROPOSAL.md#aligned-account-deletion-disclosures-for-approval) |

Existing source references: [Web routes](../../Web/src/App.js) · [Footer privacy link](../../Web/src/components/home.jsx) · [Flutter About](../lib/views/features/about_screen.dart#L1108) · [Signup](../lib/views/auth/signup_screen.dart#L460) · [Flutter publishing dialog](../lib/views/shared/publishing_terms_dialog.dart) · [Web publishing dialog](../../Web/src/components/publishingTerms.jsx). Use approved HTTPS origin/descriptor configuration and keep temporary URLs out of production. The Markdown drafts are the review copies. Runtime legal content and production routing remain subject to approval.

The read-only browser check returned HTTP 200 for the live Privacy Policy and public deletion page. The current live Privacy Policy still mentions Google AI. In the local production build, both public pages rendered at 390 and 1280 pixels, the Privacy link opened the deletion page, and the email form rendered without submission or horizontal overflow. The shared HTML requested a missing `/logo_nb.png` favicon. The page logo loaded. External requests were blocked in the local browser check. A private preview of both drafts rendered with working anchor navigation at the same widths. No public copy was changed. [Current Privacy Policy](https://farmlead.in/privacy) · [Current deletion page](https://farmlead.in/delete-account) · [Favicon reference](../../Web/public/index.html#L5)

## Activation decisions and staged validation

- **Terms.** Approve exact version, translations and URLs; verify version table, privileges, gates and independent reporting/blocking/deletion. Use the same `AGRHI_UGC_TERMS_VERSION` across instances only after approval. New/current/older clients must be covered.
- **Account deletion.** Approve schema/media/provider inventory and tested restore/retention behavior. Provide approved `AGRHI_DELETION_SECRET` through secret storage, validated upload root and same-origin routing. Worker requires `AGRHI_DELETION_WORKER=enabled` and `AGRHI_DELETION_INVENTORY=verified` with the configured root. Keep enablement withheld until a separate approval. Staging validation must cover verified email, generic public responses, account freeze, pre-claim cancel, processing, media retry, chat/terms erasure and completion email. Verify that expected supported deletion transactions finish before public availability.
- **Retention.** Approve retention and safeguards in the [matrix](DATA_RETENTION_POLICY.md), including moderation 180 days as a proposal, support/log/backup and processor measures. Assign maintenance roles, audit and alerts. Configure `agrhi.moderation_retention_days` only in the approved pruning session. Keep its schedule inactive until approved. Existing display horizon is distinct from pruning.
- **FAQ.** Up to 30 days is approved as a proposed maximum. Independently review the [initial catalog](AI_CACHE_PRIVACY_PROPOSAL.md#initial-public-faq-catalog-for-review). After content and runtime approval, seed only versioned approved public text with the checked-in key utility, read grants and fixed expiry. Set `AGRHI_AI_PUBLIC_FAQ_VERSION` only on the authorized target. Verify fallback, expiration, stale response refusal, and tiny synthetic cover before enabling the optional bounded cleanup schedule.
- **Release.** Approve legal operator, contact ownership, effective date, public policy copy, support and appellate operations, Play declarations, target audiences/regions and verified processor terms. Final signed-device and Play artifact checks and reviewer access are still gates. Do not use archived artifact evidence for the production AAB.

## Verification record

71 Flutter tests, 22 PostgreSQL backend tests on disposable synthetic databases, seven Android checker tests and four Web tests passed. Flutter analysis, Dart formatting across 143 files, the Web production build and Git diff checks passed. Prior signed Android artifacts provide QA evidence. Production database grants, provider organization settings, end-to-end deletion and restore, and a newly signed device/Play candidate require separately approved verification.
