# AGRHI release checklist

**26 November 2026 · Release gate open.** Use this checklist on the exact candidate artifact. The local version is `1.1.3+11` and Android ID is `app.agrhi.com`. Record source revision or worktree snapshot, Flutter/Dart/Java, SDK, ABI, build number, endpoint environment, device model/OS/page size, artifact hash and test result in the release record. [Final audit](FINAL_AUDIT_REPORT.md)

## Completed local checks

- [x] Flutter static analysis and 63 Flutter tests, including 59 prior tests plus four Phase 6 regressions.
- [x] Flutter arm64 release bundle with placeholder HTTPS. Missing release endpoint failed with the expected compile-time assertion.
- [x] Local Dart import graph has zero circular groups. Git diff validation and touched-file formatting checks.
- [x] Seven Python Android ELF checker tests.
- [x] Native x86_64 debug baseline compilation on the normal Windows Gradle host.
- [x] Rebuilt isolated debug APK verified the transitive phone-state permission was removed. Debug signature, ZIP alignment and 15 checked ELF libraries passed. The 4 KB emulator reached sign-in after notification denial, with standard and 2× text and a reachable input field.
- [x] Fresh and seeded v1/v2 SQLite SQL fixtures to v3. Injected failure rolled back, retry preserved records, and the farm relation query used four SELECTs.
- [x] Separate native Android QA probe passed v1→v3 and v2→v3 synthetic sqflite upgrades and ran the bundled TFLite plant gate. Historical binary upgrades and crop disease inference remain in the device matrix.
- [x] Final follow-up reran 63 Flutter tests, seven Android checker tests, analysis, full Dart formatting, zero-cycle scan and diff validation. Fresh offline isolated debug build passed signature, ZIP alignment and 15 checked ELF libraries.
- [x] Source review of Android manifest/network settings, iOS privacy prompts and minimum target, and moderation roles. Release artifact and runtime checks below remain open.

Local commands from `App/` with existing resolved versions:

```powershell
flutter --version
flutter analyze --no-pub
flutter test --no-pub
python -B -m unittest discover -s tool -p test_check_android_native.py
flutter build bundle --release --no-pub --target-platform android-arm64 --dart-define=API_BASE_URL=https://api.example.invalid/api
git diff --check
```

## Android build and signing

- [x] The release owner approved fetching missing pinned Flutter 3.47.1 profile/release engine artifacts and their existing build dependencies from the configured trusted repositories. The retry used Java 17, Gradle 9.1.0, AGP 9.0.1, Kotlin 2.3.20, NDK 28.2.13676358 and engine `5d531788691ec3404cac0cee66ead4007b177363`. Preserve the lockfiles and tool versions on CI. [Exact artifacts](FINAL_AUDIT_REPORT.md#release-artifact-and-environment)
- [x] Confirmed the cache now holds all eight pinned profile/release embedding and ABI binaries.
- [x] Built the profile APK, release APK and release AAB offline with the existing pinned tools. Used a placeholder HTTPS endpoint and disposable QA signing. Both release signatures matched the QA certificate. Verified the package ID, version, min API 24, target API 36, three shipped ABIs and merged permission list. [Artifact hashes](FINAL_AUDIT_REPORT.md#local-release-apk-and-aab)
- [ ] Obtain approved endpoint values and staging identities. Populate the build host's ignored `android/key.properties` through secure release configuration. Compare signing certificate to the Play upload certificate without printing passwords or exposing the keystore. Use a disposable offline key only to test packaging.
- [ ] Confirm the Play version code and obtain release-owner approval before changing the repository's version. Preserve the application ID and confirm the expected manifest permissions, min and target SDK and ABIs on the final artifact.
- [ ] Build each variant independently to distinguish dependency failures. Set `AGRHI_STAGING_API`, `AGRHI_PRODUCTION_API`, `AGRHI_BUNDLETOOL` and `AGRHI_QA_DEVICE` from the approved release environment. Preserve historical artifacts by building in a clean release checkout or approved isolated copy.

```powershell
flutter build apk --debug --no-pub --target-platform android-x64 --dart-define=API_BASE_URL=$env:AGRHI_STAGING_API
flutter build apk --profile --no-pub --target-platform android-arm64 --dart-define=API_BASE_URL=$env:AGRHI_STAGING_API
flutter build apk --release --no-pub --dart-define=API_BASE_URL=$env:AGRHI_PRODUCTION_API
flutter build appbundle --release --no-pub --dart-define=API_BASE_URL=$env:AGRHI_PRODUCTION_API
$aab = 'build/app/outputs/bundle/release/app-release.aab'
$apk = 'build/app/outputs/flutter-apk/app-release.apk'
$buildTools = Join-Path $env:ANDROID_HOME 'build-tools/36.0.0'
Get-FileHash -Algorithm SHA256 $aab,$apk
jarsigner -verify $aab
& "$buildTools/apksigner.bat" verify --print-certs $apk
& "$buildTools/aapt.exe" dump badging $apk
```

### Native packaging and 16 KB

- [ ] Inspect all shipped ABI libraries. Verify the same AAB that you intend to distribute and the APKs it generates. Use Build-Tools 35+ and the release host's approved bundletool installation.

```powershell
python tool/check_android_native.py $aab
python tool/check_android_native.py $apk
java -jar $env:AGRHI_BUNDLETOOL dump config --bundle=$aab
java -jar $env:AGRHI_BUNDLETOOL build-apks --bundle=$aab --output=release-qa.apks --mode=universal
python -m zipfile -e release-qa.apks release-qa-apks
python tool/check_android_native.py release-qa-apks/universal.apk
& "$buildTools/zipalign.exe" -c -P 16 4 $apk
& "$buildTools/zipalign.exe" -c -P 16 4 release-qa-apks/universal.apk
adb devices -l
adb -s $env:AGRHI_QA_DEVICE shell getconf PAGE_SIZE
```

- [x] The standalone and bundle-derived QA release APKs passed 16 KB ZIP alignment and signature verification. The AAB and both APKs each passed 18 arm64/x86_64 ELF checks. Bundletool 1.18.3 validated the AAB and confirmed `PAGE_ALIGNMENT_16K`.
- [x] A dedicated x86_64 Android API 37 QA emulator reported `16384` bytes per page. The profile, standalone release and bundle-derived APKs rendered Sign In, with installed hashes confirmed for both release APKs. A separate debug probe passed native sqflite v1 and v2 upgrades to v3 and executed the bundled TFLite plant gate. Three-button navigation allowed the tests to proceed after a repeated emulator graphics crash.
- [ ] Inspect the exact production candidate and confirm bundletool shows `PAGE_ALIGNMENT_16K` with passing ELF and ZIP alignment on its generated APKs. Verify Play-distributed splits through an authorized testing track when available. Complete the device matrix on 16 KB ARM64, including inference, camera, media upload, translations, SQLite and accessibility. [Official Android 16 KB procedure](https://developer.android.com/guide/practices/page-sizes)

## Staging and device matrix

Use an approved HTTPS staging API and two distinct approved member accounts, appropriate farmer/retailer roles, a separate moderator, and a disposable account with access to its OTP inbox. Obtain sanitized media/Plant Doctor fixtures and access to the staging web deletion flow. Keep endpoint/staging secrets outside Git, logs and screenshots. Use test-only accounts for deletion or moderation action. Run on min supported Android, a current Android system, an arm64 phone, constrained hardware/network, and a 16 KB device or emulator. Record exact cases and results.

| Check | Expected outcome |
| --- | --- |
| Auth | Signup, invalid login, password reset, email verification paste/autofill/resend, first launch, existing offline login, expiry and repeated refresh. Correct safe status and no duplicated token replay or previous-account UI. |
| Two-account isolation | Queue farms, crops, profile edits/photos and Community uploads under account A. Verify sign-out/switch blocks while pending, restart and reconnect work, exact ACK preserves newer changes, then switch to B after resolving pending state. No A data appears or is written under B. |
| DB upgrade | Install supported older app on a QA device, seed synthetic farms, crops, analyses, reminders, subsidies and dirty records, then upgrade with matching test signing. Compare counts, IDs, references, pending flags, ordering, schema and results after restart. Exercise update-required with successful sync and review the explicit warned skip path. |
| Dashboard and notifications | Role tools, weather and reminder states, grant/deny and later recover notifications, test a tap when active, backgrounded, signed out and terminated. Required update remains visible and model-library stack is correct. |
| Community/moderation | Feed filters, paging during refresh, media, comments, upload retry, repeated save, failed report draft, duplicate report, unique reporter thresholds, visibility, owner isolation and admin actions. Verify any required user-report/block workflow before release. |
| Marketplace and stores | Cached default browse per account and exact location, search/filter and location invalidation, stale/error/empty states, contact/directions, inventory and edit/setup permission. |
| Plant Doctor and history | Camera/photo deny, permanent denial and recovery, gallery, cancellation/retry, model validation and actual inference on good and invalid fixtures, history detail and progressive thumbnails. |
| Profile/support/settings | Local vs synced changes, photo replacement, language pack/offline use, feedback and history, About, map, subsidies, staged deletion and retention. |
| Accessibility and lifecycle | System text at standard and 2×, keyboard-open forms and reporting sheet, TalkBack/VoiceOver focus order and labels, contrast and button targets, gesture/three-button insets, narrow/landscape and long localized strings. Confirm no freeze or system ANR during background/resume or interrupted data operations. |

For profiling, use equivalent profile builds, app/test data, same device/API/RAM/network and repeated runs. Record cold activity launch with `adb shell am start -W`, warm resume, Flutter first frame and first usable interaction separately. Use Flutter DevTools for frame/CPU/memory and count requests through approved staging instrumentation. Compare archive/APK byte sizes with equivalent ABIs and build modes. The earlier 4.895 s measurement describes Android activity launch on an older emulator APK.

## Google Play Console

- [x] Prepared the legal drafts, source and SDK data inventory, proposed Data safety responses, current Console checklist and production/restore runbook. Re-ran the local regression suites and rendered the public privacy/deletion pages and draft preview without making a deletion request. [Consolidated Play checklist](GOOGLE_PLAY_CONSOLE_CHECKLIST.md) · [Deployment plan](PRODUCTION_DEPLOYMENT_PLAN.md)
- [ ] Approve exact operator/contact, Terms and Privacy copy, versioned URL mapping, deletion disclosures, provider handling and declarations, and eligible audience/distribution. Obtain fresh signed candidate evidence before Console submission.

- [ ] Confirm the current handheld target API requirement in the exact merged artifact. The published requirement for new and updated handheld submissions is API 36. Review any console advisories, approved build number, upload signing certificate, internal test results and 16 KB eligibility. Obtain authorization before upload or distribution. [Target API requirements](https://support.google.com/googleplay/android-developer/answer/11926878)
- [ ] Verify privacy policy URL and claimed data practices, Data safety declarations, app access instructions for reviewers, permissions/foreground-service declarations as applicable, content rating, and appropriate developer/account/store details. Compare Android backup/restore and server logs against actual disclosures. [Google Play user data policy](https://support.google.com/googleplay/android-developer/answer/10144311)
- [x] Public browser navigation rendered the deletion form and privacy policy at HTTP 200. An earlier non-browser GET of the deletion URL returned 404. The browser check used read-only navigation. [Public deletion page](https://farmlead.in/delete-account) · [Privacy policy](https://farmlead.in/privacy)
- [ ] Verify routing for `POST /api/users/delete-account-request` and the mobile `/account-deletion/*` endpoints, Web submission, in-app OTP, associated-data deletion and disclosed retention with disposable staging identities. Record staging evidence and the verified public resource in Play Console. [Account deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111)
- [x] Reviewed actual deletion entry points, ownership checks, data and media relationships, privacy disclosures and the existing local session boundary. [Account deletion proposal](ACCOUNT_DELETION_PROPOSAL.md)
- [x] Implemented app and Web challenge, consent, receipt and queued cancellation, administrator initiation through the unified queue, worker cleanup and migration 004. [Implementation handover](ACCOUNT_DELETION_PROPOSAL.md#implementation-record)
- [x] Verified migration and rollback on disposable PostgreSQL. Passed 67 Flutter tests, nine backend tests, seven Android checker tests, analysis, formatting and the Web production build. [Verification](ACCOUNT_DELETION_PROPOSAL.md#isolated-verification)
- [ ] Reconcile approved schema, storage and processor inventory, verify historical email integrity, approve scoped AI-cache remediation and retention defaults, configure staging mail and same-origin routing and rehearse full fulfillment. Obtain explicit release approval before enabling a production worker or publishing privacy/Play updates.
- [x] Implemented dedicated user reporting, mutual blocking, private warnings and reversible account restrictions. [Implementation report](PLAY_STORE_COMPLIANCE_REPORT.md)
- [x] Verified migration and rollback in isolated PostgreSQL 17 and passed five backend integration tests, 65 Flutter tests, Flutter analysis and formatting, seven Android checker tests, and the Web production build.
- [ ] Apply migration 003 to approved staging before deploying the dependent server. Rehearse rollback, then stage independent block ownership, two-device cache refresh, direct API access, account moderator actions and unchanged content thresholds. Confirm the proposed retention policy and schedule pruning before release.
- [x] Implemented versioned publishing terms on the server, Flutter and the Web retail manager, and rehearsed migration 005 and rollback on disposable PostgreSQL. [Implementation and verification](TERMS_ENFORCEMENT.md)
- [ ] Approve the actual terms and guidelines and their exact versioned HTTPS documents. Verify deployed grants and migrations in approved staging. Exercise older clients, signup, Community/Farm Store/retail, offline drafts, moderation and support. Confirm rollback and authorize coordinated configuration before activating the gate. [Draft wording](UGC_POLICY_DRAFT.md) · [Google Play UGC policy](https://support.google.com/googleplay/android-developer/answer/9876937)
- [x] Implemented local cache cutover, owner-scoped conversation history, and migration 006 with rollback and isolated tests. Prepared configurable retention tooling and a data inventory. [AI cache assessment](AI_CACHE_PRIVACY_PROPOSAL.md) · [Data retention proposal](DATA_RETENTION_POLICY.md)
- [ ] Approve migration 006 and exact staging grants, public FAQ catalog and TTL, moderation and backup retention, and provider settings. Verify legacy cache and matched-prompt log scope using metadata, authorize retirement separately and prove outcome before deletion-worker activation. Keep production terms and retention schedules off pending approval.
- [ ] Confirm live data flows, processor controls and verified retention before finalizing Privacy Policy or Data safety. Keep production account deletion disabled until associated data, retry and restore coverage are verified.

## iOS release

- [ ] On macOS with the approved Xcode/CocoaPods and pinned Flutter, verify Pod lock/native compatibility and build with the approved signing team and bundle ID. Use the required Apple Xcode/SDK for the actual submission date. Review the existing iOS 15.5 deployment target, camera/photo/mic/location purpose strings and native plugin initialization.

```sh
flutter analyze --no-pub
flutter test --no-pub
flutter build ios --release --no-codesign --dart-define=API_BASE_URL="$AGRHI_STAGING_API"
flutter build ipa --release --dart-define=API_BASE_URL="$AGRHI_PRODUCTION_API"
```

- [ ] Inspect archive/signing on the approved host. Test Keychain, secure session restoration, privacy prompts, notification lifecycle, camera/mic/photo choice, ML inference, timezone, offline SQLite, low-memory resume and VoiceOver on physical iPhones. Verify iOS privacy declarations and account deletion. App Store distribution requires explicit approval.

## Phase R3 dependency gates

- [x] Patch reviewed npm runtime and tooling matches within the approved compatibility scope. Verify clean locked installs, R1/R2 regression, Server/Flutter/Web tests and Web compilation. [R3 report](SECURITY_REMEDIATION_R3.md)
- [x] Verify local cutover rejects legacy and revoked session credentials and preserves pending work for the same Flutter account. [Cutover evidence](SECURITY_REMEDIATION_R3.md#verification)
- [ ] Confirm Linux Server prebuilt binaries, exact runtime and CI SBOMs, script provenance and remaining Nodemailer, SheetJS, Nodemon and CRA dependency decisions.
- [ ] Approve an Android vendor-supported plan for Guava and ML Kit's OkHttp. Verify exact APK/AAB, native libraries, permissions, signing, 16 KB pages, translation/inference and camera flows.
- [ ] Resolve iOS dependencies on macOS and verify native permissions, ATS, privacy manifests, required reasons and the signed build.
- [ ] Rehearse the server cutover on approved staging with coordinated Web support, verified grants, edge media privacy, rate limits and synthetic SMTP. Keep production controls inactive pending approval.

## Phase R4 gates

- [x] Apply and verify local Web origin/session, farm/crop, image retirement, sync acknowledgement, logging and signup fixes. [R4 report](SECURITY_REMEDIATION_R4.md)
- [ ] Configure and validate the approved HTTPS `REACT_APP_API_ORIGIN` and Flutter `API_BASE_URL` in exact release candidates. Confirm model and API targets respond directly, with no download or credential-bearing redirect.
- [ ] Verify actual browser and edge behaviour, proxy trust, CORS origins, distributed throttling, SMTP, audit retention, grants, staging media aliases, cache and offline session recovery with approved synthetic data.
- [ ] Verify signed Android and iOS candidates, private backup exclusions, permissions, physical device tests, 16 KB pages and the R3 dependency release gates. [R5 verification scope](REMAINING_AUDIT_FINDINGS.md#phase-r5-runtime-plan)

## Phase R5 gates

- [x] Reverify local Flutter, Server, Web and Android checker regression evidence and the Web keyboard fix. [Results](SECURITY_REMEDIATION_R5.md)
- [x] Capture fresh QA Android artifact checks and local emulator caveats. [Device report](DEVICE_COMPATIBILITY_REPORT.md)
- [ ] Verify the production certificate, trusted endpoint, signed split APKs, merged release permissions, and physical ARM64 16 KB device behavior.
- [ ] Rehearse authenticated staging, media and SMTP, offline upgrade and recovery, rendering/memory profiling and cross-device accessibility. Resolve dependency and infrastructure decisions with the owner. [Staging test matrix](STAGING_VERIFICATION_PLAN.md)
- [x] Complete the approved independent R6 audit. Preserve the historical scores. [R6 reassessment](REMAINING_AUDIT_FINDINGS.md#phase-r6-independent-reassessment)

## Phase R6 gates

- [x] Review all original findings and independently recheck local security, ownership, rollback and Web HTTPS/keyboard behavior.
- [x] Verify the new merged Android storage permissions and both versions of credential backup rules.
- [x] Package the R6 QA APK/AAB offline, check signatures and 16 KB alignment, validate the AAB and smoke-test the exact APK on a 16 KB emulator. [R6 artifacts](DEVICE_COMPATIBILITY_REPORT.md#phase-r6-android-verification)
- [ ] On physical Android, verify pre-Photo Picker gallery/video selection, camera capture and Android cloud/device transfer restore. Confirm restored data requires the correct owner and never restores reusable session credentials.
- [ ] Verify the production upload certificate, Play-generated split packages, exact physical ARM64/16 KB and older supported Android behavior, signed iOS and physical accessibility/offline tests.
- [ ] Rehearse approved staging with synthetic accounts, mail, cross-device/offline recovery, upgrade, media ownership/CDN behavior, policy pages and deletion. Capture comparable physical render and memory measurements.
- [ ] Obtain signed-off dependency, infrastructure, policy and activation decisions before publication. Keep the production hold in force.
