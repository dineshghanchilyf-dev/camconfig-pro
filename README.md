# CamConfig Pro — CCTV & NVR LAN Configurator (Android / Flutter)

Same Wi-Fi / LAN network par saare **ONVIF** IP cameras aur NVRs ko discover, configure aur manage karne ke liye Flutter Android app.

## Features

- **Same Wi-Fi Auto-Discovery**
  - Real **ONVIF WS-Discovery** (UDP multicast `239.255.255.250:3702`) with Android `WifiManager.MulticastLock` bridge (`MainActivity.kt`).
  - Smart `/24` subnet TCP port fallback scan (`80, 554, 8000, 8080, 37777, 8899, 443, 34567`).
  - Manual IP Add + **Demo Mode** (bina physical camera ke testing ke liye).
- **IP Badlein (Static / DHCP)**
  - ONVIF `SetNetworkInterfaces`, `SetNetworkDefaultGateway`, `SetDNS`.
  - IPv4 validation, same-subnet warning, aur **Free IP Finder**.
- **NVR / DVR Kholein (In-App Web Panel)**
  - Built-in WebView with HTTP/HTTPS toggle, port chips (`:80`, `:8080`, `:443`, `:81`), quick username/password copy chips, aur External Browser fallback.
  - Direct NVR opener & saved NVR bookmarks.
- **Camera Settings (Universal ONVIF SOAP)**
  - WS-Security SHA-1 `PasswordDigest` auth (automatic device clock offset sync) + HTTP Digest/Basic auth for snapshots.
  - Video encoder profiles: H.264 / H.265 / JPEG, Resolution, FPS, Bitrate, GOP, Quality.
  - Imaging settings: Brightness, Contrast, Saturation, Sharpness, IR/Night Vision (`AUTO` / `ON` / `OFF`), WDR, BLC.
  - Device Hostname, OSD text, Live Snapshot preview, RTSP stream URLs, Sync Time with phone, Reboot.
- **Technician Tools**
  - IP/Port reachability checker, Free Static IP Finder, Brand RTSP URL Generator, CCTV Ports Reference.

## Build APK Locally

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

APK output: `build/app/outputs/flutter-apk/app-release.apk`

## Download APK via GitHub Actions

Har push par (`main` branch) `.github/workflows/build-apk.yml` automatically:
1. `flutter analyze` aur `flutter test` run karta hai
2. Release APK build karta hai
3. **`CamConfig-Pro-release-apk`** artifact upload karta hai (**Actions** tab → latest run → **Artifacts** se download karein).
