# 📡 WiFi Share — Android + Windows app

Same concept as the WiFi Share website, as native apps. No internet needed — both devices just need to be on the same Wi-Fi.

## How it works (different from the website, on purpose)

The website used WebRTC + PeerJS, which needs internet for signalling and often fails Windows → Android. The apps use a **direct LAN HTTP server** instead:

- **Sender:** picks files, taps **Start Sharing**. The app starts a small HTTP server on `0.0.0.0:53317`, shows its Wi-Fi IP (e.g. `192.168.1.5`) + a 6-character PIN + a QR code.
- **Receiver:** opens the app → **Receive**, enters that IP + PIN, taps **Connect**, sees the file list, taps **Download**.
- Files go directly over the local Wi-Fi. Nothing is uploaded to any server.
- A browser on any device can also download from `http://<IP>:53317/?pin=XXXXXX` — the server serves a simple web page too.

## Download (.apk / .exe)

Built automatically by GitHub Actions on every push to `main`:

1. Go to the repo → **Actions** tab → latest **Build Android + Windows apps** run
2. Scroll to **Artifacts** at the bottom:
   - `WiFiShare-Android` → `app-release.apk` — install on Android (allow “Install unknown apps” for Chrome / your file manager)
   - `WiFiShare-Windows` → `WiFiShare-Windows.zip` — unzip and run `wifi_share.exe` (no install needed)

To make a versioned release instead, push a tag: `git tag v1.0.0 && git push origin v1.0.0` — the workflow also attaches the APK + ZIP to the GitHub Release.

## Build locally

```bash
cd app
flutter pub get
flutter build apk --release        # Android
flutter build windows --release   # Windows (on Windows only)
```

Flutter SDK 3.22+ required. The CI workflow generates the `android/` and `windows/` platform folders with `flutter create`, so they are not committed here — only `pubspec.yaml` and `lib/` are the source of truth.

## Notes

- Android: the app requests storage permission and saves to `Download/WiFiShare`. Android 9+ cleartext HTTP (`http://192.168…`) is enabled by the CI patch in the workflow (`usesCleartextTraffic=true`).
- Windows: run the `.exe` from the unzipped folder — the `.dll` files next to it are required, don’t move the exe alone.
- Both devices must be on the same Wi-Fi, and the sender app must stay open while receiving.
- PINs are single-use per sharing session; stop sharing and start again for a new PIN.
