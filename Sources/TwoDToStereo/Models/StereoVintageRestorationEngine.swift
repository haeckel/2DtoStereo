import Foundation
import StereoCore

/// 2DtoStereo 向け 退色・階調復元、AI 鮮鋭化（NAFNetDeblur）、AI 彩色（StereoColorizer）統合エンジン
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

    /// 鮮鋭化（NAFNetDeblur）→ 退色・階調・プリントトーン復元 → 彩色（StereoColorizer）
    static func applyVintagePipeline(
        left: [UInt8],
        right: [UInt8],
        width: Int,
        height: Int,
        toneOptions: VintageRestorationOptions,
        detailOptions: StereoDetailRestorationOptions,
        colorOptions: StereoColorizationOptions = StereoColorizationOptions(),
        stageChanged: (@Sendable (String) -> Void)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) -> (left: [UInt8], right: [UInt8]) {
        var curL = left
        var curR = right
        let hasColor = !colorOptions.isIdentity
        var effectiveTone = toneOptions
        if hasColor {
            effectiveTone.printTone = .original
        }
        let hasDetail = !detailOptions.isIdentity
        let hasTone = !effectiveTone.isIdentity
        let totalSteps = (hasDetail ? 1 : 0) + (hasTone ? 1 : 0) + (hasColor ? 1 : 0)
        var currentStep = 0
        let isJa = Locale.preferredLanguages.first?.hasPrefix("ja") ?? true
        func nextStageLabel(_ ja: String, _ en: String) -> String {
            currentStep += 1
            let prefix = totalSteps > 1 ? "[\(currentStep)/\(totalSteps)] " : ""
            return prefix + (isJa ? ja : en)
        }

        let detailWeight = (toneOptions.isIdentity && !hasColor) ? 1.0 : (hasColor ? 0.55 : 0.85)

        if hasDetail {
            let deblurURL = resolveDeblurModelURL()
            stageChanged?(nextStageLabel(
                deblurURL != nil ? "鮮鋭感・ぼけを AI 復元中..." : "鮮鋭感を補正中...",
                deblurURL != nil ? "Restoring sharpness with AI..." : "Enhancing sharpness..."
            ))
            let detailed = StereoDetailRestorer.restorePair(
                leftRGB: curL,
                rightRGB: curR,
                width: width,
                height: height,
                options: detailOptions,
                modelURL: deblurURL,
                progress: { p in progress?(p * detailWeight) }
            )
            curL = detailed.left
            curR = detailed.right
        }
        if hasTone {
            stageChanged?(nextStageLabel("退色・階調を復元中...", "Restoring tone & fading..."))
            let toned = VintageToneRestorer.restorePair(
                leftRGB: curL,
                rightRGB: curR,
                width: width,
                height: height,
                options: effectiveTone
            )
            curL = toned.left
            curR = toned.right
            if !hasColor { progress?(1.0) }
        }
        if hasColor {
            stageChanged?(nextStageLabel("AI でカラー化（彩色）中...", "Colorizing with AI..."))
            let baseProg = detailOptions.isIdentity ? 0.15 : 0.60
            let colored = StereoColorizer.colorizePair(
                leftRGB: curL,
                rightRGB: curR,
                width: width,
                height: height,
                options: colorOptions,
                modelURL: resolveColorizerModelURL(),
                progress: { p in progress?(baseProg + p * (1.0 - baseProg)) }
            )
            curL = colored.left
            curR = colored.right
            progress?(1.0)
        }
        return (curL, curR)
    }
}
