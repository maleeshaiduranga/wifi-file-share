# 📡 WiFi Share

Share files between any devices on the same Wi-Fi — no app, no account, no upload to a server.

**Live site:** https://maleeshaiduranga.github.io/wifi-file-share/

## 📲 Download the apps

[![Download Android APK](https://img.shields.io/badge/Download-Android_APK-3DDC84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/maleeshaiduranga/wifi-file-share/releases/latest/download/app-release.apk)
[![Download Windows EXE](https://img.shields.io/badge/Download-Windows_EXE-0078D4?style=for-the-badge&logo=windows&logoColor=white)](https://github.com/maleeshaiduranga/wifi-file-share/releases/latest/download/WiFiShare-Windows.zip)

No internet needed for the apps — just the same Wi-Fi. Android: install the APK (allow install from unknown sources when asked). Windows: unzip and run `wifi_share.exe`.

> If a button shows 404, the first release hasn't been published yet — see [Releases](https://github.com/maleeshaiduranga/wifi-file-share/releases) or the latest Actions run's artifacts.

## How it works

1. **Sender:** Open the site, pick files, tap **Create share code**. You get a 6-character code + QR code.
2. **Receiver:** Open the same site on the other device, tap **Receive files**, enter the code.
3. Files transfer **directly browser-to-browser** over encrypted WebRTC. Download when done.

Works phone ↔ laptop, laptop ↔ phone, tablet ↔ PC — any device with a modern browser.

## Why GitHub Pages works for this

GitHub Pages only hosts this static web page. It cannot store or receive files — and that's the point:

- Your files **never go to a server** and are never stored on GitHub.
- A tiny public signalling service (PeerJS Cloud) only helps the two browsers find each other. It never sees your files.
- Transfer is peer-to-peer, so it's fastest when both devices are on the same Wi-Fi.

## Features

- Drag & drop or tap to choose files (any type, any size)
- 6-character share code + QR code + shareable link (`?room=CODE`)
- Chunked transfer (16 KB chunks) with progress, speed, and per-file status
- Download individually or download all
- Responsive design — works great on mobile
- No sign-up, no install, files disappear when you close the tab

## Run locally

```bash
# any static server works, e.g.
python3 -m http.server 8000
# then open http://localhost:8000
```

Or just open `index.html` directly — PeerJS is loaded from a CDN, so you need internet for the signalling step.

## Tech

- Single `index.html` — no build step
- [PeerJS](https://peerjs.com/) 1.5.4 + WebRTC DataChannel
- QR codes via `api.qrserver.com`

## Deploy

Push to `main` and enable GitHub Pages (Settings → Pages → Deploy from a branch → `main` / `/ (root)`).
