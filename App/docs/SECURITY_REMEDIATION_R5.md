# AGRHI Phase R5 runtime and security verification

Local verification on 27 November 2026. R5 is scoped to runtime evidence and a confirmed accessibility fix. The baseline scores 5.80/10 and 6.25/10 remain historical. [Runtime performance](RUNTIME_PERFORMANCE_REPORT.md) · [Accessibility](ACCESSIBILITY_VERIFICATION_REPORT.md) · [Device compatibility](DEVICE_COMPATIBILITY_REPORT.md) · [17 findings](REMAINING_AUDIT_FINDINGS.md)

## Confirmed change

Web administrator sign-in excluded the password visibility button from keyboard navigation. The focused regression found `tabIndex=-1`. The fix restores usual tab order and visible focus, explicitly names both fields, and announces authentication errors. Tests cover the toggle and inputs. The Web behavior change does not affect authorization, credential storage, request origin, or redirects. [Implementation](../../Web/src/components/LoginForm.jsx) · Regression

## Security and reliability coverage

| Verification | Evidence and limits |
| --- | --- |
| Administrator privilege and update settings | Synthetic HTTP fixtures reverify scoped signup and owner edits, protected update writes, fresh administrator checks, allowed update destinations and invalid stored destinations. Production grants, interactive settings and store endpoint remain separate. |
| Profile, diagnosis and listing media | Local fixtures reverify owner-only private profile/media and no-store, shared listing image ownership and staged rollback. Actual proxy/CDN aliases, externally retained public assets and ARM64 cache behavior require separate validation. |
| Recovery and session cutover | Synthetic accounts reverify one winner on concurrent reset, rollback on password update failure, single-use and expiry checks, old-format token rejection and access/refresh revocation. Android device reauthentication with pending work and real SMTP delivery require approved endpoint, account and mailbox. |
| Farm/crop isolation and offline state | Disposable PostgreSQL verifies owner predicates and transaction boundaries. Flutter tests cover late acknowledgements, pending profile edits, same-account recovery, different-account isolation, mandatory-update order and duplicate catalog work. Process death with queued production-format records, cross-device conflicts and durable Community drafts remain open. |
| Marketplace, Community and privacy features | Local suites reverify account/location cache scope, seller-phone stripping, stale response invalidation, mutual blocking, confidential reporting, moderation, Terms and account deletion. Replay on-device with a synthetic second account and the real storage/timing topology. |
| Browser and production configuration | Chromium used the actual configured and unconfigured production Web bundles on loopback HTTPS. A disposable exact certificate pin was isolated to that browser process. A separate Node TLS request verified the hostname and certificate against the fixture certificate. Other browser destinations were blocked. Anonymous protected navigation, safe missing-config behavior, legal/deletion entry rendering, fixture login, moderation/retail request and expiry work locally. Synthetic browser responses are separate from the real Server fixtures. |
| Logging and AI | R4 request-log redaction and synthetic AI retention/privacy checks pass. No production logs, SMTP inboxes or AI providers were used. Deployed logging and provider data controls remain operational checks. |

## Dependency and release recommendation

Carry forward the [R3 inventory](DEPENDENCY_SECURITY_INVENTORY.md) and [R4 exposure assessment](SECURITY_REMEDIATION_R4.md#dependency-and-release-gates). Nodemailer, SheetJS, Nodemon's dependency chain, CRA tooling, Android Guava and ML Kit OkHttp remain open to release-owner disposition. There were no application dependency, native toolchain, schema, role-model or application version changes.

Hold production release until exact signed build, trusted endpoint and ingress, synthetic staging account/mail/media verification, physical device coverage, dependency disposition and Play/iOS policy evidence are available. No production enrollment, publication, or control activation was performed.

## Verification record

| Check | Final local result |
| --- | --- |
| Flutter | 77 tests passed. Static analysis passed and 145 Dart files passed the format check. The local graph has 130 Dart files and 591 import/export edges with zero cycles. |
| Server | 32 tests passed across user safety, account deletion, Terms, AI cache retention, R1/R2 security, SMTP input, farm/media integrity and log privacy. All database tests used new disposable PostgreSQL databases. Syntax and focused no-undefined/unreachable lint passed for 71 JavaScript files. |
| Web | 12 tests passed, including the new keyboard regression. Both the explicit HTTPS and missing-configuration production builds completed. Chromium verified the expected safe fallback, keyboard sequence and protected routing against the loopback HTTPS fixture. |
| Android | Seven checker tests passed. All four fresh local Android artifacts compiled. APK signatures, ZIP and 64-bit ELF checks and AAB validation passed. The exact QA release was installed and rendered Sign In on a measured 16 KB x86_64 guest. An isolated debug probe also completed legacy SQLite upgrades and a secure-storage round trip. The no-define Flutter release compile failed at the expected assertion. [Exact artifact evidence](DEVICE_COMPATIBILITY_REPORT.md#fresh-artifact-results) |
| Dependency scans | Official npm scans returned 4 Server and 29 Web package results, with zero critical package results. OSV returned no matches for 163 hosted Pub pairs, plus the same three advisories on two packages across the 157 resolved Maven input pairs. This preserves the R3/R4 scope and risk. |
| Worktree | Git diff validation passed. The Web sign-in component and its focused test are the only R5 source/test changes. The requested reports and historical handoffs were updated. `STAGING_VERIFICATION_PLAN.md` was absent and is now included. |

## Phase R6 independent audit scope

Review the R1–R5 code and fresh artifacts as separate evidence. Re-run the security/owner/rollback and HTTPS controls independently and confirm before-and-after evidence for the Web keyboard fix. Review all 17 original findings, stale-release comparisons, remaining dependencies, exact staging behavior, device evidence, and authorization and operational release gates. Maintain the historical scores until R6 conducts its independent reassessment. Phase R6 requires approval.
