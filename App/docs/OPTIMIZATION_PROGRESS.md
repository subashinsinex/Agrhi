# AGRHI Mobile App Optimization Handover

Updated 26 November 2026. Phase 6 completed the available local verification. Production release remains blocked. The implementation and tests are in an uncommitted worktree alongside pre-existing changes. [Final audit](FINAL_AUDIT_REPORT.md) · [Release checklist](RELEASE_CHECKLIST.md)

## Start here

- Use the repository at `F:\Subash\Agrhi` and run Flutter commands from `App/`. Read the repository instructions before editing. Read the design guide before visual work. [AGENTS.md](../../AGENTS.md) · [UI-UX.md](../../UI-UX.md)
- Capture `git status --short` and inspect affected diffs. The worktree includes in-progress Community and Marketplace reporting and moderation, Server and Web changes, and pre-existing App assets and migrations. Preserve those edits and the optimization changes. Do not reset, restore, clean, commit, push, publish, or deploy without explicit authorization.
- Keep Flutter, Material 3, MVC, Provider, ChangeNotifier, SQLite, current business rules, API contracts, schemas, translations, offline workflows, and server-side access controls. Obtain approval before changing dependencies, schemas, indexes, API contracts, or business rules. Revalidate reported findings against current code before editing.
- After approval, implement only the authorized phase, verify affected flows and the existing regression suite, review the diff, and stop for the next phase's approval. Use Context7 when dependency or platform API compatibility needs verification. Reserve Playwright for necessary Web checks.
- Current manifest is `1.1.3+11`, Dart constraint `^3.12.0`, Flutter `>=3.44.0`. Phase 3 used Dart 3.13.1 and the Flutter SDK under `F:/SDK/flutter`. Android application ID is `app.agrhi.com`, with Gradle 9.1.0, AGP 9.0.1, NDK 28.2.13676358 and iOS deployment target 15.5. Recheck the local toolchain and manifest in the new session. [App setup](../README.md) · [Android release checks](android-release-checks.md)

## Original comprehensive audit

The read-only audit reviewed accessible routes and feature source, application startup, network and persistence code, shared UI, and Android release tooling. A narrow Server review confirmed JWT middleware and role enforcement on moderation routes. Full backend authorization, signed current release, accessibility, and device performance coverage remained open.

The principal strengths were useful offline features, platform secure storage for session tokens, auth refresh coalescing, shared validation and recovery, pagination and lazy feeds, and Plant Doctor model validation, cancellation and isolated inference. The baseline stack was a layer-based MVC app with feature views, Provider/ChangeNotifier, sqflite, signed-in preferences, device-level language preferences, Hive and ML Kit translations, and HTTP/Dio networking. Navigation combines named routes with feature-level `Navigator` calls. Keep this structure and improve the most coupled boundaries incrementally.

| Area | Original score | Evidence at the audit baseline |
| --- | ---: | --- |
| UI/UX | 7/10 | Recognizable AGRHI branding and useful flows, with uneven form, loading and empty-state patterns. |
| Performance | 6/10 | Lazy feeds and isolated inference coexisted with blocking startup, repeated sync, farm N+1 reads, and full-size media decoding. |
| Architecture | 7/10 | Clear layers with route, authentication and model import cycles and several large files. |
| Code quality | 6/10 | Shared validators and errors, with inconsistent async ownership and exception handling. |
| Maintainability | 6/10 | Community, Crop Care and database orchestration concentrated substantial logic in a few files. |
| Scalability | 6/10 | Pagination and offline storage helped, while duplicated requests and relation queries grew with activity or data. |
| Security | 5/10 | Secure storage and server role checks existed alongside endpoint and bearer-forwarding risks. |
| Accessibility | 5/10 | Button contrast, text scaling, labels and responsive layout needed work. |
| Reliability | 5/10 | Offline support existed alongside unsynced-work loss, stale requests and ambiguous failure states. |
| Production readiness | 5/10 | Static and historical artifact checks passed, with native runtime and current release verification incomplete. |

The findings below preserve the original risks and the verification approach. File anchors identify the relevant code even where lines shifted after implementation. Effort and regression risk are relative estimates.

| Priority | Original finding and impact | Code anchor | Disposition and verification | Effort / risk |
| --- | --- | --- | --- | --- |
| Critical | A private HTTP fallback conflicted with Android cleartext policy and could produce an unusable or insecure release endpoint. | `core/utils/constants.dart` | Phase 1 requires explicit release HTTPS configuration. Verify valid configuration and the missing-define compile failure. | Small / medium |
| Critical | Logout cleanup could erase unsynced app-owned rows and related files. | `services/auth_service.dart`, `services/pending_work_service.dart`, `views/shared/update_screen.dart` | Phase 1 guards sign-out and switch after draining owned work. Phase 2 preserves SQLite after successful mandatory-update sync. Rehearse sign-out, expiry and update with queued edits. | Medium / high |
| High | Absolute media URLs could receive the API bearer, with redirect behavior expanding the exposure. | Authenticated media callers and `services/media_download_service.dart` | Phase 1 establishes exact-origin header rules and bounded redirect validation. Test requests at every redirect hop. | Medium / high |
| High | Profile sync could clear edits made after its request snapshot. Community retry could escape session coordination. | `services/sync_service.dart`, `views/features/profile_screen.dart`, `controllers/post_upload_controller.dart` | Phase 1 adds exact acknowledgments and owned uploads. Exercise delayed responses, retries and account transitions. | Medium / high |
| High | Optional startup work and sequential config/session reads delayed routing. Login waited for photo and sync, ran redundant catalog work and checked shop status. | `app/bootstrap.dart`, `app/startup_gate.dart`, `views/shared/splash_screen.dart`, `views/auth/login_screen.dart` | Phase 3 parallelizes independent reads, defers optional work and preserves update precedence. Measure installed builds during Phase 6. | Medium / high |
| High | Community refresh/pagination races, Crop Care selection/disposal races and Marketplace search could display old results or lose visible data on failure. | Community, Crop Care and Marketplace screens | Phases 2–3 establish request ownership and preserve safe loaded content. Simulate delayed responses, disposal and retries. | Medium / medium |
| High | Offline routing could block Marketplace despite a cache, and mixed search/default results could pollute that cache. | `core/utils/routes.dart`, `services/market_place_services.dart`, `views/features/market_place/market_place_screen.dart` | Phase 2 opens the route offline and saves default-browse results only. Phase 3 binds listings to exact coordinates. Test offline, changed location and cache misses. | Medium / medium |
| High | White elevated-button text had poor contrast on the bright brand green. Root 0.8–1.3 scaling overrides part of the device text preference. | `app/app.dart` | Phase 2 improves elevated-button contrast. Phase 4 still needs adaptive layouts, system text scale and custom-control checks. | Medium / medium |
| Medium | Marketplace, geocoding and weather preferences lacked explicit account ownership. Raw server bodies and transport errors could leak details. | Preference consumers, `services/api_service.dart`, `models/api_response.dart` | Phase 1 scopes private cache access and maps safe errors. Test stale writers, account switches and redaction. | Medium / high |
| Medium | Farm list loading performed 1 + 3N reads. Widget rebuilds could create additional SQLite futures. | `data/database/database_helper.dart`, `views/features/crop_care/crop_care_screen.dart` | Phase 3 batches relations and keeps loaded snapshots. Compare query counts, relation ordering, pending flags and empty lists. | Medium / medium |
| Medium | Thumbnails decoded large sources. Video progress could rebuild a broad subtree. A completed disease thumbnail could requery the whole history. | Community, Marketplace, profile, Farm Store, dashboard and disease history views | Phase 3 bounds thumbnail decodes, narrows video updates and refreshes only the affected history row. Verify on-device memory, scrolling and decode quality. | Medium / medium |
| Medium | Connectivity instances duplicated work. Per-request HTTP clients and periodic sync added potential radio and connection overhead. | `services/connectivity_service.dart`, `services/api_service.dart`, `services/boot_sync_service.dart` | Phase 3 shares checks and coalesces selected sync reads. Existing 5-second freshness and 30-minute periodic sync policy should be profiled before changing. | Medium / high |
| Medium | A failed shop inventory request could look like genuine empty stock. Several forms mixed validation, failure and loading states. | `services/farm_store_service.dart`, `services/retail_service.dart`, store and retail views | Phase 2 distinguishes failed, stale, offline and empty states and guards repeated submissions. Check stale stock and draft recovery. | Small / medium |
| Medium | Permission requests during boot and a fixed Asia/Kolkata reminder policy warranted review. The root language subscription and four decorative dashboard blur elements increased rendering work. | `services/notification_service.dart`, `app/app.dart`, dashboard | Phase 3 schedules full notification init after the first frame and narrows the root subscription. Verify reminder semantics, permission handling and paint cost in Phases 4 and 6. | Medium / medium |
| Medium | Client registration accepts four characters. The backend rule and account policy were unverified. | Signup and shared validators | Confirm the contract and product policy before changing client validation. Test signup, reset and login together. | Small / medium |
| Medium | Import cycles and large files complicate changes. The original import review covered 107 Dart libraries. | Route/connectivity, auth/API and ML worker/model boundaries, plus feature imports | Phase 5 maps current cycles and extracts only demonstrated seams. Test route behavior, refresh and isolated inference. | Large / high |
| Low | Analyzer config suppresses existing lint categories. Some direct dependencies have broad constraints. | `analysis_options.yaml`, `pubspec.yaml` | Track diagnostics without new suppressions. Confirm references and transitive constraints for packages such as `path` and `http_parser` before proposing changes. | Small / medium |

### Original feature review and roadmap

- Authentication included signup, login, email OTP and password reset. Priorities were reliable form and clipboard behavior, useful errors, secure session recovery and fewer post-login blockers. Profile and account deletion needed clear pending/confirmed states and consistent dialogs.
- Dashboard and menu exposed weather, reminders, profile and settings. The hierarchy favored large decorative elements in places. Prioritize current farm tasks and actionable status, show section freshness or failure independently, and preserve edge-to-edge insets.
- Community covered feed, editing, comments, media uploads and reporting. Marketplace covered browsing, search, filtering and product detail. Both needed late-response protection, honest retry/empty states and consistent action sheets. My Reported Content and admin moderation screens existed in the source. The mobile audit did not find a reachable flow for them, so revalidate wiring and preserve moderation role checks before adding an entry point.
- Crop Care, Farm Store and Retail Management supported farms, crop and shop/product CRUD. Priorities were cheaper local reads, draft safety, meaningful inventory states and clearer dense layout. Map placement, permissions and geocoding also warranted device checks. Verify subsidy search and long translated labels.
- Plant Doctor supported camera, local inference, disease history and model management. Its priorities were permissions, cancellation, model recovery, progress, compact images and a stable offline inference path. Help & Support and feedback needed clear submission outcomes. About and account deletion needed accessible copy and confirmations.
- The app has a light Material theme. Dark-theme support was a product decision. AI Chat source existed without a discovered entry route. The audit found no dedicated IoT pairing or telemetry screen in `App/lib/`. Confirm feature scope before adding navigation or a device workflow.
- The roadmap was Phase 1 security and data integrity, Phase 2 quick wins and reliability, Phase 3 startup and performance, Phase 4 UI/UX, Phase 5 architecture and maintainability, and Phase 6 testing and production readiness. The final three implementation plans are below.

## Completed implementation

### Phase 1 — Security and data integrity

- `AppConstants.baseUrl` uses `API_BASE_URL`. The release const assertion rejects an absent define. Runtime validation requires a credential-free HTTPS release endpoint with a valid origin and optional API path. Query strings, fragments and invalid ports are rejected. Dart still accepts configured development HTTP, subject to platform transport rules.
- API and Community auth transport disable automatic redirects and use bounded request deadlines. Shared failure mapping avoids raw bodies and sensitive exception details in UI/log output. Structured account/OTP response fields needed by callers are retained.
- `MediaDownloadService` attaches a bearer only on the exact API scheme, host and effective port. It manually follows up to five validated redirects, rejects HTTPS downgrades and drops the token for external HTTPS hops. A redirect back to the API origin does not reattach it. Same-origin development HTTP remains supported where platform policy permits.
- `SessionCoordinator` and `SessionDataService` block admission during session close, drain active owned work, and check pending work before sign-out or switching accounts. Session generations and zone leases stop deferred callbacks from inheriting an already completed operation. Same-account sign-in can restore access for sync. Expiry clears credentials and retains local work.
- Pending-work checks cover farms, crops, deletions, analyses, disease images, staged profile fields/photos and failed in-memory Community uploads. Account-owned SQLite data, files, reminders and caches are cleared only after the applicable guard. Account-scoped Marketplace, product geo/geocode and weather data use `AccountCache`. Language and model preferences are device-scoped. Keep the existing product decision boundary around recovery or explicit discard.
- Profile edits stage an authoritative pending payload. Sync acknowledges only the fields actually sent and updates photo markers only for the matching path. Network operations stay outside the storage lock. Legacy photo markers still work, remove/upload are exclusive, and incoming profile refreshes preserve newer pending edits.
- Community retries use the same session-owned upload path as the initial action, suppress concurrent duplicate retries and retain the pending state on failure. Report and moderation endpoint payloads, status handling, routes and business rules were preserved.

### Phase 2 — Quick wins and reliability

- Missing or blank secure-storage values finish after one read. Real transient errors use backoff and retries. Session restore checks the access token before reading optional credentials on first launch. Reused email reads reduce repeated access without adding a stale credential cache.
- Community scopes results to the current feed generation, supersedes in-flight pagination with refresh, advances pages on success, deduplicates stable IDs and scopes asynchronous post and comment callbacks to their targets. Failed refresh keeps visible rows. Duplicate submissions are blocked and failed saves preserve draft values.
- Marketplace invalidates an old search immediately on input change, before debounce. Default browse is the only result written to its cache. The route can open offline. Shared error UI distinguishes initial failure, empty results, offline, and stale data, with retries that preserve usable rows where appropriate.
- Farm Store and Retail distinguish service failures from genuine empty inventories. Crop Care guards acreage and selection requests, and form, profile, camera, disease history, signup/OTP, AI Chat and subsidy callbacks check lifecycle after async work. Shared app-bar translation and its timer follow the owning widget lifecycle.
- Elevated buttons use white text on `#246332` within the existing palette. Search clear/filter and pending post actions gained accessible labels or status. The comprehensive text-scale and layout work is deferred to Phase 4.
- Mandatory update after successful sync preserves the database for migrations. An existing explicit, warned skip/discard path still exists. Keep the distinction between successful update and a user-confirmed discard.

### Phase 3 — Startup and performance

- Bootstrap runs essential SQLite setup, system UI and notification launch-payload retrieval concurrently. The startup gate schedules single-flight full notification initialization after the first frame. App appearance initialization is optional, English startup skips the Hive translation cache, and non-English paths open it as needed. The root theme dropped an unused language subscription.
- Splash runs remote config and cached auth restoration concurrently. The config decision still governs routing and mandatory update wins even while secure storage or notification work is pending. Offline config fallback remains intact. Reminder rescheduling happens after routing within the appropriate no-session or session-owned scope.
- Login stores the session and loads the essential profile needed for the role before entering the dashboard. Profile media and sync run afterward. Background profile fetch is a fallback if essential fetch failed, and `profileRefresh` lets the dashboard update when ready. Skip re-downloading a matching cached photo whose file exists. Preserve local edits during refresh. Farm Store status loads on demand and caches only verified status, with fallback handling.
- Catalog refresh is single-flight per session, with concurrent version lookups coalesced per token. Staleness-based bulk sync can reuse validated versions, while subsequent verification and later refreshes remain available. Concurrent crop sync callers share the active result. Write retries, HTTP pool policy and periodic sync cadence remain governed by the existing contracts.
- Reachability checks share the adapter and external probe and retain the 5-second freshness window. Revision checks ensure obsolete results cannot overwrite newer state. Keep the scope of coalesced work clear when touching periodic or session-owned sync.
- Farm relation reads batch three relation queries after the active farm query. Preserve ordering, pending flags and empty relations. `hasFarms` uses a limited existence query. Crop Care renders loaded snapshots for grouped crops, area and summary stats without recreating futures during rebuilds.
- Disease history starts row thumbnail work lazily, serializes queued requests, shares identical in-flight file downloads and updates the affected row. Marketplace, profile, Farm Store, Community avatars, disease history and dashboard header use bounded decode dimensions. Full originals remain available for inference, upload and detail workflows. Video progress avoids a broad Community screen rebuild.
- Marketplace default cache records anchor coordinates. Fresh location changes clear old displayed rows. Legacy cached listings without coordinates are ignored until a successful browse fills the cache. Continue checking account generation, default-browse ownership and exact location on cache reads and writes.
- When evicting an in-flight future from a map in `whenComplete`, use a void callback block. Returning the removed future can make a future await itself. Tests exercise concurrent requests and retry after failure.

### Modified file map

Paths in the table are relative to `App/lib/` unless prefixed with `App/`. The map describes current responsibilities and phase touchpoints. Some files contain earlier work as well.

| Files | Responsibilities and changes |
| --- | --- |
| `app/app.dart`, `app/bootstrap.dart`, `app/startup_gate.dart`, `views/shared/splash_screen.dart`, `views/shared/update_screen.dart` | Theme and text-scale boundary, concurrent required bootstrap, optional first-frame work and recovery, startup routing and mandatory update, keep database after successful update sync. |
| `core/utils/constants.dart`, `core/utils/routes.dart`, `core/utils/storage_helper.dart` | Endpoint build/runtime validation, Marketplace offline route, bounded secure storage reads. |
| `core/errors/app_failure.dart`, `models/api_response.dart`, `services/api_service.dart`, `services/app_config_service.dart` | Safe failure mapping, bounded requests and typed fields used by callers, config for update decisions. |
| `services/auth_service.dart`, `services/session_coordinator.dart`, `services/session_data_service.dart`, `services/pending_work_service.dart`, `services/account_cache.dart` | Session restoration and ownership, close and drain, pending-work checks and per-account cache cleanup. |
| `services/profile_edits.dart`, `services/media_download_service.dart`, `views/features/profile_screen.dart`, `views/components/profile_card.dart`, `views/features/delete_account.dart` | Staged profile edits, exact acknowledgments, authenticated media download, profile and account lifecycle actions. |
| `services/connectivity_service.dart`, `controllers/connectivity_controller.dart`, `services/boot_sync_service.dart`, `services/sync_service.dart`, `services/crop_care_sync_service.dart`, `services/notification_service.dart`, `controllers/language_controller.dart` | Shared reachability, owned sync and version coalescing, notification launch handling and delayed init, lazy translation cache. |
| `data/database/database_helper.dart`, `views/features/crop_care/crop_care_screen.dart`, `views/features/crop_care/add_edit_crop_screen.dart`, `views/features/crop_care/add_edit_farm_screen.dart` | Batched farm relations and existence queries, view snapshots, async acreage and form ownership. |
| `services/community_service.dart`, `controllers/post_upload_controller.dart`, `views/features/community/community_screen.dart`, `views/features/community/create_post_screen.dart`, `views/features/community/edit_post_screen.dart` | Safe and owned upload/retry, feed generations, stable IDs, pagination, draft retention and media rendering. |
| `services/market_place_services.dart`, `views/features/market_place/market_place_screen.dart`, `views/features/market_place/product_details_screen.dart`, `views/shared/load_error_notice.dart` | Search invalidation, bound default-browse cache, session-owned detail location, common offline/failure/retry feedback. |
| `services/farm_store_service.dart`, `views/features/farm_store/add_edit_farm_product_screen.dart`, `views/features/farm_store/farm_product_screen.dart`, `views/features/farm_store/setup_screen.dart` | On-demand shop status, inventory states, product editing and bounded image decoding. |
| `services/retail_service.dart`, `views/features/retail_management/add_edit_product_screen.dart`, `views/features/retail_management/add_edit_shop_screen.dart`, `views/features/retail_management/products_screen.dart`, `views/features/retail_management/shops_screen.dart` | Failure propagation, form submission guards, distinct inventory and shop list states. |
| `views/features/disease_detection/disease_detection_screen.dart`, `views/features/disease_detection/smart_camera_screen.dart`, `views/features/disease_detection/disease_history_screen.dart` | Camera and inference lifecycle, lazy thumbnail work and per-row progress. |
| `views/auth/login_screen.dart`, `views/auth/signup_screen.dart`, `views/auth/email_verify_screen.dart`, `views/auth/forgot_password_screen.dart` | Essential login flow, progressive dashboard entry, safer auth errors and mounted guards. |
| `views/features/dashboard_screen.dart`, `views/components/weather_card.dart`, `views/shared/custom_app_bar.dart`, `views/features/ai_chat/ai_chat_screen.dart`, `views/features/subsidy_screen.dart` | Dashboard reload after profile work, weather cache and header decode, translated app-bar lifecycle and async feature guards. |
| `services/report_service.dart`, `views/shared/report_content_dialog.dart`, `views/features/moderation/` | In-progress reporting and moderation sources present before phase work. Existing UI/service outcomes and permissions remain part of the working feature. |
| `App/assets/images/dashboard_bg.jpg`, `App/assets/images/logo.png`, `data/database/database_migrations.dart` | Pre-existing edits to branding assets and database migration code. No phase schema change. |
| `App/README.md`, `App/docs/android-release-checks.md`, `App/test/phase_one_security_test.dart`, `App/test/phase_two_reliability_test.dart`, `App/test/phase_three_performance_test.dart` | Setup and release instructions, and the three phase regression suites. |

### Invariants for future changes

- Keep required database setup, recovery, and mandatory update precedence ahead of authenticated entry. Optional work can run after the first frame or after login through the existing coordination. A dashboard role is obtained from the authenticated profile path.
- Never forward an API bearer across an untrusted origin, leak raw authenticated responses, or bypass server authorization. Keep release endpoint configuration explicit. Token refresh and transport failures must remain bounded and safe to show.
- Gate account transitions on pending work and active operations. Carry account/session identity through delayed work and cache writes. Guard exact profile acknowledgments, preserve locally dirty fields, and retain usable offline state on safe paths.
- Refresh owns the current query and page. Stale results, disposed screens and completed session generations cannot commit and cause UI or DB changes. Distinguish genuine empty results from failures. Retain drafts and previously valid content after transient failures.
- Keep in-flight request coalescing scoped by operation, session or token and release it on failure. Preserve safe later retry and freshness. Keep farm relation order and dirty markers, and preserve upload/inference originals when optimizing display.

### Phase 4 — UI/UX, accessibility, and responsive layout

- The Material 3 shell honors system text scaling and retains the existing bottom and side insets. The green palette uses quieter backgrounds and a dark green interaction/focus color. One background gradient replaces four blurred layers. Shared app bars use bounded titles and labeled Material icon actions. Retain the bounded toolbar title layout when adjusting AppBar sizing, since its child receives unbounded vertical constraints by default.
- The dashboard keeps the AGRHI image and bounded decode, with a compact header and native settings popup. Role-appropriate primary tools come first, followed by weather and profile, then additional tools. The existing harvest reminder entry is retained. Grid column count and card height adapt to text size and viewport width. Weather and harvest reminders distinguish progress, stale data and failed reads and offer independent retries.
- Community uses labeled tabs, accessible category chips and an icon action for creating a post. The feed uses a page-storage key, while its request generations and pagination logic remain in place. Upload status has progress semantics, more room for errors and a bounded local thumbnail decode.
- Marketplace exposes a persistent search label, horizontal selection chips, a scrollable distance filter, and a single result column when width or text scale requires it. Results retain a page-storage key, and the search header makes more room when the keyboard is open. Location, no results and failure are separate UI states. Existing default-browse cache and invalidation rules remain in place.
- The report sheet keeps the selected reason and optional description on failure, shows a safe inline error, and guards submission while the request is active. The submit/retry action stays visible while the form scrolls. Existing report route callers and reason values are used. The dashboard already has a My Reported Content entry. Member/admin presentation received retry and wrapping improvements. No new admin route or role change was needed.
- Crop Care, Farm Store and Retail have clearer tab, form and inventory states. Save buttons in inventory editing grow with their labels. Farm and crop forms dismiss the keyboard on scroll. Shared scrollable state notices give inventory, shops, Marketplace, Community and feedback history space for large text.
- Plant Doctor shows an actionable camera initialization failure with retry and a path back to choose a photo. Camera and image controls have accessible labels. History uses shared retry UI and keeps its lazy thumbnail queue and original images.
- Login/password reset/registration actions grow with text, and auth links use keyboard-focusable Material controls. Login has labeled visibility toggles and autofill hints. Email verification uses a single six-digit field supporting paste and platform autofill. Input longer than six digits is rejected before automatic verification. The existing request, attempts, timeout and resend rules remain. Profile copy differentiates local saves awaiting sync from active sync. Account deletion confirmation is scrollable. Help & Support, language selection and subsidy search received targeted layout and accessibility edits. Reminder scheduling policy is still a release verification item.

| Phase 4 files | Main responsibility |
| --- | --- |
| `app/app.dart`, `views/shared/custom_app_bar.dart`, `views/shared/load_error_notice.dart`, `views/shared/screen_state_notice.dart` | Theme, scalable app shell and toolbar, reusable failure and scrollable screen states. |
| `views/features/dashboard_screen.dart`, `views/components/feature_grid.dart`, `views/components/weather_card.dart`, `views/components/upcoming_notification_card.dart` | Dashboard order and actions, adaptive tiles, independent weather and reminder refresh states. |
| `views/features/community/community_screen.dart`, `views/features/community/uploading_post_banner.dart`, `views/features/market_place/market_place_screen.dart` | Accessible feed and search controls, viewport-aware results, upload status and scroll retention. |
| `views/shared/report_content_dialog.dart`, `views/features/moderation/my_reported_content_screen.dart`, `views/features/moderation/moderation_screen.dart` | Report draft and retry, member and moderator layout and failure UI. |
| `views/features/crop_care/{crop_care,add_edit_crop,add_edit_farm}_screen.dart`, `views/features/farm_store/{farm_product,add_edit_farm_product}_screen.dart`, `views/features/retail_management/{shops,products,add_edit_shop,add_edit_product}_screen.dart` | Crop and shop controls, keyboard handling, inventory states and save actions. |
| `views/features/disease_detection/{disease_detection,disease_history,smart_camera}_screen.dart` | Action labels, camera setup recovery and history error UI. |
| `views/auth/{login,signup,forgot_password,email_verify}_screen.dart`, `views/features/{profile,feedback,subsidy}_screen.dart`, `views/features/delete_account.dart`, `views/shared/language_switcher.dart` | Accessible auth and support controls, OTP input, profile sync messaging and scrollable deletion confirmation. |

Phase 4 kept its production edits in Flutter presentation files. Preserve the earlier HTTPS, account/session, SQLite, camera/inference and cache protections while changing these layouts. No device speedup is claimed for simpler paint or smaller upload-preview decodes.

### Phase 5 — Architecture and maintainability

The Phase 5 review covered the file inventory and local import/export graph of `App/lib/`, with targeted source inspection of startup, navigation, state, authentication, session ownership, transport, synchronization, storage, model inference, and the largest feature files. The existing Flutter, Material 3, MVC, Provider, ChangeNotifier and SQLite structure remains the foundation.

| Finding | Disposition |
| --- | --- |
| Immediate | Core route registration imported concrete views. Together with notification, connectivity, and boot-sync imports it formed a 40-file circular group. API transport and AuthService also directly imported each other, with refresh bypassing auth only through a flag. Routes now compose in the app layer and refresh calls a credential-independent HTTP transport directly. |
| Incremental | DatabaseHelper combined schema, local queries, authenticated HTTP and catalog refresh state. Schema and batched farm reads now have dedicated files and CatalogSyncService owns the remote orchestration and its coalescing state. Larger presentation files were split where a component or tab already had a distinct lifecycle. |
| Acceptable | Startup and recovery, retained Provider lifecycles, account leases, offline storage, cached request generations, named-route arguments and features' direct routes already have useful boundaries and regressions. Keep these entry points stable. |
| Future consideration | Larger composers, profile editing and crop synchronization still contain substantial feature logic. Further extraction needs tests around edits during sync, plugin lifecycles, and native/offline verification. Community/Marketplace moderation, localization, model library, AI Chat and potential IoT features can continue through the existing layers. Preserve inaccessible feature sources and current route coverage. |

**Graph comparison.** The same project-local import/export scan counted 113 Dart files and 497 edges before, and 125 files and 522 edges after. Circular groups fell from **3 to 0**, and files participating in cycles fell from **44 to 0**. The original groups were the 40-file route/view/connectivity/boot cluster, the API/Auth pair, and the inference worker/model pair. After separating route registration, the remaining Login/Forgot Password pair became visible and was removed by passing the existing login route factory into password reset. Crop Care tab `part` files are members of the same library and keep its private State keys. The counts describe source imports and exports within `App/lib/`.

```text
Before                                       After
app/app.dart                                 app/app.dart and app/navigation/
core/utils/routes.dart (views + names)       core/utils/routes.dart (names)
services/navigation_service.dart            app/navigation/navigation_service.dart
data/database/database_helper.dart           data/database/database_helper.dart
                                              + database_schema.dart
                                              + queries/farm_queries.dart
services/api_service.dart                    services/api_service.dart + api_transport.dart
services/sync_service.dart / database helper services/sync_service.dart + catalog_sync_service.dart
                                             + profile_sync_service.dart
services/ml/model_service.dart               services/ml/model_service.dart + model_runtime.dart
views/features/{community,crop_care,...}     same feature folders with focused view files
```

| Files created, moved or updated | Responsibility and preservation notes |
| --- | --- |
| `app/navigation/app_routes.dart` (new), `app/navigation/navigation_service.dart` (moved), `core/utils/routes.dart`, `app/app.dart` | Route builders depend on screens while shared identifiers are Dart-only. The navigation key and reset-stack behavior are shared across cold and warm notification entry. Dashboard still receives the original profile refresh future. |
| `services/notification_service.dart`, `services/boot_sync_service.dart`, `views/shared/splash_screen.dart`, `views/auth/{login,signup,forgot_password}_screen.dart` | Updated route call sites. Cold notification routing still follows mandatory update and cached auth checks. Warm notification behavior and password reset's original smooth return to a fresh login are retained. |
| `services/api_transport.dart` (new), `services/api_service.dart`, `services/auth_service.dart` | Shared configured URI, JSON/multipart send, response mapping, redirect refusal, deadlines covering the response body and HTTP client closure. Refresh stays on `/refreshtoken` with a ten-second deadline, existing reachability check and no bearer or recursive auth preflight. Validate successful login/refresh token payload shapes before credential writes. |
| `data/database/database_schema.dart` and `data/database/queries/farm_queries.dart` (new), `data/database/database_helper.dart` | Move initial DDL/seeds and batched farm reads into focused modules. DatabaseHelper still opens and upgrades the database and exposes the same farm methods. All 31 initial SQL statements match, schema version remains 3, and migrations, sorting, transactions, dirty flags and empty relations retain their existing behavior. Removed the unreferenced alternative analysis uploader. |
| `services/catalog_sync_service.dart` (new), `services/sync_service.dart`, `views/features/crop_care/add_edit_crop_screen.dart`, `views/features/crop_care/add_edit_farm_screen.dart` | One catalog service owns remote endpoints, typed version decoding, session-scoped bulk coalescing and per-token in-flight version reads. Keep cached options fallback, post-sync verification, table application order, and the existing local writes. Malformed version responses cannot partially apply. |
| `services/profile_sync_service.dart` (new), `services/sync_service.dart`, `views/auth/login_screen.dart`, `views/features/profile_screen.dart` | Centralizes pending profile delivery, refresh/install of stored profile data, sign-in photo caching and photo upload/removal lock ownership. Keep exact sent-payload/path acknowledgment, session lease and network outside the storage lock. Sign-in still reaches the dashboard before deferred photo/sync work. |
| `services/ml/model_runtime.dart` (new), `services/ml/model_service.dart`, `services/ml/inference_worker.dart` | Interpreter implementation now belongs to the runtime imported by the worker. Facade → worker → runtime is one-way. Worker commands, queueing, shutdown, original image handling and TFLite logic were carried over. |
| `views/features/community/community_post_card.dart`, `views/features/market_place/marketplace_product_card.dart`, `views/components/dashboard_hero_header.dart` (new), their three screen callers | Separate media and card presentation from feed/search ownership and dashboard composition. Shared active-video coordination, translated labels, bounds, callbacks, thumbnails and Phase 4 appearance were retained. |
| `views/features/crop_care/{crops_manager_tab,farms_manager_tab}.dart` (new), `crop_care_screen.dart`, `crop_history_screen.dart`, `controllers/connectivity_controller.dart` | Separate tab responsibilities within one feature library. Consolidate duplicate refresh and acreage conversions while preserving keep-alive, request generations and adapter/credential checks. Remove unused crop formatter, dashboard weather skeleton and connectivity completion flag. |
| `App/test/phase_five_architecture_test.dart` (new), `phase_three_performance_test.dart`, `phase_four_ui_test.dart` | New boundary regressions. Phase 3 and 4 tests follow the relocated catalog service and hero widget with their existing assertions. |

The largest affected files became easier to locate and review. Community fell from 2,345 to 1,456 lines, Crop Care shell from 2,031 to 196, DatabaseHelper from 2,291 to 1,484, SyncService from 932 to 666, Marketplace from 1,267 to 932, and dashboard from 1,269 to 1,089. ProfileScreen keeps edit-draft and camera/gallery UI ownership. Login keeps the order and mounted guards of its interactive sign-in flow.

`path` and `http_parser` use `any` constraints and are active direct dependencies. The lockfile resolves them to 1.9.1 and 4.1.2. They support SQLite paths, update cleanup and multipart content types, so package constraints and the lockfile were retained. Production HTTPS remains configured via `API_BASE_URL`. The existing analyzer exclusions for legacy deprecated APIs, unused elements, empty catches and other listed categories remain visible in `analysis_options.yaml`. An unused-field suppression was removed with its dead field. Keep configuration and dependency changes subject to their own verification.

## Performance evidence

| Measure | Before | After | Evidence and boundary |
| --- | --- | --- | --- |
| Farm relation queries | 451 SELECTs for 150 active farms | 4 SELECTs | Controlled fixture seeded 200 total farms with the app schema. Checked matching rows and relationships. One query for farms and three for relations. |
| Farm relation query time | Median 3.684 ms | Median 2.203 ms | Paired synthetic in-memory SQLite benchmark, 25 runs per implementation. Excludes Flutter channel overhead, file I/O and device contention. |
| Reachability contention | Separate check paths could each probe | Three concurrent callers share one adapter check and one Internet probe | Counted calls in a controlled test. |
| Catalog version contention | Concurrent callers could each check versions | Two concurrent calls share one version request. A later sync can request versions again. | Counted calls in a controlled test. |
| Disease thumbnail contention | Parallel callers could download the same file | Two concurrent requests share one attempt and a failure releases the key for retry. | Counted calls in a controlled test. |
| Typical login request path | Two catalog-version queries, redundant profile GET when the essential load succeeded, and shop status before dashboard | One catalog-version query on the normal path, no redundant profile GET after success, and shop status only when needed | Code-path comparison. Refresh/auth retries can change counts. No live timings. |
| Secure-storage absent key | Unnecessary retry waits of 100 ms and 200 ms | One read, without the programmed delays | Test confirms one read. Delay values come from the old retry path. |
| Flutter assets | 12 files, 4,060,100 bytes | Same | Raw asset bytes for the Flutter bundle. Material Icons totaled 1,645,184 bytes and the model 1,598,836 bytes. Dashboard JPEG and logo PNG measured 255,514 and 394,478 bytes respectively. |
| Elevated-button text | 2.28:1 white on `#14C38E` | 7.23:1 white on `#246332` | Calculated color contrast. Device accessibility checks remain open. |

An already-installed Android API 37 x86-64 emulator build reported native cold `TotalTime=4895 ms` and foreground task `WaitTime=73 ms` through `am start -W`. That older package used 4 KB pages. No Phase 3 APK was installed for this comparison, and those measurements describe Android activity launch rather than Flutter first frame or usable interaction. Startup and login ordering, smaller decodes and narrower rebuilds were verified in code or tests. Device latency, frame, memory, battery and byte savings still need comparable profiles. Many thumbnails still download the full source on demand, so reduced decode size alone does not demonstrate lower network transfer.

A historical Android AAB measured 133,468,960 bytes, including roughly 57,958,094 ZIP-compressed bytes of native libraries across ABIs. These are archive measurements from an earlier artifact that includes bundle metadata and symbols. Current download, install and per-ABI size remain to be measured.

## Verification through Phase 3 and all 47 passing tests

The original audit passed analysis, 19 Flutter tests, and debug Flutter bundle compilation for Android arm64. Phase 1 passed 30 Flutter tests and release Flutter bundle compilation with a placeholder endpoint. Missing `API_BASE_URL` failed release compilation as expected. Phase 2 passed 39 tests, clean analysis, release Flutter bundle compilation and diff checks.

The final Phase 3 run reported clean `flutter analyze --no-pub`, **47 passing** with `flutter test --no-pub`, a successful arm64 Flutter release bundle and a clean `git diff --check`. The 47 comprise 19 original, 11 Phase 1, 9 Phase 2, and 8 Phase 3 tests. Seven Phase 3 tests live in the performance suite, and the location-cache test lives in the Phase 2 suite. The commands below reproduce the Flutter checks from `App/` where the toolchain and resolved dependencies are already available.

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build bundle --release --no-pub --target-platform android-arm64 --dart-define=API_BASE_URL=https://api.example.invalid/api
git diff --check
```

The placeholder checks release compilation only. Do not ship it. Windows Flutter wrapper cache and telemetry writes required a temporary writable SDK overlay using cached artifacts during verification. If that happens again, use a writable temporary tool/cache location and preserve the dependency versions. In Phase 1 the native Gradle debug assembly was blocked during initialization with `The settings are not yet available for build`. The Flutter bundle check builds Dart and Flutter assets. A signed Android App Bundle and native device verification are separate steps.

Seven Android native checker unit tests passed previously. The earlier signed `1.1.1+9` artifact passed signature checks and all 18 arm64/x86-64 ELF LOAD/RELRO checks. Its generated universal APK passed the ELF checks and `zipalign`, and bundletool reported `PAGE_ALIGNMENT_16K`. It launched on a 4 KB emulator to the update screen. These results apply to that artifact. [Android release checks](android-release-checks.md)

### Baseline tests — 19

**[error_recovery_test.dart](../test/error_recovery_test.dart) — 5**

1. critical startup failure hides details and retries without entering app
2. startup rebuilds do not repeat in-flight initialization
3. build failure recovers only after explicit user retry
4. optional sync and async failures are consumed without a user error
5. safe messages never include exception or server response bodies

**[login_phone_paste_test.dart](../test/login_phone_paste_test.dart) — 1**

1. login accepts a clipboard paste through the actual phone field

**[model_manager_recovery_test.dart](../test/model_manager_recovery_test.dart) — 5**

1. loading failure clears spinner and allows a successful retry
2. concurrent refreshes share one scan
3. cancelled download clears state and can be started again
4. failed user action remains an error and releases its download lock
5. in-flight loading does not notify after disposal

**[phone_number_input_test.dart](../test/phone_number_input_test.dart) — 2**

1. pasted phone number removes whitespace and invisible formatting
2. invalid content and length are still rejected

**[validators_test.dart](../test/validators_test.dart) — 6**

1. names support local languages and common punctuation
2. email accepts clipboard boundaries but rejects malformed addresses
3. postal codes and reset phones require digits after cleanup
4. password confirmation compares exact values
5. addresses reject invisible or short content
6. numeric pastes cannot silently truncate malformed values

### Phase 1 suite — 11

**phase_one_security_test.dart**

1. production requires an explicit, credential-free HTTPS endpoint
2. stays on the exact API origin until a cross-origin redirect
3. public HTTPS media at another port is fetched without credentials
4. rejects unsafe redirect destinations without sending a request
5. pending work blocks sign-out and switching but allows same-account sign-in
6. account switch waits for active work and clears caches before storing new tokens
7. token expiry preserves the local profile and pending updates
8. deferred work cannot reuse a completed operation during close
9. an older data response cannot clear newer or unsent fields
10. a legacy pending photo and its replacement use separate acknowledgments
11. a Community retry runs once and is drained before sign-out

### Phase 2 suite — 10, including one added in Phase 3

**phase_two_reliability_test.dart**

1. session restoration uses stored tokens and recognizes a first launch
2. missing and empty secure-storage values return after one read
3. transient secure-storage failures retry with backoff
4. Community ignores a superseded category and a result after disposal
5. Community refresh supersedes an in-flight page and preserves rows on failure
6. Community retries the failed page and deduplicates its rows
7. Marketplace invalidates an old response before search debounce ends
8. Marketplace removes cached listings when the location changes
9. Farm Store distinguishes offline, stale, and genuine empty inventory
10. repeated edit submissions send once and a failed save keeps the draft

### Phase 3 suite — 7

**phase_three_performance_test.dart**

1. optional startup work is scheduled after the first app frame
2. mandatory update wins while secure session restoration is outstanding
3. login opens the dashboard with its role before media and sync complete
4. three concurrent reachability checks share one adapter and Internet probe
5. farm relation reads execute four queries and preserve flags and empty relations
6. concurrent thumbnail downloads share one request and release the key on failure
7. concurrent catalog syncs send one version request and the next sync can refresh

## Phase 4 verification

Flutter 3.47.1 and Dart 3.13.1 passed `flutter analyze --no-pub` without diagnostics. The full Flutter suite passed **52 tests**, including all 47 from Phases 1–3 and five new narrow-viewport tests at 2× text size. The arm64 Flutter release bundle compiled using the same placeholder HTTPS define documented above. Analysis, tests and bundle compilation used a temporary writable SDK overlay with the existing cached packages. Production endpoint or signing material was unnecessary for those checks.

**phase_four_ui_test.dart — 5**

1. dashboard tools and settings fit at twice the system text size
2. login stays scrollable with large text and a visible keyboard
3. email code accepts all six digits and rejects a longer paste
4. report keeps the selected reason and draft after a failure
5. Marketplace filters remain usable with large text on a narrow screen

The regression tests used controlled fixtures for keyboard insets, report failure, Marketplace query updates and OTP paste. Live screen readers, platform autofill prompts, localized fonts and long translated strings across the route matrix still require device coverage.

The installed Android API 37 emulator package provided a pre-Phase 4 dashboard reference. Rendered Flutter fixtures with Roboto and Material icons verified the dashboard header and tools at 390×844 and standard text, and the dashboard tools and report sheet at 320×680 and 2× text. The one-column tool rows keep labels like Marketplace readable at that size.

Offline native `assembleDebug` stopped during Gradle initialization with `The settings are not yet available for build`. The daemon also logged a file-contention handler failure. Current native APK installation, authenticated staging flows and signed release checks remain open.

## Phase 5 verification

Flutter 3.47.1 and Dart 3.13.1 passed `flutter analyze --no-pub` without diagnostics. The Flutter suite passed **59 tests**. The 52 earlier tests and their assertions are retained. The two existing test files touched by Phase 5 reference the relocated catalog service and dashboard header. The arm64 Flutter release bundle compiled with the placeholder HTTPS define in the commands above. The checks used a writable temporary Flutter SDK overlay and existing resolved packages. Git diff validation passed. Current native APK, signed AAB and iOS device checks remain open for Phase 6.

**phase_five_architecture_test.dart — 7**

1. route registration passes dashboard profile work through unchanged
2. notification navigation preserves the warm and cold stacks
3. credential refresh uses one non-recursive request without a bearer
4. malformed credential refresh leaves both stored tokens intact
5. catalog version parsing rejects malformed snapshots and allows retry
6. existing schema upgrades add the index and preserve an existing column
7. model facade can reopen the inference worker after closing it

A second in-memory SQLite run executed the extracted SQL against 200 seeded farms with 150 active rows. Both implementations used four SELECTs and returned equivalent ordered rows, relations and dirty flags. Across 50 paired runs per implementation, medians were 1.789 ms before and 1.746 ms after. The SQL statements were identical, so treat the small timing difference as run variation. This excludes Flutter channels, plugin behavior and database file I/O. The pre-existing regression still checks four calls through DatabaseHelper, and the catalog and login tests still verify request counts.

The new migration test exercises statement selection through a recording database. Device upgrades from preserved database files are a Phase 6 check. The worker test covers isolate start, stop and restart without a loaded gate model. Native model inference still needs an installed build.

## Remaining issues and verification limits

| Open area | Risk and follow-through |
| --- | --- |
| Current native release and 16 KB runtime | Build and inspect the production-signed artifact and verify Play-generated splits. Local x86_64 16 KB tests cover profile startup, synthetic sqflite migrations and the bundled plant gate. Physical ARM64 and the broader device matrix remain open. iOS release and signing need macOS with Xcode. |
| Installed app behavior | Rehearse authenticated flows, server role enforcement and account switching against authorized staging. Include it in release verification because the previous emulator run stopped at mandatory update. |
| Data survival | Test upgrade from older schemas, account expiry, queued offline changes, process death and server failures. Review how users recover permanently failing pending work. An existing warned update skip/discard path needs a product decision before semantic changes. |
| Accessibility and responsive layout | The root clamp is gone. Verify system nonlinear text scaling, TalkBack and VoiceOver, focus order, keyboard, navigation insets, localized long strings, and less common routes on devices. |
| Reminders and permissions | Verify schedule semantics and the Asia/Kolkata assumption, permission denied and later granted, notification tap from a terminated process, and account-owned rescheduling. |
| Performance | Compare the changed build with a reproducible baseline for cold/warm startup, first frame, first usable interaction, login, scrolling, memory and image traffic. Profile on low-end Android and a constrained network. Inspect connection reuse, polling, map tile traffic and dashboard blur only with evidence of impact. |
| Source and dependency debt | Monitor import direction as new modules are added. Composer, profile edit UI and crop-sync service still have larger workflows. Reassess analyzer exclusions and dependency constraints with targeted compatibility evidence. |
| Crop Care refresh ownership | The shell's existing extra sync trigger reads the legacy `accesstoken` key. The tab refresh paths use `access_token`. Phase 5 consolidated the duplicate shell code and preserved the predicate. Verify overlap, request counts and offline behavior before changing which paths initiate sync. |
| Product decisions | Verify backend password policy before changing the client rule. Confirm scope for dark theme, AI Chat and moderation navigation, and any IoT workflow. Preserve in-progress report and moderation behavior. |

## Phase 4 plan — completed UI/UX scope and follow-through

1. Read the design guide and build a route and state matrix from the current worktree. Capture representative baseline screens with test data. Review narrow and typical widths, small and large text, localized strings, keyboard, gesture and three-button navigation, permissions, offline and slow-network states. Use the repository's light Material 3 theme and AGRHI palette. [UI-UX.md](../../UI-UX.md)
2. Improve shared controls first. Reuse tokens for type, spacing, surfaces and feedback. Check accessible names, focus order, touch targets around 48 dp, contrast, disabled/busy feedback and dialog reading order. Use `LoadErrorNotice` and existing feedback/error components. Replace the root text-scale clamp in tested layout slices with wrapping, flexible sizing, scrollable forms and sensible truncation for secondary labels. Keep native edge-to-edge behavior and avoid unnecessary blur or motion.
3. Improve dashboard and navigation. Give current farm tasks and relevant status priority, then weather and reminders with independent loading, stale and retry states. Keep profile media and sync progressive. Check the menu, safe areas, dismiss/back behavior, long labels and small screens.
4. Improve Community, Marketplace, reporting and moderation. Keep scroll position and drafts when feasible, and make filters, search, upload progress, report actions and retry behavior clear. Use the existing permissions and endpoints. Verify member and admin states, asynchronous filters and offline default browse. Revalidate current report and moderation entry points before considering any new route.
5. Improve Crop Care, Farm Store, Retail and Plant Doctor. Clarify selection and status in dense farm forms, distinguish stale stock from an empty store, and keep saves visible when the keyboard is open. Verify crop area changes and inventory. For Plant Doctor check permission recovery, camera control labels, progress/cancel, model download failure, history and full-image viewing. Preserve original inference and upload images.
6. Improve auth, profile and support flows. Verify OTP autofill, paste/resend, keyboard insets, inline errors, retained inputs and guarded submit states. Show locally queued profile changes distinctly from confirmed state. Review account deletion confirmation, Help & Support, feedback, About, subsidies, settings and language entry. Verify reminder permission timing and schedule semantics before altering either.
7. Verify touched flows online and offline with normal and large system scaling, translations, keyboard and screen-reader interactions. Run analysis, tests and diff validation. Add focused regression tests where behavior changes. Report results by flow and keep device-only checks open where equipment is unavailable. Stop for Phase 5 approval.

## Phase 5 plan — completed architecture scope and follow-through

1. Recheck the current import graph and line counts before extraction. The original audit found cycles around routes/views/connectivity, auth/API and model worker/model modules. Community and DatabaseHelper exceeded 2.2k lines and Crop Care exceeded 2k at the audit baseline. Prioritize changes by caller impact and regression coverage.
2. Move route composition from `core/utils/routes.dart` into `app/navigation/` in a narrow slice. Place shared route identifiers in a neutral module if needed. Keep route names, role and connectivity gates, argument shapes and back-stack semantics. Route composition may depend on views. Services and controllers should avoid imports of concrete screens. Verify named routes, offline Marketplace, update, startup recovery and signed-in/out restoration.
3. Separate auth, transport and session responsibilities. Use a narrow credential or refresh interface for authenticated transport and preserve a path for token refresh that cannot recurse through authenticated requests. Move workflow ownership out of large UI callbacks by reusing existing services and controllers. Verify exact-origin bearer behavior, single-flight refresh, session close, pending-work guards, API deadlines and safe errors after each change.
4. Separate local query responsibilities from remote orchestration. Give coherent SQLite query groups a home under `data/database/queries/` while preserving the current DatabaseHelper entry points where useful. Keep migrations, schemas, row ordering, empty relations and dirty flags stable. Use typed conversions for remote and persisted data that accept supported older rows and payloads. Re-run the four-query relation test, upgrade fixtures and pending-sync checks.
5. Extract responsibility boundaries from Community, Crop Care and Profile. Start with independently testable concerns such as feed/request ownership, form state, query snapshots, or media presentation. Resolve the ML worker/model cycle through shared message or data types only if the current imports warrant it. Preserve isolate lifecycle, model validation and cancellation. Remove code only when references and runtime registration are verified.
6. Recheck the import graph, targeted feature tests and all existing regressions after each small slice. Keep compatible call sites, review diff churn and report which cycles were removed. Stop for Phase 6 approval.

The suggested structure extends the existing layout only where an extraction is justified.

```text
App/lib/
  app/
    navigation/       route composition, route arguments, and guards
  controllers/        existing Provider and ChangeNotifier workflows
  core/               shared errors, transport-independent types, and utilities
  data/database/
    queries/          cohesive SQLite query groups where extraction helps
  models/             typed persisted, domain, and API data
  services/           authenticated requests, session and sync orchestration
  views/
    features/         screens and feature-local presentation
    shared/           shared Material components and recovery states
```

## Phase 6 results — Testing and production readiness

- Baseline 59 and final 63 Flutter tests passed. Phase 6 added warm notification checks for signed-out and offline-authenticated sessions, mandatory-update stack preservation, and a delayed auth result during account switch. A transport regression verifies the deadline includes the response body and closes the client. Phase 6 tests
- Warm notification routing validates the cached session and generation before opening private routes. An active required update keeps ownership of navigation. Cold startup and session restoration continue through the original Splash flow. Android manifest merging revealed a legacy TensorFlow Lite dependency implied phone-state permission. The app now explicitly removes it. No API or database schema changed.
- Static analysis and touched-file formatting passed. Final import scan found zero cycles across 125 files and 526 local import/export edges. Seven Android checker unit tests passed. Flutter arm64 release bundle compiled with a placeholder HTTPS endpoint and the missing-define build failed at the expected assertion.
- Fresh SQLite DDL and seeded v1/v2 to v3 SQL fixtures preserved ordered records, relation links and dirty markers. Tested rollback on injected transaction failure, retry and reopen. Current 150-active-farm fixture still uses four SELECTs at a SQL-only median of 0.668 ms in 50 runs. The fixture differs from prior timings.
- The earlier Gradle settings exception followed a closed local file-lock contention handler. Native debug passed on the normal Windows Gradle host without a repository configuration change. Separate offline profile and release tasks stopped at missing pinned Flutter engine Maven artifacts. The production signing configuration was present and ignored by Git. Exact production signing, current AAB/16 KB package inspection, and profile runtime checks remain open.
- The isolated current debug APK passed signature, ZIP alignment and 15 ELF checks, and its merged manifest excluded phone-state permission. Login remained usable after notification denial, with standard and 2× text and an open keyboard on the existing 4 KB Android emulator. A separate native probe passed both v1→v3 and v2→v3 sqflite fixture upgrades and executed the bundled TFLite plant gate. Five QA launches gave COLD / HOT activity medians of 3,427 / 360 ms. These are debug emulator observations with a placeholder endpoint. [Final audit](FINAL_AUDIT_REPORT.md)
- Staging still needs approved accounts and endpoints, crop-specific inference on supported hardware, assisted accessibility tests, upgrades from historical app installs and physical lifecycle coverage. iOS review was at source level on Windows. The Play UGC and data deletion gates require product and release-owner follow-through. [Release checklist](RELEASE_CHECKLIST.md)

### Phase 6 verification plan and release handoff

1. Capture app source revision or worktree state, build number, SDK versions, platform, authorized backend environment and test fixtures. Run Flutter analysis and the full suite, currently 63 tests, along with diff checks, formatting checks and the Android checker unit tests. Recheck local import cycles and add focused coverage for gaps in release-critical flows.
2. Build the exact signed Android App Bundle using the approved production HTTPS define and signing configuration. Keep signing data and service configuration out of logs and Git. Check signature, use `python tool/check_android_native.py` against the AAB and generated APKs, inspect bundletool configuration for `PAGE_ALIGNMENT_16K`, and run `zipalign -c -P 16 4` on a generated APK. Record the artifact version and results. [Android release checks](android-release-checks.md)
3. Install on minimum-supported and recent Android versions and a real 16 KB device or emulator confirmed by `adb shell getconf PAGE_SIZE` returning `16384`. Verify startup, edge-to-edge, camera/storage permission changes, model download/inference, translation and image/video operations. Build and run on iOS using authorized macOS/Xcode and signing, including secure storage and notification behavior. Record skipped hardware and the reason.
4. Verify staged online and offline flows with two test accounts. Exercise signup/OTP/reset, role-gated login, timeouts, refresh-token expiry, mandatory update, pending farms/crops/analyses/profile photos, Community upload retry and reporting, Marketplace cache by account and location, Farm Store inventory, moderation status and permissions, reminders, and account deletion with approved test data. Test notifications in foreground, background and from a terminated process, including model-library route stacks. Rehearse interrupted sync, retry, app resume and SQLite upgrades with saved data from supported old schemas. Exercise delayed responses during account transition and verify Server and Web compatibility for shared features.
5. Measure comparable profile builds using matched devices, SDKs, datasets, backend scenarios and network conditions. Record cold and warm startup, first frame and first usable interaction separately, login to dashboard, request counts and timings, SQLite timings, slow-network recovery, scroll frame times, image memory, background sync and archive/download size by ABI. Document sample counts and variance so differences can be interpreted. Use the synthetic farm benchmark as supporting evidence and identify device results separately.
6. Review configuration, diff, security and data invariants, and clearly label historical, current, simulated and device results. Record unresolved release risks and hand back a release candidate or a specific blocker. Obtain explicit authorization before upload, distribution, deployment or publication.

## Final Android release-preparation follow-up

- The approved normal-host Gradle resolution cached all eight profile/release Flutter 3.47.1 engine binaries at revision `5d531788691ec3404cac0cee66ead4007b177363`. Keep the SDKs, Gradle 9.1.0, AGP 9.0.1, Kotlin 2.3.20 and lockfiles pinned. The local native QA builds used a placeholder HTTPS endpoint and disposable signing where required. The production build still needs approved HTTPS configuration and the verified Play upload key.
- With the verified scratch inputs restored, an offline Gradle retry built the profile APK, release APK and release AAB. The standalone release APK and AAB matched the disposable QA certificate. The AAB validated with `PAGE_ALIGNMENT_16K`. The release APK, AAB and locally signed bundle-derived universal APK passed all 18 of their 64-bit ELF checks each. Both release APKs passed 16 KB ZIP alignment. The release artifacts have target API 36, min API 24 and no phone-state permission. [Hashes and permissions](FINAL_AUDIT_REPORT.md#local-release-apk-and-aab)
- On the temporary x86_64 API 37 emulator, `getconf PAGE_SIZE` returned `16384`. A guest `surfaceflinger` crash caused Android services to restart, including after a snapshot-free cold boot. Three-button navigation permitted the profile, standalone release and bundle-derived APKs to render Sign In. A native debug probe passed both synthetic sqflite upgrades to v3 and the bundled TFLite plant gate. Broader runtime and ARM64 coverage remain open.
- The public deletion form and privacy policy both rendered with HTTP 200 in a browser. The Web form posts to `/api/users/delete-account-request`. The mobile flow uses `/account-deletion/*` for OTP and requests. The checked-in Server does not include matching self-service routes. Establish the deployed routing and verify fulfillment on staging. Dedicated user reporting, user blocking, terms enforcement, moderation operations and Play Console declarations remain release gates.
- The interrupted pass completed all 63 Flutter and seven Android checker tests, analysis, full Dart formatting, a zero-cycle scan and diff validation. It also rebuilt the isolated debug APK, verified its signature and 16 KB ZIP alignment, and passed 15 ELF checks. The resumed verification reused these results and limited repository edits to the three release documents.
- Hold production release until the production-signed artifact, authorized authenticated staging matrix and policy gaps are resolved. Use isolated QA devices and a disposable staging deletion identity. Exact artifact evidence, known limitations and the next checks are recorded in the audit and checklist. [Final audit](FINAL_AUDIT_REPORT.md#final-android-release-preparation-follow-up) · [Release checklist](RELEASE_CHECKLIST.md)

## User reporting and blocking

- Added mutual backend blocking across Community and Marketplace with independent ownership of each direction. Flutter gained report/block actions, block management and private notices. The Web moderation dashboard gained a confidential account-report queue and reversible, audited actions. Existing content thresholds use their original paths.
- Apply migration 003 before deploying the dependent server to an approved staging environment. Verify rollback ordering, retention scheduling, moderation roles, terms enforcement and two-device cache behavior. The signed Android artifact hashes above predate this change. Build and verify a new candidate in a separate release run. [Implementation and retention](PLAY_STORE_COMPLIANCE_REPORT.md)
- Local verification passed 65 Flutter tests, static analysis, formatting, five PostgreSQL/backend integration tests, the Web production build and seven Android checker tests. Migration and rollback used synthetic data in a separate PostgreSQL 17 cluster. [Verification details](PLAY_STORE_COMPLIANCE_REPORT.md#verification-results)

## Account deletion proposal

- Recorded the current Flutter, Web and admin paths and mapped account data and cleanup dependencies from the checked-in source. The app’s current 30-day copy has no backed cancellation service in this repository.
- The next implementation needs approval for timing, shared Community records, audit retention and the ownerless AI cache. Confirm the catalog and storage topology, then build the shared verification and fulfillment service and migration 004 in isolation. Preserve pending-work protection, account generation guards and existing moderation. [Proposal and acceptance matrix](ACCOUNT_DELETION_PROPOSAL.md)

## Account deletion implementation

- Implemented a shared verified queue with pending-work checks, account fencing at claim, queued cancellation, reference-aware media retry, Community placeholder preservation and administrator initiation through the same service. Migration 004 and rollback are in source. Configure production only after schema/storage review, retention validation, legacy AI-cache remediation approval and staged fulfillment. [Implementation and limits](ACCOUNT_DELETION_PROPOSAL.md#implementation-record)
- Local verification passed 67 Flutter tests, nine backend tests across the existing moderation and new deletion suites, seven Android checker tests, Flutter analysis, formatting and the Web production build. Migration/rollback, media retries and state transitions were exercised with synthetic data. [Verification](ACCOUNT_DELETION_PROPOSAL.md#isolated-verification)

## Server-side publishing terms

- Migration 005 records explicit, versioned acceptance with a database timestamp and account FK. The API uses it for Community, Farm Store and retail writes and associated uploads when an approved version is configured. Account and moderation access, listing deactivation and private farm/crop sync stay available under their existing permissions. Flutter and Web can resume an interrupted foreground write after assent. Community keeps the existing background queue and retry path. [Implementation and verification](TERMS_ENFORCEMENT.md)
- Obtain approval of the exact text and versioned public documents before staging or production activation. Verify deployed grants, all publishers and one installed Android candidate. The production deletion worker stays disabled pending separate AI-cache, retention and infrastructure approval. [Draft legal wording](UGC_POLICY_DRAFT.md) · [AI cache remediation proposal](AI_CACHE_PRIVACY_PROPOSAL.md)

## AI cache privacy and retention

- Chat now skips the legacy semantic cache and embedding service. A reviewed FAQ in a new conversation can use the opt-in exact-match cache from migration 006. Personalized requests use Groq and retain owner-scoped history. The deletion fence rejects late writes. [AI cache handover](AI_CACHE_PRIVACY_PROPOSAL.md)
- PostgreSQL maintenance can expire reviewed FAQ entries and prune account moderation history once retention is approved. Preserve the existing 180-day display window pending approval. Keep runtime schedules off and the deletion worker disabled. [Retention matrix and decisions](DATA_RETENTION_POLICY.md)
- Verified 71 Flutter, 22 backend, seven Android checker and four Web tests, plus Flutter analysis, Dart formatting, the Web production build and Git diff checks. Migration and rollback used synthetic PostgreSQL. No production calls or legacy retirement were performed. [Verification and measurements](AI_CACHE_PRIVACY_PROPOSAL.md#verification-and-decisions)

## Legal and Google Play readiness

- Prepared Privacy Policy, versioned Terms/Guidelines, aligned deletion disclosures and initial public FAQ answers for review. The provider inventory records actual source integrations, uncertain deployments and conditional SDK data. [Privacy draft](PRIVACY_POLICY_DRAFT.md) · [Terms and guidelines](UGC_POLICY_DRAFT.md) · [Provider inventory](THIRD_PARTY_DATA_INVENTORY.md)
- Prepared the current Play Data safety and Console worksheet and a deployment, retirement and restore runbook. The archived QA manifest retains implied legacy read storage. Reconfirm the exact candidate and deployed settings. [Data safety](GOOGLE_PLAY_DATA_SAFETY.md) · [Console](GOOGLE_PLAY_CONSOLE_CHECKLIST.md) · [Deployment plan](PRODUCTION_DEPLOYMENT_PLAN.md)
- Local verification passed 71 Flutter, 22 backend, seven Android checker and four Web tests. Flutter analysis, formatting, the Web production build and browser checks passed. The local public pages and an isolated draft preview were checked at 390 and 1280 pixels. The deletion form was rendered without submission. No application, schema, runtime configuration, or Play Console changes were made in this review.

## Phase R3 dependency security

R3 updated six direct npm declarations across Server and Web and targeted compatible transitive patches. A clean Web install exposed an incompatible TypeScript peer, now aligned with the working CRA 4.9.5 peer resolution. Flutter, Android and iOS application dependency inputs remain unchanged. The local cutover test confirmed owner recovery after rejected refresh, and Server guards rejected legacy and revoked credentials on background sync. Continue from the remaining production, native and advisory gates after approval. [R3 evidence](SECURITY_REMEDIATION_R3.md) · [Inventory](DEPENDENCY_SECURITY_INVENTORY.md)

## Phase R4 security and data integrity

Read the [R4 report](SECURITY_REMEDIATION_R4.md) and [remaining findings](REMAINING_AUDIT_FINDINGS.md) before continuing. Set `REACT_APP_API_ORIGIN` to the approved HTTPS origin for Web production builds, with no path or credentials. Preserve the existing Flutter `API_BASE_URL` requirement and redirect safeguards for trusted credential and model paths. Keep the same-account offline recovery, farm/crop transaction, versioned local acknowledgement, image retirement and R1–R3 controls. Native and staging verification and R5 implementation require approval.

## Phase R5 runtime verification

Continue from the [R5 report](SECURITY_REMEDIATION_R5.md), [runtime measurements](RUNTIME_PERFORMANCE_REPORT.md), [accessibility checks](ACCESSIBILITY_VERIFICATION_REPORT.md), and [device evidence](DEVICE_COMPATIBILITY_REPORT.md). The only application change is the verified Web sign-in keyboard fix. Preserve R1–R4 protections and the existing offline behavior, tools and dependency locks. R6 and any shared-stage verification require approval.

## Phase R6 independent verification

The approved R6 review covered all 17 findings. Read the [final audit](FINAL_AUDIT_REPORT.md#phase-r6-independent-release-audit), [current dispositions](REMAINING_AUDIT_FINDINGS.md#phase-r6-independent-reassessment), and [release gates](RELEASE_CHECKLIST.md#phase-r6-gates). Preserve the Community single-player preview lifecycle, secure credential backup exclusions, absence of legacy storage permissions, and compatible Dart constraints. Keep the production hold in force. Continue physical/staged verification only with the approvals and environment described in the [staging plan](STAGING_VERIFICATION_PLAN.md).
