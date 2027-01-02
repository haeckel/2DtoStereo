# Third-Party Notices & Licenses

2DtoStereo incorporates and builds upon the following open-source libraries, AI models, and Apple system frameworks. We express our sincere gratitude to their authors and contributors.

---

## 1. StereoCore (`stalign_src`)
- **Role**: Vintage tone & fading restoration, high-frequency texture-protected optical deblurring (`StereoDetailRestorer`), AI/hand-tint colorization (`StereoColorizer`), and stereoscopic window optimization.
- **Technology**: Utilizes Apple Accelerate / vImage and Core ML for on-device image restoration and colorization.

## 2. StereoStudioCore
- **Role**: Shared foundational Swift package for the StereoStudio Labs family (`2DtoStereo`, `ViewStereo`, `SplatStereo`, `DepthStereo`, `PanorStereo`), providing Dark-First studio UI components, cross-app AI model management (`StudioModelLocator` / `StudioDepthEngine` / `StudioDepthModelDownloader`), Metal DIBR & LaMa clean-plate generation (`StudioCleanPlateGenerator`), MV-HEVC Spatial Photo / Spatial Video export, inter-app handoff (`StudioHandoff`), and auto-update support.

## 3. DDColor (Dual Decoders Colorization)
- **Authors**: Xiaoyang Kang, Tao Yang, Wenqi Ouyang, Peiran Ren, Lingzhi Li, Xuansong Xie (DAMO Academy, Alibaba Group, ICCV 2023)
- **Role**: On-demand shared monochrome photo and video AI colorization (`DDColor-Large FP16` and `DDColor-Tiny-CoreML`, stored under `~/Library/Application Support/StereoStudio/Models/`).
- **Source**: [https://github.com/piddnad/DDColor](https://github.com/piddnad/DDColor)
- **Core ML Package (Large FP16)**: [https://github.com/haeckel/StereoStudio-Models](https://github.com/haeckel/StereoStudio-Models) (On-demand GitHub Releases distribution)
- **Core ML Package (Tiny)**: [https://huggingface.co/mlboydaisuke/DDColor-Tiny-CoreML](https://huggingface.co/mlboydaisuke/DDColor-Tiny-CoreML) (Core ML conversion by Daisuke Majima)
- **License**: Apache License, Version 2.0 ([http://www.apache.org/licenses/LICENSE-2.0](http://www.apache.org/licenses/LICENSE-2.0))

## 4. NAFNet (Nonlinear Activation Free Network)
- **Authors**: Liangyu Chen, Xiaojie Chu, Xiangyu Zhang, Jian Sun (MEGVII Technology, ECCV 2022)
- **Role**: Structure-preserving, non-GAN optical deblurring and vintage focus restoration (`NAFNetDeblur` / NAFNet-GoPro).
- **Source**: [https://github.com/megvii-research/NAFNet](https://github.com/megvii-research/NAFNet)
- **License**: MIT License ([https://opensource.org/licenses/MIT](https://opensource.org/licenses/MIT))

## 5. LaMa (Large Mask Inpainting)
- **Authors**: Roman Suvorov, Elizaveta Logacheva, Anton Mashikhin, Anastasia Remizova, Arsenii Ashukha, Aleksei Silvestrov, Naejin Kong, Harshith Goka, Kiwoong Park, Victor Lempitsky (Samsung AI Center, WACV 2022)
- **Role**: Fast Fourier Convolution (FFC) background clean-plate inpainting for disocclusion filling behind foreground edges during 2D-to-3D DIBR synthesis (`LaMa.mlpackage`).
- **Source**: [https://github.com/advimman/lama](https://github.com/advimman/lama)
- **Core ML Package**: [https://huggingface.co/mlboydaisuke/LaMa-CoreML](https://huggingface.co/mlboydaisuke/LaMa-CoreML) (Core ML conversion by Daisuke Majima)
- **License**: Apache License, Version 2.0 ([http://www.apache.org/licenses/LICENSE-2.0](http://www.apache.org/licenses/LICENSE-2.0))

## 6. Monocular Depth Estimation Models (On-Demand Shared Core ML Engines)

2DtoStereo downloads and shares the following optional Core ML monocular depth models across StereoStudio Labs apps via `~/Library/Application Support/StereoStudio/Models/`:

- **Apple Depth Pro & Apple Depth Pro 2 (Small / Base / Large / H+ — `depthpro2-{s,b,l,h}_w4.mlpackage`, Multi-function `res_854x480` / `res_1280x720`)**
  - **Source**: [https://github.com/apple/ml-depth-pro](https://github.com/apple/ml-depth-pro) / [https://github.com/apple-aiml-research/ml-depth-pro-2](https://github.com/apple-aiml-research/ml-depth-pro-2) / [https://huggingface.co/apple/DepthPro2-coreml](https://huggingface.co/apple/DepthPro2-coreml)
  - **License**: Apple Machine Learning Research Model License Agreement (Apple AMLR — Non-commercial / Research Purposes only; user-initiated on-demand download, not bundled)
- **MoGe-2 (ViT-B Normal / ViT-L Normal)**
  - **Authors**: Microsoft Research
  - **Source**: [https://github.com/microsoft/MoGe](https://github.com/microsoft/MoGe)
  - **Core ML Packages**: [https://huggingface.co/mlboydaisuke/MoGe-2-ViT-B-CoreML](https://huggingface.co/mlboydaisuke/MoGe-2-ViT-B-CoreML), [https://huggingface.co/Kaziko/moge-2-vitl-normal-coreml](https://huggingface.co/Kaziko/moge-2-vitl-normal-coreml)
  - **License**: MIT License ([https://opensource.org/licenses/MIT](https://opensource.org/licenses/MIT))
- **Depth Anything 3 (`DA3Mono-Large`)**
  - **Authors**: ByteDance Seed
  - **Source**: [https://github.com/ByteDance-Seed/Depth-Anything-3](https://github.com/ByteDance-Seed/Depth-Anything-3)
  - **Core ML Package**: [https://huggingface.co/sdkv2/DepthAnythingV3Mono-CoreML](https://huggingface.co/sdkv2/DepthAnythingV3Mono-CoreML)
  - **License**: Apache License, Version 2.0 ([http://www.apache.org/licenses/LICENSE-2.0](http://www.apache.org/licenses/LICENSE-2.0))
- **Depth Anything V2 (Small / Large)**
  - **Source**: [https://github.com/DepthAnything/Depth-Anything-V2](https://github.com/DepthAnything/Depth-Anything-V2)
  - **Depth Anything V2 Small**: Apache License, Version 2.0 — Core ML Package: [https://huggingface.co/apple/coreml-depth-anything-v2-small](https://huggingface.co/apple/coreml-depth-anything-v2-small)
  - **Depth Anything V2 Large**: Creative Commons Attribution-NonCommercial 4.0 International (CC-BY-NC-4.0) — Core ML Package: [https://huggingface.co/LloydAI/DepthAnything_v2-Large-CoreML](https://huggingface.co/LloydAI/DepthAnything_v2-Large-CoreML)

## 7. Apple Frameworks
- **Core ML & Apple Neural Engine / Metal**: Hardware-accelerated on-device depth estimation, DIBR forward Z-buffer warping, optical deblurring, and colorization.
- **Vision Framework**: Fallback neural depth estimation and attention-based saliency analysis for stereoscopic window ergonomics.
- **Accelerate (vImage / LAPACK)**: High-speed color space conversion and image processing.
- **ImageIO, VideoToolbox & AVFoundation**: Native MV-HEVC Spatial Photo / Spatial Video encoding, 10-bit HLG HDR preservation, and MPO multi-picture stereo container export.
- **SwiftUI & AppKit**: Native macOS Dark-First studio interface.
