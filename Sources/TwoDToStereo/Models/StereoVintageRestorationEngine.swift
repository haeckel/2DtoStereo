import Foundation
import StereoCore

/// 2DtoStereo 向け 単眼ファースト退色・階調復元、AI 鮮鋭化（NAFNetDeblur）、AI 彩色（StereoColorizer）統合エンジン
enum StereoVintageRestorationEngine {

    static var isCoreMLDeblurAvailable: Bool {
        resolveDeblurModelURL() != nil
    }

    static var isCoreMLColorizerAvailable: Bool {
        resolveColorizerModelURL() != nil
    }

    static func resolveDeblurModelURL() -> URL? {
        if let u = Bundle.twoDToStereoResourceURL(forResource: "NAFNetDeblur", withExtension: "mlmodelc") { return u }
        if let u = Bundle.twoDToStereoResourceURL(forResource: "NAFNetDeblur", withExtension: "mlpackage") { return u }
        return nil
    }

    static func resolveColorizerModelURL() -> URL? {
        if let u = Bundle.twoDToStereoResourceURL(forResource: "StereoColorizer", withExtension: "mlmodelc") { return u }
        if let u = Bundle.twoDToStereoResourceURL(forResource: "StereoColorizer", withExtension: "mlpackage") { return u }
        return nil
    }

    /// 動画フレーム向けの安全ガードレール：
    /// フレーム間の露出ポンピング（Auto-Level）やタイル明滅（CLAHE）を防ぐため、
    /// 動画再生・書き出しでは固定 256 段階 LUT の `printTone` のみを許可する。
    static func sanitizedVideoToneOptions(_ toneOptions: VintageRestorationOptions) -> VintageRestorationOptions {
        VintageRestorationOptions(
            autoLevelStrength: 0.0,
            localContrastStrength: 0.0,
            printTone: toneOptions.printTone
        )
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
