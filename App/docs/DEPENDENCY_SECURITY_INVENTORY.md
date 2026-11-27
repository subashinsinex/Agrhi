# AGRHI dependency security inventory

Snapshot from the Phase R3 local verification on 27 November 2026. Consult the [R3 change and advisory matrices](SECURITY_REMEDIATION_R3.md) for applicability and remediation.

## Canonical dependency lists and scope

| Project | Complete source inventory | Declared versus included |
| --- | --- | --- |
| Server | [Manifest](../../Server/package.json) and [lockfile](../../Server/package-lock.json). Each key under `packages` specifies the resolved path, version, package URL and integrity. | Twenty direct dependencies and zero declared development dependencies. Express, CORS, request-ip and Multer handle inbound traffic. bcrypt, JSON Web Tokens and pg support credentials and database access. Axios, Groq, Ollama and Google Generative AI support outbound requests. Nodemailer delivers mail. Sharp, FFmpeg and FFprobe support media processing; SheetJS is used by logging. Nodemon is a startup tool declared in the production tree. Optional platform-native packages resolve on their corresponding platforms. |
| Website | [Manifest](../../Web/package.json) and [lockfile](../../Web/package-lock.json) retain the full install tree. | Eighteen direct dependencies and zero declared development dependencies. Browser imports include React, React DOM, Axios, React Router, MUI/Emotion, animation/icon libraries and Three.js. CRA, Babel, Webpack, PostCSS, Jest, testing libraries and the development server run during build, development or tests. Production verification built static output. Hosting topology and exact browser module list remain release checks. |
| Flutter | [Manifest](../pubspec.yaml) and [lockfile](../pubspec.lock) contain all 167 entries, with 37 direct-main, three direct-dev and 127 transitive. | 163 hosted entries and four Flutter SDK entries. Hosted entries all use pub.dev with SHA-256. Release compilation picks reachable code and platform plugins. The lock includes dev and other-platform packages as well. |
| Android | [Plugin settings](../android/settings.gradle.kts), [app config](../android/app/build.gradle.kts), [wrapper pin](../android/gradle/wrapper/gradle-wrapper.properties) and the runtime graph below. | Pinned Flutter 3.47.1, Dart 3.13.1, Gradle 9.1.0, AGP 9.0.1, Kotlin 2.3.20 and NDK 28.2.13676358. Release Maven graph resolved offline. User-facing features may depend on bundled bytes, Play Services or downloaded models. Managed runtime resolution is separate from DEX, manifest and ELF artifact inspection. |
| iOS | [Podfile](../ios/Podfile), [Xcode settings](../ios/Runner.xcodeproj/project.pbxproj), [Info.plist](../ios/Runner/Info.plist), and the installed Flutter plugin metadata and podspecs summarized below. | iOS 15.5 project and Podfile minimum. A resolved CocoaPods lock and installed production frameworks were unavailable. Native plugin podspecs and privacy resources were inspected on Windows. |

### Android runtime and packaging

- Android Studio/Flutter configuration uses Google Maven, Maven Central, Gradle Plugin Portal for plugins, and the existing pinned Flutter engine Maven source. Source declares AndroidX ExifInterface 1.4.2. The resolved runtime includes Flutter embedding and ABI engine artifacts, AndroidX Core 1.18.0, CameraX 1.6.1, Media3 1.9.2, ML Kit Translate 17.0.3, LiteRT 1.4.0 with GPU support, Play Services dependencies, and Firebase components and encoders transitively. The inspected Flutter plugin list did not include a direct Firebase Flutter plugin.
- Source main manifest declares Internet/network state, location, notifications, boot and wake lock. It removes microphone, legacy storage write, phone state and the prior foreground-service permissions through manifest merger directives. The archived QA artifact previously showed CameraX-implied storage read with legacy scope. Archive evidence is not a freshly merged permission report.
- The earlier non-production release artifacts document Android min API 24 and target API 36, signing, bundletool validation, ELF checks and 16 KB APK alignment. See the [archived verification](POST_OPTIMIZATION_AUDIT.md#verification) and [native checker runbook](android-release-checks.md). Native dependencies and the mobile version did not change in R3. Fresh packages, imported permissions, camera/model/translation device paths and 16 KB runtime compatibility still need exact release artifact evidence.

### iOS native integrations

- Plugin inspection covered camera_avfoundation, connectivity_plus, flutter_local_notifications, flutter_secure_storage, geocoding_ios, geolocator_apple, google_mlkit_commons, google_mlkit_translation, image_picker_ios, light_compressor_v2, path_provider_foundation, shared_preferences_foundation, sqflite_darwin, tflite_flutter, url_launcher_ios and video_player_avfoundation.
- The cached podspecs pin TensorFlowLiteSwift, Metal and CoreML to 2.12.0, GoogleMLKit/Translate to `~> 9.0.0`, and MLKitVision to `~> 10.0.0`. These declarations do not establish which pod frameworks will be in the final archive. Some plugin integrations use Darwin or Swift package paths.
- Source usage strings include camera, media/photo, microphone and when-in-use location. Source shows no broad ATS exception. Plugin packages contain several privacy manifests, including storage, path preferences and video integrations. Aggregated manifests, required-reason APIs, App Store disclosures, permissions, actual privacy behavior and signing are unresolved pending macOS/Xcode and device verification.

### Provenance, install scripts and SBOM

- Every locked npm package record in the audited projects uses the official registry and has an integrity entry. No Git dependencies, local overrides, or alternate registries appeared in the final lockfiles. Dart-hosted package hashes and the checked-in manifests/locks are the reproducibility inputs. Gradle has version declarations and a resolved graph. An exact native artifact inventory and corresponding binary attestations are distinct release items.
- A new npm clean install ran with `--ignore-scripts`, in isolated directories without production configuration. Native bcrypt and Sharp exercised installed prebuilt dependencies. FFmpeg's install script can obtain an external binary. Production builds must verify provenance and provide approved, pinned FFmpeg/FFprobe artifacts or selectively enable the reviewed installer in isolated CI. Web lockfiles include core-js lifecycle notices and optional platform watchers. No new lifecycle script was enabled during R3.
- Legacy or deprecated packages include fluent-ffmpeg, SheetJS's stale npm distribution, and parts of CRA such as SVGO 1, old Jest/ESLint dependencies and Rollup tooling. Keep the supported paths under review and approve replacements against actual usage. Deprecation by itself is separate from a matching advisory.
- Recreate each scoped CycloneDX SBOM from the corresponding npm project with `npm sbom --sbom-format cyclonedx --package-lock-only`. The local tool emitted 226 Server components and 1,287 Web components. Inspect the lockfiles for optional/platform records and the actual release artifact for delivered dependencies. To recreate the Android Maven inventory, run `gradlew :app:dependencies --configuration releaseRuntimeClasspath --offline --no-configuration-cache` and deduplicate resolved concrete coordinates, using target versions on dependency substitutions. OSV received only public names and versions. Native toolchain/compiler binaries, non-package blobs, OS components, FFmpeg transitive codecs and unresolved Pods remain outside the scan.

### Resolved Node direct dependencies

| Project | Package | Locked version |
| --- | --- | --- |
| Server | `@google/generative-ai` | `0.24.1` |
| Server | `axios` | `1.20.0` |
| Server | `bcrypt` | `6.0.0` |
| Server | `cors` | `2.8.6` |
| Server | `dotenv` | `17.3.1` |
| Server | `express` | `5.2.1` |
| Server | `ffmpeg-static` | `5.3.0` |
| Server | `ffprobe-static` | `3.1.0` |
| Server | `fluent-ffmpeg` | `2.1.3` |
| Server | `groq-sdk` | `0.37.0` |
| Server | `jsonwebtoken` | `9.0.3` |
| Server | `multer` | `2.5.0` |
| Server | `nodemailer` | `7.0.13` |
| Server | `nodemon` | `3.1.14` |
| Server | `ollama` | `0.6.3` |
| Server | `pg` | `8.20.0` |
| Server | `request-ip` | `3.3.0` |
| Server | `sharp` | `0.35.5` |
| Server | `uuid` | `13.0.1` |
| Server | `xlsx` | `0.18.5` |
| Web | `@emotion/react` | `11.14.0` |
| Web | `@emotion/styled` | `11.14.1` |
| Web | `@mui/material` | `7.3.11` |
| Web | `@testing-library/dom` | `10.4.1` |
| Web | `@testing-library/jest-dom` | `6.9.1` |
| Web | `@testing-library/react` | `16.3.2` |
| Web | `@testing-library/user-event` | `13.5.0` |
| Web | `axios` | `1.20.0` |
| Web | `dotenv` | `17.4.2` |
| Web | `framer-motion` | `12.42.2` |
| Web | `lucide-react` | `0.545.0` |
| Web | `react` | `19.2.7` |
| Web | `react-dom` | `19.2.7` |
| Web | `react-icons` | `5.7.0` |
| Web | `react-router-dom` | `7.18.2` |
| Web | `react-scripts` | `5.0.1` |
| Web | `three` | `0.183.2` |
| Web | `web-vitals` | `2.1.4` |

The final lockfiles contain 229 Server and 1365 Web package entries, excluding the root records.

### Flutter direct and locally integrated plugins

The Dart lockfile links every transitive package to its version and source. The table lists the direct packages and packages currently wired as Android or iOS native plugins.

| Package | Version | Declaration | Native plugin wiring |
| --- | --- | --- | --- |
| `cached_network_image` | `3.4.1` | direct main | ? |
| `camera` | `0.12.1` | direct main | ? |
| `camera_android_camerax` | `0.7.4+7` | transitive | android |
| `camera_avfoundation` | `0.10.3` | transitive | ios |
| `connectivity_plus` | `7.1.0` | direct main | android, ios |
| `crop_image` | `1.0.17` | direct main | ? |
| `dio` | `5.9.2` | direct main | ? |
| `flutter` | `0.0.0` | direct main | ? |
| `flutter_cache_manager` | `3.4.1` | direct main | ? |
| `flutter_launcher_icons` | `0.14.4` | direct dev | ? |
| `flutter_lints` | `6.0.0` | direct dev | ? |
| `flutter_local_notifications` | `17.2.4` | direct main | android, ios |
| `flutter_map` | `8.2.2` | direct main | ? |
| `flutter_plugin_android_lifecycle` | `2.0.34` | transitive | android |
| `flutter_secure_storage` | `9.2.4` | direct main | android, ios |
| `flutter_staggered_grid_view` | `0.7.0` | direct main | ? |
| `flutter_test` | `0.0.0` | direct dev | ? |
| `geocoding` | `4.0.0` | direct main | ? |
| `geocoding_android` | `4.0.1` | transitive | android |
| `geocoding_ios` | `3.1.0` | transitive | ios |
| `geolocator` | `12.0.0` | direct main | ? |
| `geolocator_android` | `4.6.2` | transitive | android |
| `geolocator_apple` | `2.3.13` | transitive | ios |
| `google_mlkit_commons` | `0.11.1` | transitive | android, ios |
| `google_mlkit_translation` | `0.13.1` | direct main | android, ios |
| `hive` | `2.2.3` | direct main | ? |
| `hive_flutter` | `1.1.0` | direct main | ? |
| `http` | `1.6.0` | direct main | ? |
| `http_parser` | `4.1.2` | direct main | ? |
| `image` | `4.8.0` | direct main | ? |
| `image_picker` | `1.2.1` | direct main | ? |
| `image_picker_android` | `0.8.13+16` | transitive | android |
| `image_picker_ios` | `0.8.13+3` | transitive | ios |
| `internet_connection_checker_plus` | `2.9.1+2` | direct main | ? |
| `intl` | `0.20.2` | direct main | ? |
| `jni` | `1.0.0` | transitive | android |
| `jni_flutter` | `1.0.1` | transitive | android |
| `jwt_decoder` | `2.0.1` | direct main | ? |
| `latlong2` | `0.9.1` | direct main | ? |
| `light_compressor_v2` | `1.9.1` | direct main | android, ios |
| `path` | `1.9.1` | direct main | ? |
| `path_provider` | `2.1.5` | direct main | ? |
| `path_provider_android` | `2.3.1` | transitive | android |
| `path_provider_foundation` | `2.5.1` | transitive | ios |
| `provider` | `6.1.5+1` | direct main | ? |
| `quiver` | `3.2.2` | direct main | ? |
| `shared_preferences` | `2.5.5` | direct main | ? |
| `shared_preferences_android` | `2.4.28` | transitive | android |
| `shared_preferences_foundation` | `2.5.6` | transitive | ios |
| `sqflite` | `2.4.2` | direct main | ? |
| `sqflite_android` | `2.4.2+2` | transitive | android |
| `sqflite_darwin` | `2.4.2` | transitive | ios |
| `tflite_flutter` | `0.12.1` | direct main | android, ios |
| `timeago` | `3.7.1` | direct main | ? |
| `timezone` | `0.9.4` | direct main | ? |
| `url_launcher` | `6.3.2` | direct main | ? |
| `url_launcher_android` | `6.3.29` | transitive | android |
| `url_launcher_ios` | `6.3.6` | transitive | ios |
| `uuid` | `4.5.3` | direct main | ? |
| `video_player` | `2.10.1` | direct main | ? |
| `video_player_android` | `2.9.7` | transitive | android |
| `video_player_avfoundation` | `2.8.9` | transitive | ios |

### Android release Maven coordinates

Resolved version pairs sent to OSV. The list includes Maven-provided managed and native artifacts. SDK, Gradle tooling, packaged ELF internals and remotely downloaded model contents require separate evidence.

```text
androidx.activity:activity:1.12.4
androidx.activity:activity-ktx:1.12.4
androidx.annotation:annotation:1.9.1
androidx.annotation:annotation-experimental:1.4.1
androidx.annotation:annotation-jvm:1.9.1
androidx.appcompat:appcompat:1.6.1
androidx.appcompat:appcompat-resources:1.6.1
androidx.arch.core:core-common:2.2.0
androidx.arch.core:core-runtime:2.2.0
androidx.asynclayoutinflater:asynclayoutinflater:1.0.0
androidx.browser:browser:1.9.0
androidx.camera.featurecombinationquery:featurecombinationquery:1.6.1
androidx.camera:camera-camera2:1.6.1
androidx.camera:camera-camera2-pipe:1.6.1
androidx.camera:camera-core:1.6.1
androidx.camera:camera-lifecycle:1.6.1
androidx.camera:camera-video:1.6.1
androidx.collection:collection:1.4.2
androidx.collection:collection-jvm:1.4.2
androidx.collection:collection-ktx:1.4.2
androidx.compose.runtime:runtime-annotation:1.9.0
androidx.compose.runtime:runtime-annotation-android:1.9.0
androidx.concurrent:concurrent-futures:1.2.0
androidx.concurrent:concurrent-futures-ktx:1.2.0
androidx.coordinatorlayout:coordinatorlayout:1.0.0
androidx.core:core:1.18.0
androidx.core:core-backported-fixes:1.0.0
androidx.core:core-ktx:1.18.0
androidx.core:core-viewtree:1.0.0
androidx.cursoradapter:cursoradapter:1.0.0
androidx.customview:customview:1.1.0
androidx.datastore:datastore:1.1.7
androidx.datastore:datastore-android:1.1.7
androidx.datastore:datastore-core:1.1.7
androidx.datastore:datastore-core-android:1.1.7
androidx.datastore:datastore-core-okio:1.1.7
androidx.datastore:datastore-core-okio-jvm:1.1.7
androidx.datastore:datastore-preferences:1.1.7
androidx.datastore:datastore-preferences-android:1.1.7
androidx.datastore:datastore-preferences-core:1.1.7
androidx.datastore:datastore-preferences-core-android:1.1.7
androidx.datastore:datastore-preferences-external-protobuf:1.1.7
androidx.datastore:datastore-preferences-proto:1.1.7
androidx.documentfile:documentfile:1.0.0
androidx.drawerlayout:drawerlayout:1.0.0
androidx.emoji2:emoji2:1.2.0
androidx.emoji2:emoji2-views-helper:1.2.0
androidx.exifinterface:exifinterface:1.4.2
androidx.fragment:fragment:1.7.1
androidx.fragment:fragment-ktx:1.7.1
androidx.interpolator:interpolator:1.0.0
androidx.legacy:legacy-support-core-ui:1.0.0
androidx.legacy:legacy-support-core-utils:1.0.0
androidx.lifecycle:lifecycle-common:2.7.0
androidx.lifecycle:lifecycle-common-java8:2.7.0
androidx.lifecycle:lifecycle-livedata:2.7.0
androidx.lifecycle:lifecycle-livedata-core:2.7.0
androidx.lifecycle:lifecycle-livedata-core-ktx:2.7.0
androidx.lifecycle:lifecycle-process:2.7.0
androidx.lifecycle:lifecycle-runtime:2.7.0
androidx.lifecycle:lifecycle-runtime-ktx:2.7.0
androidx.lifecycle:lifecycle-viewmodel:2.7.0
androidx.lifecycle:lifecycle-viewmodel-ktx:2.7.0
androidx.lifecycle:lifecycle-viewmodel-savedstate:2.7.0
androidx.loader:loader:1.0.0
androidx.localbroadcastmanager:localbroadcastmanager:1.0.0
androidx.media3:media3-common:1.9.2
androidx.media3:media3-container:1.9.2
androidx.media3:media3-database:1.9.2
androidx.media3:media3-datasource:1.9.2
androidx.media3:media3-decoder:1.9.2
androidx.media3:media3-exoplayer:1.9.2
androidx.media3:media3-exoplayer-dash:1.9.2
androidx.media3:media3-exoplayer-hls:1.9.2
androidx.media3:media3-exoplayer-rtsp:1.9.2
androidx.media3:media3-exoplayer-smoothstreaming:1.9.2
androidx.media3:media3-extractor:1.9.2
androidx.media3:media3-muxer:1.9.2
androidx.media:media:1.1.0
androidx.navigationevent:navigationevent:1.0.2
androidx.navigationevent:navigationevent-android:1.0.2
androidx.preference:preference:1.2.1
androidx.print:print:1.0.0
androidx.profileinstaller:profileinstaller:1.4.0
androidx.recyclerview:recyclerview:1.0.0
androidx.resourceinspection:resourceinspection-annotation:1.0.1
androidx.savedstate:savedstate:1.2.1
androidx.savedstate:savedstate-ktx:1.2.1
androidx.security:security-crypto:1.1.0-alpha06
androidx.slidingpanelayout:slidingpanelayout:1.2.0
androidx.startup:startup-runtime:1.1.1
androidx.swiperefreshlayout:swiperefreshlayout:1.0.0
androidx.tracing:tracing:1.3.0
androidx.tracing:tracing-android:1.3.0
androidx.tracing:tracing-ktx:1.3.0
androidx.transition:transition:1.4.1
androidx.vectordrawable:vectordrawable:1.1.0
androidx.vectordrawable:vectordrawable-animated:1.1.0
androidx.versionedparcelable:versionedparcelable:1.1.1
androidx.viewpager:viewpager:1.0.0
androidx.window.extensions.core:core:1.0.0
androidx.window:window:1.2.0
androidx.window:window-java:1.2.0
com.getkeepsafe.relinker:relinker:1.4.5
com.google.ai.edge.litert:litert:1.4.0
com.google.ai.edge.litert:litert-api:1.4.0
com.google.ai.edge.litert:litert-gpu:1.4.0
com.google.ai.edge.litert:litert-gpu-api:1.4.0
com.google.android.datatransport:transport-api:2.2.1
com.google.android.datatransport:transport-backend-cct:2.3.3
com.google.android.datatransport:transport-runtime:2.2.6
com.google.android.gms:play-services-base:18.5.0
com.google.android.gms:play-services-basement:18.4.0
com.google.android.gms:play-services-location:21.2.0
com.google.android.gms:play-services-tasks:18.2.0
com.google.android.odml:image:1.0.0-beta1
com.google.auto.value:auto-value-annotations:1.6.3
com.google.code.findbugs:jsr305:3.0.2
com.google.code.gson:gson:2.10.1
com.google.crypto.tink:tink-android:1.9.0
com.google.dagger:dagger:2.59
com.google.errorprone:error_prone_annotations:2.41.0
com.google.firebase:firebase-annotations:16.0.0
com.google.firebase:firebase-components:16.1.0
com.google.firebase:firebase-encoders:16.1.0
com.google.firebase:firebase-encoders-json:17.1.0
com.google.guava:failureaccess:1.0.3
com.google.guava:guava:33.5.0-android
com.google.guava:listenablefuture:9999.0-empty-to-avoid-conflict-with-guava
com.google.j2objc:j2objc-annotations:3.1
com.google.mlkit:common:18.11.0
com.google.mlkit:translate:17.0.3
com.google.mlkit:vision-common:17.3.0
com.squareup.okhttp3:okhttp:3.0.0
com.squareup.okio:okio:3.4.0
com.squareup.okio:okio-jvm:3.4.0
io.flutter:arm64_v8a_release:1.0.0-5d531788691ec3404cac0cee66ead4007b177363
io.flutter:armeabi_v7a_release:1.0.0-5d531788691ec3404cac0cee66ead4007b177363
io.flutter:flutter_embedding_release:1.0.0-5d531788691ec3404cac0cee66ead4007b177363
io.flutter:x86_64_release:1.0.0-5d531788691ec3404cac0cee66ead4007b177363
jakarta.inject:jakarta.inject-api:2.0.1
javax.inject:javax.inject:1
org.jetbrains.kotlin:kotlin-android-extensions-runtime:1.9.22
org.jetbrains.kotlin:kotlin-bom:1.8.0
org.jetbrains.kotlin:kotlin-parcelize-runtime:1.9.22
org.jetbrains.kotlin:kotlin-stdlib:2.3.20
org.jetbrains.kotlin:kotlin-stdlib-common:2.3.20
org.jetbrains.kotlin:kotlin-stdlib-jdk7:1.8.0
org.jetbrains.kotlin:kotlin-stdlib-jdk8:1.8.0
org.jetbrains.kotlinx:atomicfu:0.28.0
org.jetbrains.kotlinx:atomicfu-jvm:0.28.0
org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0
org.jetbrains.kotlinx:kotlinx-coroutines-bom:1.9.0
org.jetbrains.kotlinx:kotlinx-coroutines-core:1.9.0
org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm:1.9.0
org.jetbrains:annotations:23.0.0
org.jspecify:jspecify:1.0.0
```
