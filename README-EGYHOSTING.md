# EgyHosting Drive for Android

Branded build of the [Nextcloud Android client](https://github.com/nextcloud/android) for
[EgyHosting Drive](https://egyhosting.com/drive.php). Licensed under the same terms as upstream
(AGPL-3.0-or-later OR GPL-2.0-only). This repository is the public source of the app.

Upstream base: `stable-35.0.2`.

## What is changed
Everything EgyHosting-specific is in one place, so upstream updates merge cleanly:

| Path | What |
|---|---|
| `app/build.gradle.kts` | flavor `egyhosting` (`com.egyhosting.drive`), Java from `src/generic`, optional release signing from env vars, document scanner (`appscan`) enabled |
| `app/proguard-rules.pro` | R8 keep rules; R8 (shrink + obfuscate) runs only for the `egyhosting` release, `mapping.txt` goes into the AAB |
| `app/src/egyhosting/AndroidManifest.xml` | Google Play rules: no `REQUEST_INSTALL_PACKAGES`, no `MANAGE_EXTERNAL_STORAGE`, camera2 optional |
| `app/src/main/java/com/nextcloud/utils/BuildHelper.kt` | `isFlavourGPlay()` is also true for `egyhosting` (upstream's branded-Play behaviour) |
| `app/src/egyhosting/res/values/setup.xml` | app name, provider ids, fixed server login, colours, links |
| `app/src/egyhosting/res/values*/egd_strings.xml` | upstream strings that hardcode "Nextcloud" |
| `app/src/egyhosting/res/mipmap-*`, `drawable*` | launcher icon, splash and logos (replace the Nextcloud trademark artwork) |
| `.github/workflows/egyhosting-build.yml` | CI build (`main`, `release/**`, tags); upstream workflows parked in `.github/upstream-workflows-disabled` |
| `.github/scripts/egd-emulator-test.sh` | CI emulator smoke test of the R8 release: upgrade from the Play build (`PROD_REF` in the workflow) and fresh install, no account |

Login always goes to `https://drive.egyhosting.com` (browser login flow, no server address field).
Push notifications are not enabled yet (the generic flavor has no Firebase).

## Build
CI builds on every push to `main`: debug APK (for test phones) and, when the signing secrets
are set, a signed release AAB for Google Play. Locally:

```bash
./gradlew assembleEgyhostingDebug
```

## Updating to a new upstream release
```bash
git remote add upstream https://github.com/nextcloud/android.git   # once
git fetch upstream tag stable-X.Y.Z --no-tags
# replace the tree with upstream, then re-apply the EgyHosting commit
```
Icons are generated from the company logo by `make_android_icons.py` in the EgyHosting Drive project.
