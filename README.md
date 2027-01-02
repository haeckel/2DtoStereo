# 2DtoStereo 🌌👓

[![Version](https://img.shields.io/badge/version-0.3.1-38BDF8.svg)](https://2dtostereo.p-media.jp/)
[![Platform](https://img.shields.io/badge/platform-macOS%2027.0+-lightgrey.svg)](https://apple.co/macos)
[![Technology](https://img.shields.io/badge/tech-2D%E2%86%923D%20%7C%202--Layer%20LDI%20ROI%20LaMa%20%7C%20Depth%20Pro%202%20Stateful%20%7C%20MV--HEVC-2E90FA.svg)](https://2dtostereo.p-media.jp/)

**2DtoStereo** is a native macOS Apple Silicon studio application dedicated to transforming standard **2D photographs and 2D videos** into comfortable, high-fidelity stereoscopic 3D media—including **Apple Vision Pro Spatial Photos (HEIC) and Spatial Videos (MV-HEVC)**, Side-by-Side (SBS), Dubois / Color / Gray Anaglyph, Polarized, MPO, and 16-bit Depth / RGB+D.

Built as the dedicated 2D-to-3D conversion studio in the **StereoStudio Labs** family (alongside **ViewStereo**, **SplatStereo**, **DepthStereo**, and **PanorStereo**), **2DtoStereo** runs natively on **macOS 27.0+ (Apple Silicon)** and shares all 9 Core ML depth engines via `StereoStudioCore v1.1.0` with zero duplicate model storage. *(Users on macOS 14–26 can continue using the frozen final compatible release **`v0.2.3`** from the official website or GitHub Releases.)*

---

## 🚀 Key Features

### 👑 v0.3.1 New: Apple Depth Pro 2 H+ (Flagship) & High-Res 720p Multi-Function Inference
- **Apple Depth Pro 2 H+（最高峰）対応**: 共有 `StereoStudioCore` を通じて最上位モデル `Depth Pro 2 H+`（`depthpro2-h_w4.mlpackage` / Apple AMLR 非商用・研究目的）を追加し、単眼深度エンジン全 10 種体制へ拡張しました。
- **高精細 720p 推論 (`res_1280x720`) トグル**: Depth Pro 2 系（S / B / L / H+）で静止画・動画とも 480p / 720p を切り替え可能になりました（非対応時は自動的に 480p へ安全フォールバック）。

### 🌟 v0.3.0 New: 2-Layer LDI Soft-Edge Color Unmixing, `highResTileMode` ROI LaMa & macOS 27.0+ Native Foundation
- **2 層 LDI ソフト境界 Color Unmixing ＆ `highResTileMode` ROI LaMa**: 静止画 2D→3D 合成において `StereoStudioCore v1.1.0` のソフト境界 Color Unmixing と高解像度 ROI LaMa クリーンプレート生成を有効化し、前景エッジの色にじみ（ハロー）抑制とディソクルージョン領域の精緻な補完を実現しました。
- **`macOS 27.0+` ネイティブ基盤統一（`Edition: 2026.12 · macOS 27 Native`）**: 最小要件を `macOS 27.0+`（Apple Silicon）へ統一し、OS 要件ガード付きの専用自動アップデートチャネル（`update-macos27.json`）へ移行しました。

### 🎯 v0.2.3 New: 16-bit RGB+D Export, 1px Alignment Fix & StereoStudioCore Sync
- **RGB+D 書き出しの 16-bit 化 ＆ 座標整合**: RGB+D 書き出しを 16-bit（`composeRGBD16BitSideBySidePNG`）へアップグレードし、カラーと深度が同解像度時の 1px 座標ズレを解消しました。
- **最新 `StereoStudioCore` 同期 ＆ ローカライズ整理**: 最新 `StereoStudioCore` へ同期し、日英ローカライズファイルの重複キーを解消しました。

### 📖 v0.2.2 New: Bilingual In-App Help Switcher & Expanded Documentation (`StudioDocumentationSupport`)
- **アプリ内ヘルプの日英言語ピッカー ＆ 言語連動オンラインマニュアル**: `StereoStudioCore` の `StudioDocumentationSupport` により、ヘルプウィンドウ内の日英切替ピッカー・オンラインマニュアルボタン・ヘルプメニュー導線を統一。
- **日英ヘルプ・ドキュメント拡充**: アプリ内ヘルプ（日英）およびオンラインマニュアルを v0.2.x 最新仕様に合わせて拡充・同期。

### 🔧 v0.2.1: Startup Auto-Update Check Fix
- **起動時自動アップデート確認の修正**: アプリ起動時に `StudioUpdateManager.shared.checkForUpdates()` が自動実行されるよう修正し、新バージョン公開時に自動で更新通知が表示されるようにしました。

### ✨ v0.2.0 New: 2026.12 Shared Model Hub Milestone (`StereoStudioCore v1.0.0`)
- **全 5 アプリ共通 AI モデルハブ統合**: 共通保存先 `~/Library/Application Support/StereoStudio/Models/`（深度 9 種＋補助 3 種）および `StereoStudioCore v1.0.0` マイルストーン基盤へ完全統合。
- **超軽量 2D→3D スタジオの集大成**: 超軽量化（970 MB → 79 MB）・DDColor-Large FP16 オンデマンド共有・AI 彩色 2 モード刷新・補助モデル管理 UI・インスペクタ導入導線を正式マイナーマイルストーンとして集大成し、About 画面に共通エディション名（`2026.12 · Shared Model Hub`）を表示。

### ✨ v0.1.2 New: Ultra-Light Bundle (970 MB → 79 MB), Shared AI Model Manager & Revamped 2-Mode AI Colorization
- **📦 アプリ容量の大幅削減（970 MB → 79 MB）**: 同梱していた `DDColor-Large` を実機検証済み FP16 版（サイズ半減・約 1.35〜1.46 倍高速・知覚無劣化）として GitHub Releases（`haeckel/StereoStudio-Models`）からのオンデマンド導入へ移行し、リソース重複も整理。
- **🧠 全 5 アプリ共通 AI モデル管理**: `~/Library/Application Support/StereoStudio/Models/` を既定保存先とし、深度 9 種＋補助 3 種（`DDColor-Large FP16` / `DDColor Tiny` / `LaMa`）をアプリ間で重複なく共有。1 クリック取得／削除・一括メモリ解放・補助モデル管理 UI・インスペクタ導入導線を追加。
- **🎨 AI 彩色 2 モードの表現刷新**: `Natural Full Color (AI)` に暗部クロマガード（低輝度マゼンタ／青紫暴走抑制）を追加し、`1890s Hand-Tinted (Watercolor)` を透明水彩ウォッシュ・暗部/明部透明抜け・鶏卵紙温かみ連動へ刷新（`Warmth` は 1890s 専用化）。

### v0.1.1: Video AI Colorization (Motion-Adaptive EMA), 3-Stage Monocular Pipeline & 3-Tab UI
- **🎬 動画 AI 彩色・ネガポジ反転・NAFNet 正式対応 & 動き適応時間クロマ EMA**: 動画 2D→3D 変換時に DDColor AI 彩色・ネガポジ反転・NAFNet 光学デブラーを正式サポートし、動き適応型時間クロマ EMA 平滑化で色チラつきとゴーストを抑制。
- **⚡️ 単眼ファースト 3 段キャッシュパイプライン & 復元前立体比較**: 単眼側で復元・彩色を行ってから DIBR 合成する 3 段キャッシュ構成・復元前立体比較・動画ガードレールを実装。
- **🧩 3 タブ純化・UI 統一**: 台紙 UI を撤去して 3 タブ構成へ純化し、ウェルカム画面・右寄せインスペクターツールバー・光学レチクル背景を統一。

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
