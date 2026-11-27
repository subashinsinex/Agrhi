# AGRHI dependency security remediation plan

This file records Phase R3 and follow-up gates. The path referenced in the R3 brief had no existing worktree file. The original findings remain in the [security regression audit](SECURITY_REGRESSION_AUDIT.md).

## Completed locally

1. Baseline and final official npm scans for both projects, with a separate `--omit=dev` pass. Selected compatible same-major or 0.x minor security fixes and reviewed all changed lock entries. Corrected the pre-existing CRA TypeScript peer mismatch exposed by a clean install.
2. Verified clean npm installs with lifecycle scripts disabled, Server and Web CycloneDX generation, dependency smoke tests, Flutter tests, native dependency inventory and local regression suites. [Verification and matrix](SECURITY_REMEDIATION_R3.md)
3. Queried OSV for hosted Pub and resolved release Maven coordinates. Recorded the staged follow-up for the Guava and OkHttp matches and iOS inventory limits. [Inventory](DEPENDENCY_SECURITY_INVENTORY.md)

## Review before further dependency work

- Approve a Nodemailer 10.x plan and an isolated TLS SMTP regression environment. Keep the single-recipient and content restrictions. Validate account recovery, deletion, verification, any existing address normalization, and delivery/certificate handling.
- Decide whether to use the vendor's supported SheetJS artifact with provenance and integrity review, replace the logger workbook dependency, or retire the Excel output after verifying its consumers. Preserve the daily monitoring and audit record contract.
- Migrate or isolate legacy CRA tooling and ensure production hosts receive static build output only. Define a supported compiler/test baseline and approved tooling versions; rehearse public deletion/reset, administrator workflows, retail publish, moderation, and bundle compatibility.
- Assess a vendor-supported update for ML Kit's OkHttp dependency and the resolved Guava Android flavor. Verify all chosen Maven versions, min/target SDK, manifest permissions, startup, model download, inference, translation, camera, APK/AAB packaging, 16 KB ELF and ZIP alignment, and device compatibility before release.
- On macOS, resolve and inventory CocoaPods or Swift Package Manager dependencies for the exact iOS candidate. Review aggregated privacy manifests, required-reason results, permissions and ATS. Rehearse release signing and device behavior.
- Validate production runtime builds separately from lockfile scans. Review approved registries, scripts, lock integrity, Linux native Server binaries, ingress, grants and retention controls before promotion. Continue with the [Phase R4 scope](SECURITY_REMEDIATION_R3.md#phase-r4-scope-for-approval) only after approval.
