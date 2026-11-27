# AGRHI Phase R5 runtime performance

Local evidence collected on 27 November 2026. The original 5.80/10 and independent 6.25/10 scores remain historical. No new score or performance improvement is inferred. Build, device and test boundaries are in the [device report](DEVICE_COMPATIBILITY_REPORT.md) and [R5 report](SECURITY_REMEDIATION_R5.md).

## Host SQLite workload

The benchmark ran CPython with SQLite 3.40.1 on the Windows verification host. It extracted the three relation queries from the current `FarmQueries.getAllWithRelations` and used an equivalent farm selection. Each synthetic farm had one soil, irrigation and water relationship. The relationship tables had synthetic covering indexes. Ten warm-ups preceded 100 serial measured iterations per size. The measurement includes SQL execution and Python row materialization. Peak Python allocations were sampled separately with tracemalloc. These timings do not include Flutter, device disk I/O, plugin overhead, or App database indexes and schema at production cardinalities. Other QA processes were active on the host.

| Active / total farms | Queries per run | Returned rows across the four queries | Min ms | Median ms | P95 ms | Max ms | Python peak |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 15 / 20 | 4 | 15 × 4 | 0.154 | 0.163 | 0.208 | 1.411 | 7,472 B |
| 150 / 200 | 4 | 150 × 4 | 1.191 | 1.646 | 9.638 | 15.456 | 86,374 B |
| 1,500 / 2,000 | 4 | 1,500 × 4 | 14.780 | 28.927 | 94.593 | 108.423 | 1,166,954 B |

The plans scan the farm list, sort by creation time, and search the relation indexes by farm and the master indexes by key. The App regression test checks the four statements, flags, empty relations and ordering. PostgreSQL fixtures exercise farm rollback, repeat inserts, crop ownership, moderation, blocking, deletion and Terms. Queue/database latency at production cardinality and on-device SQLite display timings remain unmeasured. [Farm queries](../lib/data/database/queries/farm_queries.dart) · Flutter performance tests · Server integrity tests

## Actual API timing on local PostgreSQL

The real Server login, private profile and refresh routes ran over loopback HTTP against a disposable PostgreSQL 17 database and synthetic credentials. Each route had three warm-ups and 24 serial successful requests. Host monotonic elapsed time covers fetch dispatch through JSON response. It includes loopback, Express, the route's PostgreSQL queries and bcrypt when checking the password. It excludes TLS and on-device work. It is not a measured breakdown of bcrypt versus queries.

| Operation | Runs | Min ms | Median ms | P95 ms | Max ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Login | 24 | 72.157 | 83.154 | 146.234 | 161.302 |
| Private profile | 24 | 5.988 | 6.849 | 7.294 | 7.542 |
| Refresh | 24 | 7.624 | 8.359 | 13.605 | 48.530 |

The local HTTPS Web smoke used a synthetic response fixture and measured 88.5 ms from the automation click to dashboard navigation and a visible main element on the final build. That single observation is a route/form smoke result, with no production dashboard timing or measured improvement. The fixture recorded one login, one retail list, two moderation reads on two separate visits and one expired refresh. The local regression suite separately verifies shared refresh and catalog requests. It does not establish request rates during app usage.

## Reproducing and extending measurements

- The local QA scratch directory is `$env:TEMP/agrhi-r5-1795768729835`. The sanitized SQLite and browser results are `sqlite-farms.json` and `web-runtime.json`. The temporary Server timing test is `Server/test/runtimeTiming.fixture.test.js`. Run it only after creating a new `agrhi_fixture_*` database on the disposable loopback cluster, with the existing secure fixture environment. Production databases and credentials are outside this procedure.
- Use `flutter test --no-pub --dart-define=API_BASE_URL=https://api.agrhi-r5.example.invalid/api` for startup ordering, pagination, cached Marketplace boundaries, model recovery and concurrent catalog tests.
- Profile authenticated dashboard, long lists, image/video decoding, memory growth, rebuilds and network retries only with an approved test service and current device artifacts. Use controlled loss and slow-network runs with synthetic data. Separate first-launch SQLite, secure storage, translations and notification costs from activity startup and from HTTP timings.

## Android timing limits

The exact release reached Sign In on the 16 KB guest, as verified from the window and UI hierarchy. Some activity start calls returned while the existing instance was already drawn. Those observations were excluded from cold/warm summaries. The repeated sequence uses `adb shell am start -W` after force-stop for cold, after Home for task return and with activity recreation enabled for warm samples. A valid warm sample also requires an unchanged process ID. These Android activity metrics are separate from Flutter first raster and usable interaction.

After the successful sign-in smoke, the repeated launch sequence lost Android's Activity, Input or Settings services. The failure recurred with the alternate renderer. The 4 KB API 37 guest also restarted, and the API 36.1 4 KB fallback did not reach stable boot. The lab retained no valid repeated startup distribution, first-raster or usable-screen timing, PSS series, or frame sample. The 16 KB hierarchy poll found Sign In in about 3.1 seconds on an already running instance, which is a polling observation only.

The host has the pinned Dart DevTools command. An authenticated Flutter frame timeline, rebuild counts, image/cache growth, video lifecycle and sustained memory measurements require a stable renderer and a trusted test backend. The lab used API-placeholder artifacts on disconnected guests. It did not measure real device login-to-dashboard, TLS API latency, component startup breakdowns, or production network loss.

A separate 16 KB debug probe timed legacy SQLite upgrades and secure storage with synthetic fixtures. The existing inference worker loaded the bundled plant gate and classified one synthetic PNG in 277.4 ms. These measurements cover only the isolated debug operations. [Probe results](DEVICE_COMPATIBILITY_REPORT.md#isolated-16-kb-debug-probe)
