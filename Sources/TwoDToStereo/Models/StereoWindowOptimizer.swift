import AppKit
import Foundation
import StereoCore

/// 2D→3D 深度マップからのステレオウィンドウ最適 focusRatio 算出・
/// エルゴノミクス診断・ゼロレイテンシドラッグプレビュー生成を担うステートレス演算エンジン
enum StereoWindowOptimizer {

    struct WindowErgonomicsResult: Sendable, Equatable {
        let hasWindowViolationRisk: Bool
        let requiresFloatingWindow: Bool
        let dispRangePct: Double
        let nearPct: Double
        let farPct: Double
    }

    struct FastDragPreviewResult {
        let image: NSImage?
        let ergonomics: WindowErgonomicsResult
        let estimatedFullCropWidth: Int
    }

    static func makeWindowOptimizationOptions(preserveArch: Bool = false) -> WindowOptimizationOptions {
        var opts = WindowOptimizationOptions()
        opts.edgeBandRatio = preserveArch ? 0.11 : 0.09
        opts.lambdaWindowViolation = 180.0
        opts.lambdaSaliency = 0.5
        opts.maxComfortRatio = preserveArch ? 0.040 : 0.045
        opts.lambdaNear = 120.0
        opts.lambdaFar = 120.0
        return opts
    }

    static func resolveWindowDecision(
        samples: [DisparitySample],
        width w: Double,
        height h: Double,
        preserveArch: Bool,
        options: WindowOptimizationOptions
    ) -> StereoWindowDecision {
        guard !samples.isEmpty, w > 16.0, h > 16.0 else {
            return StereoWindowDecision(
                optimalShiftX: 0.0,
                minShiftedParallax: 0.0,
                farShiftedParallax: 0.0,
                hasWindowViolationRisk: false,
                requiresFloatingWindow: false
            )
        }
        let maxShift = w * (preserveArch ? 0.025 : 0.06)
        func clampSafe(_ tx: Double) -> Double {
            min(maxShift, max(-maxShift, tx))
        }
        let solved = IntelligentStereoWindow.solveOptimalHorizontalShift(
            samples: samples,
            imageWidth: w,
            imageHeight: h,
            options: options
        )
        var tx = clampSafe(solved.optimalShiftX)
        let shifted = samples.map {
            DisparitySample(
                x: $0.x,
                y: $0.y,
                parallax: $0.parallax + tx,
                saliency: $0.saliency,
                foregroundWeight: $0.foregroundWeight
            )
        }
        let sortedP = shifted.map { $0.parallax }.sorted()
        let minP = sortedP.first ?? 0.0
        let farIdx = min(sortedP.count - 1, max(0, Int(Double(sortedP.count - 1) * 0.98)))
        let farP = sortedP.isEmpty ? 0.0 : sortedP[farIdx]

        let hardMaxFar = 0.050 * w
        if farP > hardMaxFar {
            tx = clampSafe(tx - (farP - hardMaxFar))
        }

        let leftEdge = w * options.edgeBandRatio
        let rightEdge = w * (1.0 - options.edgeBandRatio)
        let topEdge = h * options.edgeBandRatio
        let bottomEdge = h * (1.0 - options.edgeBandRatio)
        let violation = samples.contains {
            ($0.x <= leftEdge || $0.x >= rightEdge || $0.y <= topEdge || $0.y >= bottomEdge) && ($0.parallax + tx < -0.5)
        }
        let exceeds = (farP > options.maxComfortRatio * w + 0.5)
        return StereoWindowDecision(
            optimalShiftX: tx,
            minShiftedParallax: minP,
            farShiftedParallax: farP,
            hasWindowViolationRisk: violation,
            requiresFloatingWindow: violation || exceeds
        )
    }

    /// 2D→3D 深度マップから視差サンプルを抽出し、ウィンドウ違反を防ぐ最適 focusRatio を算出する
    static func computeDepthWindowSetup(
        disparityMap: [Float],
        depthW: Int,
        depthH: Int,
        imageWidth w: Int,
        imageHeight h: Int,
        targetDisparityPercent: Double,
        depthGamma: Double,
        saliencyMap: NormalizedFloatMap? = nil,
        useSaliency: Bool = true,
        preserveArch: Bool = false
    ) -> (focusRatio: Double, samples: [DisparitySample], hasWindowViolationRisk: Bool, requiresFloatingWindow: Bool, dispRangePct: Double, nearPct: Double, farPct: Double) {
        guard w > 0, h > 0, depthW > 0, depthH > 0, disparityMap.count >= depthW * depthH else {
            return (0.75, [], false, false, targetDisparityPercent, -targetDisparityPercent * 0.75, targetDisparityPercent * 0.25)
        }

        let maxBaselinePx = Double(w) * max(0.2, min(8.0, targetDisparityPercent)) / 100.0
        let baseFocus = 0.5
        let cols = 32
        let rows = 24
        var gridPoints: [(x: Double, y: Double, d: Double, sal: Double)] = []
        gridPoints.reserveCapacity(cols * rows)

        for gy in 0..<rows {
            let v = 0.01 + 0.98 * Double(gy) / Double(rows - 1)
            let py = v * Double(h)
            for gx in 0..<cols {
                let u = 0.01 + 0.98 * Double(gx) / Double(cols - 1)
                let px = u * Double(w)
                let d = Double(TwoDToStereoDepthSynthesizer.sampleNormalizedDisparity(
                    disparityMap: disparityMap,
                    depthW: depthW,
                    depthH: depthH,
                    u: Float(u),
                    v: Float(v),
                    depthGamma: depthGamma
                ))
                let rawSal = saliencyMap?.sample(atPixelX: px, pixelY: py, imageWidth: Double(w), imageHeight: Double(h)) ?? 0.5
                let sal = useSaliency ? max(0.05, rawSal) : 0.5
                gridPoints.append((px, py, d, sal))
            }
        }

        let baseSamples = gridPoints.map { pt in
            DisparitySample(
                x: pt.x,
                y: pt.y,
                parallax: -(pt.d - baseFocus) * maxBaselinePx,
                saliency: pt.sal,
                foregroundWeight: 0.7
            )
        }

        let winOpts = makeWindowOptimizationOptions(preserveArch: preserveArch)
        let solved = resolveWindowDecision(
            samples: baseSamples,
            width: Double(w),
            height: Double(h),
            preserveArch: preserveArch,
            options: winOpts
        )

        var optFocus = min(1.0, max(0.0, baseFocus + solved.optimalShiftX / max(1.0, maxBaselinePx)))

        let edgeRatio = winOpts.edgeBandRatio
        let leftEdge = Double(w) * edgeRatio
        let rightEdge = Double(w) * (1.0 - edgeRatio)
        let topEdge = Double(h) * edgeRatio
        let bottomEdge = Double(h) * (1.0 - edgeRatio)
        let safeTol = 0.5 / max(1.0, maxBaselinePx)
        for pt in gridPoints where (pt.x <= leftEdge || pt.x >= rightEdge || pt.y <= topEdge || pt.y >= bottomEdge) {
            if pt.d - optFocus > safeTol {
                optFocus = min(1.0, max(optFocus, pt.d))
            }
        }

        let finalSamples = gridPoints.map { pt in
            DisparitySample(
                x: pt.x,
                y: pt.y,
                parallax: -(pt.d - optFocus) * maxBaselinePx,
                saliency: pt.sal,
                foregroundWeight: 0.7
            )
        }

        let erg = evaluateWindowErgonomics(
            samples: finalSamples,
            shiftX: 0.0,
            imageWidth: Double(w),
            imageHeight: Double(h),
            cropWidth: w
        )
        return (optFocus, finalSamples, erg.hasWindowViolationRisk, erg.requiresFloatingWindow, erg.dispRangePct, erg.nearPct, erg.farPct)
    }

    static func makeDepthDisparitySamples(
        disparityMap: [Float],
        depthW: Int,
        depthH: Int,
        imageWidth w: Int,
        imageHeight h: Int,
        targetDisparityPercent: Double,
        depthGamma: Double,
        focusRatio: Double
    ) -> [DisparitySample] {
        guard w > 0, h > 0, depthW > 0, depthH > 0, disparityMap.count >= depthW * depthH else {
            return []
        }
        let maxBaselinePx = Double(w) * max(0.2, min(8.0, targetDisparityPercent)) / 100.0
        let cols = 16
        let rows = 12
        var samples: [DisparitySample] = []
        samples.reserveCapacity(cols * rows)
        for gy in 0..<rows {
            let v = 0.02 + 0.96 * Double(gy) / Double(rows - 1)
            let py = v * Double(h)
            for gx in 0..<cols {
                let u = 0.02 + 0.96 * Double(gx) / Double(cols - 1)
                let px = u * Double(w)
                let d = Double(TwoDToStereoDepthSynthesizer.sampleNormalizedDisparity(
                    disparityMap: disparityMap,
                    depthW: depthW,
                    depthH: depthH,
                    u: Float(u),
                    v: Float(v),
                    depthGamma: depthGamma
                ))
                samples.append(DisparitySample(
                    x: px,
                    y: py,
                    parallax: -(d - focusRatio) * maxBaselinePx,
                    saliency: 0.5,
                    foregroundWeight: 0.7
                ))
            }
        }
        return samples
    }

    static func evaluateWindowErgonomics(
        samples: [DisparitySample],
        shiftX tx: Double,
        imageWidth: Double,
        imageHeight: Double,
        cropWidth: Int
    ) -> WindowErgonomicsResult {
        guard !samples.isEmpty, imageWidth > 1, imageHeight > 1, cropWidth > 0 else {
            return WindowErgonomicsResult(
                hasWindowViolationRisk: false,
                requiresFloatingWindow: false,
                dispRangePct: 0.0,
                nearPct: 0.0,
                farPct: 0.0
            )
        }
        let sortedP = samples.map { $0.parallax }.sorted()
        let pMin = sortedP.first!
        let farIdx = min(sortedP.count - 1, max(0, Int(Double(sortedP.count - 1) * 0.98)))
        let pFar = sortedP[farIdx]

        let minShifted = pMin + tx
        let farShifted = pFar + tx
        let leftEdge = imageWidth * 0.08
        let rightEdge = imageWidth * 0.92
        let topEdge = imageHeight * 0.08
        let bottomEdge = imageHeight * 0.92
        let pMaxLimit = 0.04 * imageWidth

        let edgeViolation = samples.contains { s in
            let onEdge = (s.x <= leftEdge || s.x >= rightEdge || s.y <= topEdge || s.y >= bottomEdge)
            return onEdge && (s.parallax + tx < -0.5)
        }
        let exceedsComfort = farShifted > pMaxLimit + 0.5
        let cw = Double(cropWidth)
        let nearPct = minShifted / cw * 100.0
        let farPct = farShifted / cw * 100.0
        let dispRangePct = max(0.0, (farShifted - minShifted) / cw * 100.0)
        return WindowErgonomicsResult(
            hasWindowViolationRisk: edgeViolation,
            requiresFloatingWindow: edgeViolation || exceedsComfort,
            dispRangePct: dispRangePct,
            nearPct: nearPct,
            farPct: farPct
        )
    }

    static func renderFastDragPreview(
        rectLeftRGB rL: [UInt8],
        rectRightRGB rR: [UInt8],
        rectWidth rw: Int,
        rectHeight rh: Int,
        baseWidth: Int,
        fullImageWidth: Int,
        fullImageHeight: Int,
        shiftX tx: Double,
        displayMode mode: StereoDisplayMode,
        isSwapped swapped: Bool,
        isNegativeInverted negInverted: Bool,
        restorationOptions restOpts: VintageRestorationOptions,
        disparitySamples: [DisparitySample],
        depthMap: (disparity: [Float], width: Int, height: Int, gamma: Double)? = nil
    ) -> FastDragPreviewResult? {
        guard rw > 0, rh > 0, baseWidth > 0, fullImageWidth > 0 else { return nil }
        let sx = Double(rw) / Double(baseWidth)
        let dxL = Int((-0.5 * tx * sx).rounded())
        let dxR = Int((+0.5 * tx * sx).rounded())
        let startX = max(0, max(dxL, dxR))
        let endX = min(rw, min(rw + dxL, rw + dxR))
        let cropW = endX - startX
        guard cropW >= 16 else { return nil }

        let srcXL = startX - dxL
        let srcXR = startX - dxR

        var sl = StereoImageComposer.cropHorizontalSlice(rL, srcW: rw, height: rh, srcX: srcXL, cropW: cropW)
        var sr = StereoImageComposer.cropHorizontalSlice(rR, srcW: rw, height: rh, srcX: srcXR, cropW: cropW)
        if negInverted {
            StereoImageComposer.invertNegativeRGB(&sl)
            StereoImageComposer.invertNegativeRGB(&sr)
        }
        if !restOpts.isIdentity {
            let restored = VintageToneRestorer.restorePair(leftRGB: sl, rightRGB: sr, width: cropW, height: rh, options: restOpts)
            sl = restored.left
            sr = restored.right
        }
        let img = StereoImageComposer.renderPreviewNSImage(
            left: sl,
            right: sr,
            width: cropW,
            height: rh,
            mode: mode,
            isSwapped: swapped,
            transparentCorners: false,
            depthMap: depthMap
        )
        let estFullCropW = max(16, Int(Double(cropW) / sx))
        let erg = evaluateWindowErgonomics(
            samples: disparitySamples,
            shiftX: tx,
            imageWidth: Double(fullImageWidth),
            imageHeight: Double(fullImageHeight),
            cropWidth: estFullCropW
        )
        return FastDragPreviewResult(
            image: img,
            ergonomics: erg,
            estimatedFullCropWidth: estFullCropW
        )
    }
}
