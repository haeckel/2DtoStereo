import CoreGraphics
import CoreML
import Foundation
import StereoCore
import StereoStudioCore

/// 2DtoStereo 向け AI 深度推定 ＆ DIBR 2D→3D シンセサイザー
/// コアの Core ML 深度推定・動画セッション・LaMa Clean-Plate Metal DIBR は `StereoStudioCore.StudioVideoDepthSynthesizer` に委譲する。
public final class TwoDToStereoDepthSynthesizer: @unchecked Sendable {
    public static let shared = TwoDToStereoDepthSynthesizer()
    private let core = StudioVideoDepthSynthesizer.shared
    public static let appFolderName = "2DtoStereo"

    private init() {}

    public typealias DepthEngineType = StudioVideoDepthSynthesizer.DepthEngineType
    public typealias RawVideoDepthFrame = StudioVideoDepthSynthesizer.RawVideoDepthFrame

    // MARK: - Memory Management

    /// 深度モデル・LaMa クリーンプレート・DDColor・NAFNet の Core ML キャッシュを一括解放する
    public func releaseCachedModels() {
        core.releaseCachedModels()
        StereoVintageRestorationEngine.releaseCachedModels()
    }

    // MARK: - Model Resolution

    public func resolveDepthModelURL() -> (url: URL, engine: DepthEngineType)? {
        core.resolveDepthModelURL(preferredAppFolder: Self.appFolderName)
    }

    public func resolveDepthModelURL(
        preferredEngine: StudioDepthEngine
    ) -> (url: URL, engine: StudioDepthEngine, isFallback: Bool)? {
        core.resolveDepthModelURL(preferredEngine: preferredEngine, preferredAppFolder: Self.appFolderName)
    }

    public var hasAnyCoreMLDepthModel: Bool {
        resolveDepthModelURL() != nil
    }

    // MARK: - Disparity Estimation

    private static var configuredDepthPro2Resolution: StudioDepthPro2Resolution {
        UserDefaults.standard.bool(forKey: "T2S.depthPro2HighRes720p") ? .high720p : .standard480p
    }

    public func estimateDisparity(
        rgb: [UInt8],
        width: Int,
        height: Int,
        preferredEngine: StudioDepthEngine,
        releaseAfterInference: Bool
    ) -> (disparity: [Float], width: Int, height: Int, engineName: String, coreMLEngine: StudioDepthEngine?, elapsedMs: Double)? {
        core.estimateDisparity(
            rgb: rgb,
            width: width,
            height: height,
            preferredEngine: preferredEngine,
            releaseAfterInference: releaseAfterInference,
            preferredAppFolder: Self.appFolderName,
            depthPro2Resolution: Self.configuredDepthPro2Resolution
        )
    }

    public func estimateDisparity(
        cgImage: CGImage,
        preferredEngine: StudioDepthEngine,
        releaseAfterInference: Bool
    ) -> (disparity: [Float], width: Int, height: Int, engineName: String, coreMLEngine: StudioDepthEngine?, elapsedMs: Double) {
        core.estimateDisparity(
            cgImage: cgImage,
            preferredEngine: preferredEngine,
            releaseAfterInference: releaseAfterInference,
            preferredAppFolder: Self.appFolderName,
            depthPro2Resolution: Self.configuredDepthPro2Resolution
        )
    }

    public func prepareVideoEngine(
        preferredEngine: StudioDepthEngine
    ) -> (model: MLModel, engine: StudioDepthEngine, isFallback: Bool)? {
        core.prepareVideoEngine(preferredEngine: preferredEngine, preferredAppFolder: Self.appFolderName)
    }

    public func makeVideoInferenceState(for model: MLModel, engine: StudioDepthEngine) -> AnyObject? {
        core.makeVideoInferenceState(for: model, engine: engine)
    }

    public func estimateRawVideoDepth(
        cgImage: CGImage,
        prepared: (model: MLModel, engine: StudioDepthEngine, isFallback: Bool)?,
        externalState: AnyObject?
    ) -> RawVideoDepthFrame {
        core.estimateRawVideoDepth(cgImage: cgImage, prepared: prepared, externalState: externalState)
    }

    // MARK: - Sampling & DIBR Synthesis

    public static func sampleNormalizedDisparity(
        disparityMap: [Float],
        depthW: Int,
        depthH: Int,
        u: Float,
        v: Float,
        depthGamma: Double = 1.0,
        depthContrast: Double = 0.0
    ) -> Float {
        StudioVideoDepthSynthesizer.sampleNormalizedDisparity(
            disparityMap: disparityMap,
            depthW: depthW,
            depthH: depthH,
            u: u,
            v: v,
            depthGamma: depthGamma,
            depthContrast: depthContrast
        )
    }

    public func synthesizeStereoPair(
        baseRGB: [UInt8],
        width: Int,
        height: Int,
        disparityMap: [Float],
        depthW: Int,
        depthH: Int,
        targetDisparityPercent: Double = 3.0,
        depthGamma: Double = 1.0,
        depthContrast: Double = 0.0,
        focusRatio: Double = 0.75,
        useLaMaCleanPlate: Bool = true,
        autoCropBorders: Bool = true,
        highResCleanPlate: Bool = false,
        softEdgeUnmixing: Bool = true
    ) -> (leftRGB: [UInt8], rightRGB: [UInt8]) {
        core.synthesizeStereoPair(
            baseRGB: baseRGB,
            width: width,
            height: height,
            disparityMap: disparityMap,
            depthW: depthW,
            depthH: depthH,
            targetDisparityPercent: targetDisparityPercent,
            depthGamma: depthGamma,
            depthContrast: depthContrast,
            focusRatio: focusRatio,
            useLaMaCleanPlate: useLaMaCleanPlate,
            autoCropBorders: autoCropBorders,
            highResCleanPlate: highResCleanPlate,
            softEdgeUnmixing: softEdgeUnmixing
        )
    }

    /// 深度マップを視認性の高いカラーマップ RGB 画像へ変換（Turbo / Inferno 風サーマルグラデーション）
    public static func renderDepthHeatmapRGB(
        disparityMap: [Float],
        depthW: Int,
        depthH: Int,
        targetWidth outW: Int,
        targetHeight outH: Int,
        depthGamma: Double = 1.0
    ) -> [UInt8] {
        guard depthW > 0, depthH > 0, outW > 0, outH > 0, disparityMap.count >= depthW * depthH else {
            return [UInt8](repeating: 0, count: max(0, outW * outH * 3))
        }
        var out = [UInt8](repeating: 0, count: outW * outH * 3)
        let invW = 1.0 / Float(max(1, outW - 1))
        let invH = 1.0 / Float(max(1, outH - 1))
        for y in 0..<outH {
            let v = Float(y) * invH
            let rowOff = y * outW * 3
            for x in 0..<outW {
                let u = Float(x) * invW
                let d = max(0.0, min(1.0, sampleNormalizedDisparity(
                    disparityMap: disparityMap,
                    depthW: depthW,
                    depthH: depthH,
                    u: u,
                    v: v,
                    depthGamma: depthGamma
                )))
                let (r, g, b) = magmaLikeColor(d)
                let idx = rowOff + x * 3
                out[idx] = r
                out[idx + 1] = g
                out[idx + 2] = b
            }
        }
        return out
    }

    /// 0.0（遠景＝深い藍）〜 1.0（近景＝明るい白黄）の美しい擬似カラーマップ
    private static func magmaLikeColor(_ t: Float) -> (UInt8, UInt8, UInt8) {
        let stops: [(Float, Float, Float, Float)] = [
            (0.00, 0.03, 0.05, 0.16),
            (0.25, 0.14, 0.24, 0.62),
            (0.50, 0.15, 0.62, 0.85),
            (0.75, 0.96, 0.56, 0.22),
            (1.00, 0.99, 0.96, 0.78)
        ]
        let clamped = max(0.0, min(1.0, t))
        for i in 0..<(stops.count - 1) {
            let a = stops[i]
            let b = stops[i + 1]
            if clamped >= a.0 && clamped <= b.0 {
                let f = (clamped - a.0) / max(1e-5, b.0 - a.0)
                let r = a.1 + (b.1 - a.1) * f
                let g = a.2 + (b.2 - a.2) * f
                let bl = a.3 + (b.3 - a.3) * f
                return (
                    UInt8(max(0, min(255, Int((r * 255.0).rounded())))),
                    UInt8(max(0, min(255, Int((g * 255.0).rounded())))),
                    UInt8(max(0, min(255, Int((bl * 255.0).rounded()))))
                )
            }
        }
        return (252, 245, 199)
    }

    public static func createCGImage(from rgb: [UInt8], width: Int, height: Int) -> CGImage? {
        StudioVideoDepthSynthesizer.createCGImage(from: rgb, width: width, height: height)
    }

    public static func resizeRGB(_ rgb: [UInt8], width: Int, height: Int, targetWidth tw: Int, targetHeight th: Int) -> [UInt8] {
        StudioVideoDepthSynthesizer.resizeRGB(rgb, width: width, height: height, targetWidth: tw, targetHeight: th)
    }
}
