# 2DtoStereo 🌌👓

[![Version](https://img.shields.io/badge/version-0.1.0-38BDF8.svg)](https://2dtostereo.p-media.jp/)
[![Platform](https://img.shields.io/badge/platform-macOS%2014.0+-lightgrey.svg)](https://apple.co/macos)
[![Technology](https://img.shields.io/badge/tech-2D%E2%86%923D%20%7C%20LaMa%20DIBR%20%7C%20Depth%20Pro%202%20Stateful%20%7C%20MV--HEVC-2E90FA.svg)](https://2dtostereo.p-media.jp/)

**2DtoStereo** is a native macOS Apple Silicon studio application dedicated to transforming standard **2D photographs and 2D videos** into comfortable, high-fidelity stereoscopic 3D media—including **Apple Vision Pro Spatial Photos (HEIC) and Spatial Videos (MV-HEVC)**, Side-by-Side (SBS), Dubois / Color / Gray Anaglyph, Polarized, MPO, and 16-bit Depth / RGB+D.

Built as the dedicated 2D-to-3D conversion studio in the **StereoStudio Labs** family (alongside **ViewStereo**, **SplatStereo**, **DepthStereo**, and **PanorStereo**), **2DtoStereo** shares all 9 Core ML depth engines via `StereoStudioCore` with zero duplicate model storage.

---

## 🚀 Key Features

- **🧠 9 On-Device Core ML Depth Engines (Cross-App Shared)**: Apple Depth Pro 2 (Small / Base / Large), Apple Depth Pro, MoGe-2 (ViT-B / ViT-L), Depth Anything 3, and Depth Anything V2 (Large / Small).
- **⚡️ LaMa AI Clean-Plate Metal DIBR**: Forward Z-buffer Metal warping with LaMa background clean-plate inpainting and automatic occlusion border cropping.
- **🎬 Stateful Video 2D→3D & Spatial Video (MV-HEVC)**: Apple Depth Pro 2 `MLState` temporal propagation, scene cut detection, EMA temporal smoothing, depth range lock, 10-bit HLG HDR preservation, and existing SBS 3D video single-eye salvage.
- **📦 Unified Photo & Video Batch Queue**: Convert mixed folders or multi-selected **2D photos and 2D videos** in a single sequential queue with per-item recipe persistence, progress tracking, cancellation, and automatic `2DtoStereo_Output` exclusion.
- **🎞️ Photo Restoration, NAFNet Deblur & DDColor AI Colorization**: Restore faded prints, invert scanned film negatives, enhance optical sharpness with on-device NAFNet-GoPro, and colorize monochrome photos with DDColor in a unified `Restore & Colorize` tab.
- **👀 8 Real-Time Preview Modes & Full-Screen Stereo Slideshow**: `SBS`, `LR/RL`, `Dubois`, `Color Anaglyph`, `Gray Anaglyph`, `Polarized`, `2D`, and `Depth Map` (`⌘1`–`⌘8`), plus external 3D display slideshow (`⌥⌘S`).
- **🔗 Non-Destructive Library (`.2dslib`), Sidecars (`.tstereo`), Spatial Delivery & Send to Studio**: Save edits non-destructively, deliver spatial photos directly to Apple Photos, or hand off 16-bit RGB+D packages to SplatStereo / DepthStereo / PanorStereo / ViewStereo.

---

## 🛠️ Build & Test

```bash
# Run unit tests
swift test

# Build release binary and assemble codesigned 2DtoStereo.app
./build_app.sh release
```

© 2026 StereoStudio Labs / P-Media. All rights reserved.
