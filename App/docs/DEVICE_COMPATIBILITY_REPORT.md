# AGRHI Phase R5 device compatibility

Local verification on 27 November 2026. The exact artifact and guest evidence in this report is separate from earlier Android checks. No production endpoint, keystore or app data was used.

## Environment

| Item | Scope |
| --- | --- |
| Build host | Windows 11 Pro, approximately 31.9 GiB physical memory reported by Windows. |
| Android toolchain | Pinned Flutter 3.47.1, Dart 3.13.1, Gradle 9.1.0, AGP 9.0.1, Kotlin 2.3.20, JDK 17 and NDK 28.2.13676358. Installed build-tools 36.0.0 and cached bundletool 1.18.3 used for inspection. |
| QA source | Fresh isolated copy of app code and assets, with existing lockfile enforced offline. Package and version inputs are `app.agrhi.com` and `1.1.3+11`. Signing configuration was generated for QA only. |
| API | `https://api.agrhi-r5.example.invalid/api` is a non-routable build placeholder. Emulator startup ran disconnected. Authenticated app workflows need a test endpoint trusted by actual guests. |
| 4 KB emulator | Disposable `agrhi_r5_4k`, Android 17 / API 37, `sdk_gphone64_x86_64`, x86_64, measured 4,096-byte pages, approximately 2.90 GiB guest memory. |
| 16 KB emulator | Disposable `agrhi_r5_16k`, Android 17 / API 37, `sdk_gphone16k_x86_64`, x86_64, measured 16,384-byte pages, approximately 2.90 GiB guest memory. |
| Physical devices | No physical Android or iOS device was attached. Windows has no Xcode/CocoaPods host for the iOS archive. |

Both API 37 disposable guests hit the emulator graphics assertion `!hasReadColorBufferDma` in `surfaceflinger`. Package Manager calls and rendering could fail while Android services restarted. The recovery used three-button navigation and an isolated emulator restart with GPU DMA disabled. The 4 KB API 37 guest remained unstable, so a separate cached API 36.1 image was prepared as a fallback. This is an emulator/environment limitation and affects comparison with normal hardware and gesture navigation.

## Fresh artifact results

One offline Gradle invocation completed all four exact app variants in 20 min 23 sec on the shared QA host. The native probe is a separate debug-only package. All three exact APKs identify `app.agrhi.com`, version `1.1.3`, code 11, min API 24, target/compile API 36, and arm64-v8a, armeabi-v7a and x86_64 native directories.

| Artifact | Size in bytes | SHA-256 | Verified |
| --- | ---: | --- | --- |
| Debug APK | 245,133,632 | `75cbabe2c2c596c74856c5b45deffcc6cf236f0747b5d0e8e993b4887d20da73` | Android Debug certificate, v2 signature, ZIP 16 KB alignment, 17 arm64/x86_64 ELF checks |
| Profile APK | 172,758,589 | `372fd2dd84f83e0746376151a5f6a1cbd35568435553e86154d7d600d6f30998` | Android Debug certificate, v2 signature, ZIP 16 KB alignment, 20 arm64/x86_64 ELF checks |
| Release APK | 141,845,578 | `e4338bdee2f92dc9ead9b1c5e74fe80f5e5794304a5e7c9717b66f212ff3e38a` | Disposable R5 QA certificate, v2 signature, ZIP 16 KB alignment, 18 arm64/x86_64 ELF checks |
| Release AAB | 131,811,228 | `fe69790b44386c19d2c2fb05c29c97fc8fd4b260ef5713e4f168715aeeb6f0e7` | JAR signature, bundletool validation, `PAGE_ALIGNMENT_16K`, 18 arm64/x86_64 ELF checks |

The APK signing SHA-256 for the local Android Debug certificate is `4be9d4cc5728bd40e0972a41db9fc89a7ddbf6c6609b4af60763da7a74ce6f96`. The temporary release QA certificate is `ff55b3c4c2d2bf11629c2ec03c82e1bd5b101da5b9696061f61600a5ef1a13a8`. The JAR verifier reported an expected QA self-signed certificate warning. The standalone bundletool call initially picked an incompatible Android Guava flavor. Validation passed using the cached JVM Guava jar in the tool's local classpath, with the AAB and app dependencies unchanged.

Merged release permissions include network state/Internet, fine/coarse location, notifications, boot, wake lock, camera, legacy read storage, vibration, and the package-scoped non-exported receiver permission. Phone-state, microphone, legacy write and foreground-service permissions are absent from the inspected APK. A separate Flutter release bundle without `API_BASE_URL` failed at the expected compile-time assertion.

The release Android manifest explicitly disables cleartext traffic and has no debuggable flag. Legacy read-storage remains in the merged release manifest. Verify its source, runtime behavior and policy implications before publication.

## Observed native startup

The 16 KB Android 17 guest launched the current release and rendered the sign-in controls in UI Automator. The installed APK SHA-256 matched the verified release. At that check the app had no process-scoped fatal exception lines. The guest displayed 320 × 640 px at 160 dpi and airplane mode was on. The scan occurred after the navigation and GPU workaround. This is x86_64 launch evidence.

The fresh profile APK reached Sign In once on the API 37 4 KB guest. The subsequent timing sequence was interrupted by another Android activity-service restart. The API 36.1 fallback did not finish booting with usable services in the available emulator setup. No 4 KB timing distribution was collected.

## Isolated 16 KB debug probe

A separate debug entry point used the existing native plugins on x86_64 with synthetic fixtures. SQLite v1 to v3 completed in 231.0 and 253.9 ms. SQLite v2 to v3 completed in 51.9 and 47.5 ms. Secure-storage write, read and delete completed in 194.2 and 157.1 ms. The app's inference worker loaded the bundled plant gate and returned a finite classification for a synthetic PNG in 277.4 ms in one run. ML Kit returned that the Tamil translation model was absent in both runs (37.4 and 46.7 ms). The virtual camera check timed out at nine seconds on both attempts. The app still needs end-to-end offline recovery, model download and translation, crop-specific inference, camera and picker verification. These timings come from the debug probe.

## Inspection and reproduction

- Isolated evidence and artifacts are under `$env:TEMP/agrhi-r5-1795768729835`. The `App` folder contains the copied Android project. The temporary probe uses its own debug entry point and package to isolate native fixture data. Its final step markers are in `native-probe-app-model-markers.txt`.
- The Gradle run uses `--offline --max-workers=1 --no-configuration-cache`, the existing wrapper and the encoded HTTPS placeholder. It assembles profile, release, release bundle and debug with ABI targets `android-arm,android-arm64,android-x64`. No version, signing setting or application build configuration was changed in the repository.
- Verify actual package metadata with `aapt dump badging` and `aapt dump permissions`. Verify the APK with `apksigner verify --verbose --print-certs`, `zipalign -c -P 16 4`, and `python App/tool/check_android_native.py <artifact>`. Validate the bundle with `bundletool validate` and `bundletool dump config`. JAR signing verification applies to the bundle container. Android's APK ZIP offset requirements apply to APKs. [Android 16 KB verification guidance](https://developer.android.com/guide/practices/page-sizes)
- Before install, verify the QA AVD name, `getprop sys.boot_completed`, and `adb shell getconf PAGE_SIZE`. Leave existing AVDs, physical devices and installed production data alone. On its first launch the QA profile displayed the notification permission dialog. Startup timing and sign-in inspection use the denied notification state.

## iOS source and remaining native gates

The Podfile and Xcode project set iOS 15.5. The app declares camera, microphone, photo library, and when-in-use location purposes. The inspected Info.plist has no broad ATS override. R3 documented Flutter plugin podspecs and privacy manifest coverage. The App Store update destination still requires an approved numeric listing ID. Pods resolution and aggregate privacy manifests, required-reason API disclosures, permissions, media capture, notifications, Keychain and SQLite recovery need a signed build and real iOS devices. [iOS settings](../ios/Runner.xcodeproj/project.pbxproj) · [Permission copy](../ios/Runner/Info.plist) · [Native inventory](DEPENDENCY_SECURITY_INVENTORY.md)

Production release additionally needs the exact Play upload signing certificate, approved TLS origin, Play-generated APK splits, independent physical ARM64 verification, camera and platform file chooser across supported Android versions, real ML Kit model download and translation, crop-specific inference and authenticated offline session recovery. ELF and emulator evidence alone do not establish those results.

## Phase R6 Android verification

R6 built the changed release with the pinned toolchain offline, a fresh disposable QA signing key, and a non-routable HTTPS API placeholder. The isolated Gradle invocation took 4 min 56 sec. APK v2 signing, AAB JAR signing, APK ZIP 16 KB alignment and 18 native ELF checks in each artifact passed. Bundletool validated the AAB and reported `PAGE_ALIGNMENT_16K`. The older R5 artifacts and runtime results above remain historical.

| R6 release artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| APK | 141,846,338 | `089311010f3b0d0e4445c567e4fc2fba3f2d1f51c546944685906b8eebb95afa` |
| AAB | 131,814,252 | `643429be4d9f9270f0352501843ae4e4dc209749e39d3a2022b7da97caf1ace8` |

The packaged release has no legacy read or write storage permissions, retains the cleartext ban, and references both backup-rule resources. The compiled rules exclude `FlutterSecureStorage.xml` in each of legacy backup, cloud backup and Android device transfer. Actual backup and restore, physical 16 KB ARM64, pre-Photo Picker gallery paths, CameraX and Play-generated splits still require device/release verification. [Android backup controls](https://developer.android.com/identity/data/autobackup) · [Android 16 KB verification](https://developer.android.com/guide/practices/page-sizes)

The exact APK installed on the fresh Android 17 x86_64 QA guest with 16,384-byte pages. The guest package hash matched the APK. The first launch lost the graphics service to the known emulator `surfaceflinger` restart. After enabling the three-button navigation overlay exclusively, UI Automator verified Sign In on the next launch. Airplane mode was enabled. This is a single compatibility smoke. Startup distributions and device media, backup and assistive-technology checks remain open. The local evidence is under `$env:TEMP/agrhi-r6-1795771272500`.
