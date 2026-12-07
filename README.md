# SteadyStudio

An all-in-one iPhone camera app for the **Hohem iSteady X3 SE** gimbal —
a blend of *Blackmagic Camera* + *Final Cut Camera* + *Hohem Joy* + gimbal control.

> **Status:** Milestone 1 (foundation) — camera engine, manual controls, HUD, cloud CI.

---

## Why the project is structured this way

A native iOS app **must** be compiled and signed with **Xcode on macOS**. This
repository is authored on Windows, so the Xcode project is **generated from
`project.yml` using [XcodeGen](https://github.com/yonaskolb/XcodeGen)**. That keeps
the project file reproducible and lets CI build it on a macOS runner.

---

## Requirements

- **macOS** with **Xcode 15+** (only needed to build/run on a device; the code lives here).
- Homebrew (for XcodeGen).
- For installing on your own iPhone: an Apple ID (free) or an Apple Developer account (paid).

---

## Build locally (on a Mac)

```bash
brew install xcodegen
xcodegen generate
open SteadyStudio.xcodeproj
```

Then select your iPhone and run. For a free Apple ID, set your team under
*Signing & Capabilities* and trust the developer profile on the device.

## Build in the cloud (GitHub Actions)

Push to the `main` branch — the workflow in
[.github/workflows/build.yml](.github/workflows/build.yml) installs XcodeGen,
generates the project, and builds for the iOS Simulator (no signing required).

---

## Project structure

```
SteadyStudio/
├── project.yml                     # XcodeGen spec (source of truth)
├── .github/workflows/build.yml     # Cloud build
├── PLAN.md                         # Full product + technical plan
└── SteadyStudio/
    ├── Info.plist
    ├── App/SteadyStudioApp.swift
    ├── CameraEngine/CameraEngine.swift   # AVCaptureSession + manual controls
    ├── Monitoring/                       # Peaking, zebra, false color, histogram
    │   ├── MonitoringSettings.swift
    │   ├── FrameProcessor.swift
    │   ├── MonitoringController.swift
    │   └── VideoPreviewRenderView.swift
    └── UI/
        ├── CameraPreviewView.swift
        └── CameraScreen.swift            # Blackmagic-style HUD
```

## Roadmap

- [x] **M0 — Foundation:** XcodeGen project, cloud CI, capture engine, HUD.
- [x] **M1 — Camera core:** recording, photo capture, camera switching.
- [x] **M2a — Monitoring:** grid, histogram, focus peaking, zebra, false color.
- [ ] **M2b — Color:** LOG recording + LUT preview.
- [ ] **M3 — Gimbal:** BLE discovery + connect + follow modes.
- [ ] **M4 — Intelligence:** tracking + timelapse/panorama/inception.
- [ ] **M5 — Production:** Final Cut-style library, external SSD, presets.

---

## Notes on the gimbal

Hohem does not publish a public SDK. Gimbal control is planned via
`CoreBluetooth` (BLE) in a dedicated `GimbalControl` module, using the BLE
protocol of the iSteady X3 SE. This is the hardest part and will be validated on
a real device.
