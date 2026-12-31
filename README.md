# Yolo test app

The Flutter app for the YOLO model tests. The project docs live in `../README.md`.

## CI/CD

GitHub Actions ships the app. Two workflows live in `.github/workflows/`.

### Release (automatic, on every merge to main)

`release.yml` runs these steps:

1. **Version.** `tool/ci/next_version.sh` reads the commits since the last `vX.Y.Z` tag and picks the next version from Conventional Commits.
   - `feat!:` or `BREAKING CHANGE` in the body bumps the major number.
   - `feat:` bumps the minor number.
   - Anything else bumps the patch number.
   - The first release uses the version in `pubspec.yaml` (0.1.0) as it is.
   - The build number is the commit count, so it only goes up.
   - Nothing is committed back. The tag is the record, and CI rewrites `pubspec.yaml` on the runner only.
2. **Check.** `flutter analyze` and `flutter test test` must pass.
3. **Android.** `shorebird release android --artifact=apk` builds the signed APK (and an AAB for Play) and creates the Shorebird release. CI builds arm64 only (`ARM64_ONLY=true` plus `--target-platform=android-arm64`), which keeps the APK near 52 MB. It runs on every modern phone but not on x86 emulators or 32-bit phones. Local builds keep all ABIs, so the emulator still works.
4. **iOS.** `shorebird release ios` builds the signed IPA and creates the Shorebird release. It sends the IPA to TestFlight when the App Store Connect key is set.
5. **Sentry.** `sentry_dart_plugin` creates the release `com.elitale.yolotest@VERSION+BUILD` and uploads the R8 mapping, native symbols and dSYMs. The app reports the same release name.
6. **Publish.** After the builds pass, CI tags `vX.Y.Z` and creates a GitHub release with the APK and IPA attached.

Use a squash-merge title in the form `feat: ...` or `fix: ...`, because that title decides the bump. Add `[skip release]` to the merge message to merge without a release. Changes to `*.md` files never release.

### Patch (manual)

`patch.yml` runs `shorebird patch` for Android and iOS against an existing release. Run it from Actions, Patch, Run workflow. Phones with that release pick the patch up the next time the app opens, with no new install.

A patch carries Dart code only. Native code, plugin changes and asset changes need a new release, so merge them to main.

New releases do not reach phones by themselves. Testers install the new APK or the TestFlight build. Shorebird then keeps that version current through patches.

### One-time setup

In the GitHub repository, open Settings, Secrets and variables, Actions.

| Name | Kind | Needed for | How to get it |
| --- | --- | --- | --- |
| `SHOREBIRD_TOKEN` | secret | releases and patches | Shorebird console, Account, API keys (or a service account key) |
| `SENTRY_AUTH_TOKEN` | secret | Sentry release | Sentry, Settings, Developer Settings. Scopes `project:releases` and `org:read` |
| `FIREBASE_SERVICE_ACCOUNT` | secret | Firebase App Distribution | The service account JSON of project `elitale-mobile-app-model-test` |
| `FIREBASE_APP_ID` | variable | Firebase App Distribution | The Android app ID, `1:443958082902:android:c3a96d94b9ea00e3946af7` |
| `ANDROID_KEYSTORE_BASE64` | secret | APK signing | `base64 -i upload-keystore.jks \| pbcopy` |
| `ANDROID_KEYSTORE_PASSWORD` | secret | APK signing | The store password |
| `ANDROID_KEY_ALIAS` | secret | APK signing | The key alias |
| `ANDROID_KEY_PASSWORD` | secret | APK signing | The key password |
| `API_URL` | variable, optional | the backend the app calls | Defaults to the Cloud Run API |
| `IOS_ENABLED` | variable | switches the iOS jobs on | Set to `true` after the iOS secrets exist |
| `IOS_CERTIFICATE_BASE64` | secret | IPA signing | Apple distribution certificate exported as `.p12`, then base64 |
| `IOS_CERTIFICATE_PASSWORD` | secret | IPA signing | The password chosen at export |
| `IOS_PROFILE_BASE64` | secret | IPA signing | App Store provisioning profile for `com.elitale.yolotest`, then base64 |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_BASE64` | secrets, optional | TestFlight upload | App Store Connect, Users and Access, Integrations, API key (`.p8`, base64) |

Create the Android upload key once, and keep the file and passwords safe. Losing the key locks you out of updates on Play.

```bash
keytool -genkeypair -v -keystore upload-keystore.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
```

The first release must come from CI so that Shorebird, Sentry and the installed APK share one signing key. Do not install a locally built release APK on test phones after that, because a different key blocks the update.

### Run it locally

- `tool/ci/next_version.sh` prints the version the next merge would get.
- Add `--dart-define=SENTRY_DSN=` to a release build that you install on your own phone. Release builds send events by default, so your test runs would otherwise show up as hangs and watchdog kills.
- `tool/upload_symbols.sh` uploads Sentry symbols from a local build. It reads `SENTRY_AUTH_TOKEN` from `.env`.

## Over-the-air installs

The release workflow sends every Android APK to the Firebase App Distribution group `testers`. Add testers by email in the Firebase console, App Distribution, Testers and groups. They get an email with an install link. iOS builds also go to App Distribution when the variable `FIREBASE_IOS_APP_ID` and the secret `IOS_ADHOC_PROFILE_BASE64` exist. That IPA is signed ad hoc, so it installs only on iPhones whose UDID sits in the ad hoc profile. Register a UDID in the Apple developer portal, create the profile again with all devices, and replace the secret. Other iPhones use TestFlight.

## In-app updates

The app checks the latest GitHub release when it opens. When the release is newer than the installed version, a banner offers an update. Settings, App update shows the same action.

- Android downloads the APK with a progress bar, checks the size and checksum, and opens the system installer. The tester allows installs from this app once and taps Install on the system sheet. Android never allows a silent install.
- iOS cannot install itself. The button opens the TestFlight or release link instead.
- Only a build signed with the CI upload key can update in place. A build signed on a laptop has to be removed and installed again once.
- Native code changed in this feature, so it ships as a full release and not a Shorebird patch. Testers install that release once by hand. Every later release then arrives through the app.
- To force old phones to update, set `min_app_version` and `update_url` in the admin config. The Update screen then uses the same installer.
- `RELEASES_URL` overrides the release source at build time. It must answer like the GitHub latest release call.
