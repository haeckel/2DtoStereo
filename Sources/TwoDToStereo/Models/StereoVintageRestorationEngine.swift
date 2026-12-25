import Foundation
import StereoCore
import StereoStudioCore

/// 動画 AI 彩色（DDColor）向け 動き適応・時間クロマ平滑化（Motion-Adaptive Temporal Chroma EMA）
/// - 静止背景（輝度差 `|Y_curr - Y_prev|` が小さい領域）は前フレームのクロマを強めに EMA ブレンドして色フリッカーを抑制
/// - 動体領域（輝度差が大きい領域）は現在フレームのクロマを優先して残像（ゴースト）を防止
/// - シーンカット検出時・シーク時・解像度変化時・セッション終了時は履歴を即座にリセット
final class VideoTemporalChromaSmoother: @unchecked Sendable {
    private let lock = NSLock()
    private var prevWidth: Int = 0
    private var prevHeight: Int = 0
    private var prevLuma: [Float] = []
    private var prevDR: [Float] = []
    private var prevDG: [Float] = []
    private var prevDB: [Float] = []

    /// 履歴バッファをクリア（シーンカット・シーク・セッション終了時に必ず呼ぶ）
    func reset() {
        lock.lock()
        defer { lock.unlock() }
        prevWidth = 0
        prevHeight = 0
        prevLuma.removeAll(keepingCapacity: false)
        prevDR.removeAll(keepingCapacity: false)
        prevDG.removeAll(keepingCapacity: false)
        prevDB.removeAll(keepingCapacity: false)
    }

    var hasHistory: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !prevLuma.isEmpty
    }

    /// 彩色済み RGB8 フレームに対し、動き適応の時間クロマ平滑化を適用する。
    /// 輝度（Y）は現在フレームを 100% 厳密に保持し、クロマ残差 `(R-Y, G-Y, B-Y)` のみを適応 EMA ブレンドする。
    func smooth(
        colorizedRGB: [UInt8],
        width: Int,
        height: Int,
        temporalSmoothing: Double,
        isSceneCut: Bool
    ) -> [UInt8] {
        let count = width * height
        guard width > 0, height > 0, colorizedRGB.count >= count * 3 else {
            return colorizedRGB
        }

        lock.lock()
        defer { lock.unlock() }

        let baseAlpha = Float(min(0.88, max(0.0, temporalSmoothing * 0.90)))
        let needReset = isSceneCut || prevWidth != width || prevHeight != height || prevLuma.count != count

        if needReset || baseAlpha <= 1e-4 {
            var newLuma = [Float](repeating: 0, count: count)
            var newDR = [Float](repeating: 0, count: count)
            var newDG = [Float](repeating: 0, count: count)
            var newDB = [Float](repeating: 0, count: count)
            for i in 0..<count {
                let p = i * 3
                let r = Float(colorizedRGB[p])
                let g = Float(colorizedRGB[p + 1])
                let b = Float(colorizedRGB[p + 2])
                let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
                newLuma[i] = y
                newDR[i] = r - y
                newDG[i] = g - y
                newDB[i] = b - y
            }
            prevWidth = width
            prevHeight = height
            prevLuma = newLuma
            prevDR = newDR
            prevDG = newDG
            prevDB = newDB
            return colorizedRGB
        }

        // 動き適応しきい値（8-bit 輝度差 [0...255]）
        // ΔY <= 6: 静止背景（最大平滑化）, ΔY >= 28: 動体（現在フレーム 100% 優先でゴースト抑制）
        let staticThreshold: Float = 6.0
        let motionThreshold: Float = 28.0
        let invSpan: Float = 1.0 / (motionThreshold - staticThreshold)

        var out = [UInt8](repeating: 0, count: count * 3)
        for i in 0..<count {
            let p = i * 3
            let r = Float(colorizedRGB[p])
            let g = Float(colorizedRGB[p + 1])
            let b = Float(colorizedRGB[p + 2])
            let yCurr = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let drCurr = r - yCurr
            let dgCurr = g - yCurr
            let dbCurr = b - yCurr

            let dy = abs(yCurr - prevLuma[i])
            let staticWeight: Float
            if dy <= staticThreshold {
                staticWeight = 1.0
            } else if dy >= motionThreshold {
                staticWeight = 0.0
            } else {
                let t = (dy - staticThreshold) * invSpan
                staticWeight = 1.0 - (t * t * (3.0 - 2.0 * t))
            }

            let alphaPrev = baseAlpha * staticWeight
            let alphaCurr = 1.0 - alphaPrev

            let drOut = alphaPrev * prevDR[i] + alphaCurr * drCurr
            let dgOut = alphaPrev * prevDG[i] + alphaCurr * dgCurr
            let dbOut = alphaPrev * prevDB[i] + alphaCurr * dbCurr

            prevLuma[i] = yCurr
            prevDR[i] = drOut
            prevDG[i] = dgOut
            prevDB[i] = dbOut

            out[p]     = UInt8(min(255, max(0, Int((yCurr + drOut).rounded()))))
            out[p + 1] = UInt8(min(255, max(0, Int((yCurr + dgOut).rounded()))))
            out[p + 2] = UInt8(min(255, max(0, Int((yCurr + dbOut).rounded()))))
        }
        return out
    }
}

/// 2DtoStereo 向け 単眼ファースト退色・階調復元、AI 鮮鋭化（NAFNetDeblur）、AI 彩色（StereoColorizer）統合エンジン
enum StereoVintageRestorationEngine {

    struct VideoSanitizedOptions: Equatable, Sendable {
        let toneOptions: VintageRestorationOptions
        let detailOptions: StereoDetailRestorationOptions
        let colorOptions: StereoColorizationOptions
    }

    struct ResolvedColorizerModel: Equatable, Sendable {
        let url: URL
        let model: StudioAuxiliaryModel?
        let ownerFolder: String?
    }

    static var isCoreMLDeblurAvailable: Bool {
        resolveDeblurModelURL() != nil
    }

    static var isCoreMLColorizerAvailable: Bool {
        resolveColorizerModel() != nil
    }

    /// キャッシュ済みの復元・彩色 Core ML モデル（NAFNetDeblur / StereoColorizer）をメモリから一括解放する
    static func releaseCachedModels() {
        StereoColorizer.releaseCachedModel()
        StereoDetailRestorer.releaseCachedModel()
    }

    static func resolveDeblurModelURL() -> URL? {
        if let u = Bundle.twoDToStereoResourceURL(forResource: "NAFNetDeblur", withExtension: "mlmodelc") { return u }
        if let u = Bundle.twoDToStereoResourceURL(forResource: "NAFNetDeblur", withExtension: "mlpackage") { return u }
        return nil
    }

    /// AI 彩色モデルを探索する。
    /// 優先順位: `StudioModelLocator` 共有フォルダ（優先設定モデル → 他方の DDColor モデルへ自動フォールバック）→ `Bundle.main`（後方互換）
    static func resolveColorizerModel(
        preferred: StudioAuxiliaryModel = TwoDToStereoSettings.shared.preferredColorizerModel,
        overrideAppSupportBaseURL: URL? = nil,
        includeBundleFallback: Bool = true
    ) -> ResolvedColorizerModel? {
        let primary: StudioAuxiliaryModel = preferred.isColorizerModel ? preferred : .ddColorLarge
        let secondary: StudioAuxiliaryModel = (primary == .ddColorLarge) ? .ddColorTiny : .ddColorLarge

        for candidate in [primary, secondary] {
            if let hit = candidate.locateInstalledModel(
                preferredAppFolder: TwoDToStereoDepthSynthesizer.appFolderName,
                overrideAppSupportBaseURL: overrideAppSupportBaseURL
            ) {
                return ResolvedColorizerModel(url: hit.url, model: candidate, ownerFolder: hit.ownerFolder)
            }
        }

        if includeBundleFallback {
            if let u = Bundle.twoDToStereoResourceURL(forResource: "StereoColorizer", withExtension: "mlmodelc") {
                return ResolvedColorizerModel(url: u, model: .ddColorLarge, ownerFolder: nil)
            }
            if let u = Bundle.twoDToStereoResourceURL(forResource: "StereoColorizer", withExtension: "mlpackage") {
                return ResolvedColorizerModel(url: u, model: .ddColorLarge, ownerFolder: nil)
            }
        }
        return nil
    }

    static func resolveColorizerModelURL() -> URL? {
        resolveColorizerModel()?.url
    }

    /// 動画フレーム向けのトーン安全ガードレール：
    /// 毎フレームのヒストグラム再計算による露出ポンピング（Auto-Level）とタイル明滅（CLAHE）のみを除外し、
    /// 固定 256 段階 LUT の `printTone` をそのまま維持する。
    static func sanitizedVideoToneOptions(_ toneOptions: VintageRestorationOptions) -> VintageRestorationOptions {
        VintageRestorationOptions(
            autoLevelStrength: 0.0,
            localContrastStrength: 0.0,
            printTone: toneOptions.printTone
        )
    }

    /// 動画モードでの復元・鮮鋭化・AI 彩色オプションを整理する：
    /// - `Auto-Level` / `CLAHE` のみ除外（露出ポンピング防止）
    /// - `Print Tone`・`DDColor AI 彩色` は動画でも常時有効
    /// - `NAFNet 光学デブラー` は停止/シーク中プレビューおよび動画書き出し・バッチで有効（ライブ再生中のみフレームレート維持のためスキップ）
    static func sanitizedVideoOptions(
        toneOptions: VintageRestorationOptions,
        detailOptions: StereoDetailRestorationOptions,
        colorOptions: StereoColorizationOptions,
        isLivePlayback: Bool
    ) -> VideoSanitizedOptions {
        let safeTone = sanitizedVideoToneOptions(toneOptions)
        let safeDetail = isLivePlayback ? StereoDetailRestorationOptions() : detailOptions
        var safeColor = colorOptions
        safeColor.mode = colorOptions.mode.sanitizedFor2DToStereo
        return VideoSanitizedOptions(
            toneOptions: safeTone,
            detailOptions: safeDetail,
            colorOptions: safeColor
        )
    }

    /// 動画単眼フレーム向け Stage 2 統合パイプライン（単眼ファースト + Motion-Adaptive Temporal Chroma EMA）
    static func applyVideoMonoPipeline(
        stage0RGB: [UInt8],
        width: Int,
        height: Int,
        toneOptions: VintageRestorationOptions,
        detailOptions: StereoDetailRestorationOptions,
        colorOptions: StereoColorizationOptions,
        isLivePlayback: Bool,
        chromaSmoother: VideoTemporalChromaSmoother?,
        isSceneCut: Bool,
        temporalSmoothing: Double,
        useBundledCoreML: Bool = true
    ) -> [UInt8] {
        let safe = sanitizedVideoOptions(
            toneOptions: toneOptions,
            detailOptions: detailOptions,
            colorOptions: colorOptions,
            isLivePlayback: isLivePlayback
        )
        let hasColor = !safe.colorOptions.isIdentity
        let hasDetail = !safe.detailOptions.isIdentity
        let hasTone = !safe.toneOptions.isIdentity
        guard hasColor || hasDetail || hasTone else {
            chromaSmoother?.reset()
            return stage0RGB
        }

        let processed = applyMonoPipeline(
            rgb: stage0RGB,
            width: width,
            height: height,
            toneOptions: safe.toneOptions,
            detailOptions: safe.detailOptions,
            colorOptions: safe.colorOptions,
            useBundledCoreML: useBundledCoreML
        )

        if hasColor, let smoother = chromaSmoother {
            return smoother.smooth(
                colorizedRGB: processed,
                width: width,
                height: height,
                temporalSmoothing: temporalSmoothing,
                isSceneCut: isSceneCut
            )
        } else {
            chromaSmoother?.reset()
            return processed
        }
    }

    /// Stage 2（単眼ファースト）: 2D 単眼 RGB に対して 1 回だけ
    /// 鮮鋭化（NAFNetDeblur）→ 退色・階調・プリントトーン復元 → AI 彩色（DDColor）を適用する。
    /// L/R ペア合成前に 1 回だけ処理することで約 2 倍高速化し、左右の色一致を原理的に 100% 保証する。
    static func applyMonoPipeline(
        rgb: [UInt8],
        width: Int,
        height: Int,
        toneOptions: VintageRestorationOptions,
        detailOptions: StereoDetailRestorationOptions,
        colorOptions: StereoColorizationOptions = StereoColorizationOptions(),
        useBundledCoreML: Bool = true,
        stageChanged: (@Sendable (String) -> Void)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) -> [UInt8] {
        var cur = rgb
        var sanitizedColor = colorOptions
        sanitizedColor.mode = colorOptions.mode.sanitizedFor2DToStereo
        let hasColor = !sanitizedColor.isIdentity
        var effectiveTone = toneOptions
        if hasColor {
            effectiveTone.printTone = .original
        }
        let hasDetail = !detailOptions.isIdentity
        let hasTone = !effectiveTone.isIdentity
        guard hasDetail || hasTone || hasColor else {
            progress?(1.0)
            return cur
        }

        let totalSteps = (hasDetail ? 1 : 0) + (hasTone ? 1 : 0) + (hasColor ? 1 : 0)
        var currentStep = 0
        let isJa = Locale.preferredLanguages.first?.hasPrefix("ja") ?? true
        func nextStageLabel(_ ja: String, _ en: String) -> String {
            currentStep += 1
            let prefix = totalSteps > 1 ? "[\(currentStep)/\(totalSteps)] " : ""
            return prefix + (isJa ? ja : en)
        }

        let detailWeight = (!hasTone && !hasColor) ? 1.0 : (hasColor ? 0.55 : 0.85)

        if hasDetail {
            let deblurURL = useBundledCoreML ? resolveDeblurModelURL() : nil
            stageChanged?(nextStageLabel(
                deblurURL != nil ? "鮮鋭感・ぼけを AI 復元中..." : "鮮鋭感を補正中...",
                deblurURL != nil ? "Restoring sharpness with AI..." : "Enhancing sharpness..."
            ))
            let detailed = StereoDetailRestorer.restoreSingle(
                rgb: cur,
                width: width,
                height: height,
                options: detailOptions,
                modelURL: deblurURL,
                progress: { p in progress?(p * detailWeight) }
            )
            cur = detailed.rgb
        }
        if hasTone {
            stageChanged?(nextStageLabel("退色・階調を復元中...", "Restoring tone & fading..."))
            cur = VintageToneRestorer.restoreSingle(
                rgb: cur,
                width: width,
                height: height,
                options: effectiveTone
            )
            if !hasColor { progress?(1.0) }
        }
        if hasColor {
            stageChanged?(nextStageLabel("AI でカラー化（彩色）中...", "Colorizing with AI..."))
            let baseProg = detailOptions.isIdentity ? 0.15 : 0.60
            let colorURL = useBundledCoreML ? resolveColorizerModelURL() : nil
            let colored = StereoColorizer.colorizeSingle(
                rgb: cur,
                width: width,
                height: height,
                options: sanitizedColor,
                modelURL: colorURL,
                progress: { p in progress?(baseProg + p * (1.0 - baseProg)) }
            )
            cur = colored.rgb
            progress?(1.0)
        }
        return cur
    }
}
