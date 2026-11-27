# AGRHI staging verification plan

This handoff covers verification requiring an approved isolated staging environment. No shared staging or production environment was used during R5. Treat local fixture artifacts, endpoints and keystores as QA data.

## Inputs and ownership

- The release owner approves the stage URL, trusted TLS chain, exact build/channel and test signing. Supply Flutter `API_BASE_URL` and Web `REACT_APP_API_ORIGIN` through secure configuration. Verify the public policy URLs and store destinations independently.
- The database and infrastructure owners provide disposable or isolated synthetic data, known schema and grants, audited routes, approved storage and test-only SMTP. Use two independent member accounts, farmer and retailer roles, an authorized administrator, and a disposable deletion account with a test inbox. Keep production activation decisions separate.
- Device QA supplies physical ARM64 and lower-memory Android hardware including 16 KB coverage, and access to macOS/Xcode and an iOS test device. Use the prior same-key QA build for upgrade tests and a fresh candidate with published local hashes.

## Stage sequence

1. Verify exact artifact identity, versions, signed certificate, merged permissions, ABI, ELF/ZIP alignment, bundletool and actual guest page size. Test negative startup expectations with missing and invalid origin in isolated builds.
2. Verify sign-in/signup, email verification, reset, account ownership, moderated operations, reporting, blocking and Terms with synthetic roles. Confirm receipt-based deletion, SMTP, paused worker outside test scope and recovery of the local setup. Check that credentialed requests from the signed APK and browser stay on configured origins.
3. Rehearse offline farm and crop writes, pending diagnosis, profile revisions, failed upload, duplicate acknowledgements, restart, forced reauthentication, same-owner recovery and rejection of an account switch. Rehearse update with and without pending work. Scope Community draft persistence and multi-device conflicts to separate product approval.
4. Exercise approved ingress for correct proxy/client-IP trust, CORS, TLS, HSTS and throttling. Check private diagnosis and account profiles over actual signed-in, anonymous and different-account paths. Verify aliases, revocation and cache policy for diagnosis bytes and previously acquired public media. Measure latency and request counts without collecting secrets.
5. Record cold/warm/startup and signed-in timing on matched physical configurations. Profile Flutter frames, rebuilds, memory, network, decoding, media/player disposal, model inference, camera and actual translation. Check offline/slow/reconnect routes separately from normal connectivity.
6. Test standard and 2× settings, small/large screens, keyboard order, Tamil/English, TalkBack and VoiceOver, dynamic errors/dialogs, notification permissions and preview privacy. Record exact observed pass or failure per flow.

The [R5 report](SECURITY_REMEDIATION_R5.md), [runtime performance](RUNTIME_PERFORMANCE_REPORT.md) and [device evidence](DEVICE_COMPATIBILITY_REPORT.md) establish what ran locally. Use [production deployment procedures](PRODUCTION_DEPLOYMENT_PLAN.md) only with separate authorization.

For R6 candidates, include a fresh credential-store restore check on Android 11 or lower and Android 12+ cloud/device transfer. Check picker and camera on supported devices before and after the legacy storage permission removal. Profile Community video replacement, trim, cancellation and exit on a physical device. [R6 artifact and source evidence](DEVICE_COMPATIBILITY_REPORT.md#phase-r6-android-verification)
