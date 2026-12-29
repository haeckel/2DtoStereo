import CoreGraphics
import Foundation
import StereoCore
import StereoStudioCore
import UniformTypeIdentifiers

/// 2DtoStereo 写真＋動画 統一一括バッチ変換エンジン
/// 選択項目またはフォルダ内の 2D 写真・2D 動画を単一キューで順次 3D 変換＆書き出しする。
public enum TwoDToStereoBatchProcessor {

    public struct BatchExportConfig: Sendable {
        public let outputRootURL: URL
        public let preserveSubfolders: Bool
        public let includeVideos: Bool
        public let preferredEngine: StudioDepthEngine
        public let photoLayout: StereoExportLayout
        public let photoFormat: StereoExportImageFormat
        public let videoFormat: StereoVideoExportFormat
        public let defaultRecipe: MediaItemRecipe
        public let perItemRecipes: [String: MediaItemRecipe]
        public let releaseModelsAfterBatch: Bool
    }

    public struct BatchProgressSnapshot: Sendable {
        public let currentIndex: Int
        public let totalCount: Int
        public let currentItemName: String
        public let currentItemKind: MediaItemKind
        public let currentItemProgress: Double
        public let overallProgress: Double
        public let statusDetail: String
        public let succeededCount: Int
        public let failedCount: Int
        public let skippedCount: Int
    }

    public struct BatchRunSummary: Sendable, Equatable {
        public let totalCount: Int
        public let succeededPhotos: Int
        public let succeededVideos: Int
        public let failedCount: Int
        public let skippedCount: Int
        public let wasCancelled: Bool
        public let outputDirectoryURL: URL
    }

    /// 出力先ディレクトリ（デフォルトは `<root>/2DtoStereo_Output`）のURLを解決
    public static func resolveOutputSubdirectory(
        for item: TwoDToStereoMediaItem,
        outputRoot: URL,
        preserveSubfolders: Bool
    ) -> URL {
        guard preserveSubfolders, !item.relativeSubpath.isEmpty else {
            return outputRoot
        }
        return outputRoot.appendingPathComponent(item.relativeSubpath, isDirectory: true)
    }

    /// バッチ対象アイテムをフィルタリング（includeVideos 設定と出力フォルダ除外を適用）
    public static func filterBatchItems(
        _ items: [TwoDToStereoMediaItem],
        includeVideos: Bool
    ) -> [TwoDToStereoMediaItem] {
        items.filter { item in
            switch item.kind {
            case .photo: return true
            case .video: return includeVideos
            }
        }
    }

    /// 単体写真の 2D→3D 変換＆指定フォーマット書き出し（バッチ・単体共通ロジック）
    public static func convertAndExportPhoto(
        item: TwoDToStereoMediaItem,
        recipe: MediaItemRecipe,
        preferredEngine: StudioDepthEngine,
        layout: StereoExportLayout,
        imageFormat: StereoExportImageFormat,
        outputDir: URL
    ) throws -> URL {
        guard let (srcRGB, w, h) = StereoImageIO.loadNormalizedRGB(url: item.url) else {
            throw NSError(domain: "TwoDToStereoBatch", code: -10, userInfo: [NSLocalizedDescriptionKey: "画像を読み込めませんでした: \(item.displayName)"])
        }
        // Stage 0: 入力正規化（ネガポジ反転）
        var stage0RGB = srcRGB
        if recipe.isNegativeInverted {
            StereoImageComposer.invertNegativeRGB(&stage0RGB)
        }
        // Stage 1: 単眼深度推定（Stage 0 画像に対して 1 回だけ実行）
        let engine = recipe.depthEngineRaw.flatMap(StudioDepthEngine.init(rawValue:)) ?? preferredEngine
        guard let est = TwoDToStereoDepthSynthesizer.shared.estimateDisparity(
            rgb: stage0RGB,
            width: w,
            height: h,
            preferredEngine: engine,
            releaseAfterInference: false
        ) else {
            throw NSError(domain: "TwoDToStereoBatch", code: -11, userInfo: [NSLocalizedDescriptionKey: "深度推定に失敗しました: \(item.displayName)"])
        }

        let setup = StereoWindowOptimizer.computeDepthWindowSetup(
            disparityMap: est.disparity,
            depthW: est.width,
            depthH: est.height,
            imageWidth: w,
            imageHeight: h,
            targetDisparityPercent: recipe.virtualDepthBasePercent,
            depthGamma: recipe.depthGamma
        )

        // Stage 2: 単眼ファースト復元・鮮鋭化・AI 彩色（1 回だけ実行して左右色一致 100% 保証）
        let toneOpts = recipe.toneOptions
        let detailOpts = recipe.detailOptions
        let colorOpts = recipe.colorOptions
        let stage2MonoRGB: [UInt8]
        if !toneOpts.isIdentity || !detailOpts.isIdentity || !colorOpts.isIdentity {
            stage2MonoRGB = StereoVintageRestorationEngine.applyMonoPipeline(
                rgb: stage0RGB,
                width: w,
                height: h,
                toneOptions: toneOpts,
                detailOptions: detailOpts,
                colorOptions: colorOpts
            )
        } else {
            stage2MonoRGB = stage0RGB
        }

        // Stage 3: 復元・彩色済み単眼 RGB ＋ Stage 1 深度から DIBR ＆ 高解像度 ROI タイル LaMa クリーンプレート合成
        var (synthL, synthR) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
            baseRGB: stage2MonoRGB,
            width: w,
            height: h,
            disparityMap: est.disparity,
            depthW: est.width,
            depthH: est.height,
            targetDisparityPercent: recipe.virtualDepthBasePercent,
            depthGamma: recipe.depthGamma,
            focusRatio: setup.focusRatio,
            useLaMaCleanPlate: recipe.useLaMaCleanPlate,
            autoCropBorders: recipe.autoCropBorders,
            highResCleanPlate: recipe.useLaMaCleanPlate
        )

        // 手動ウィンドウシフト（Depth Offset）が設定されている場合は水平クロップ適用
        var outW = w
        if abs(recipe.windowShiftX) > 0.5 {
            let dxL = Int((-0.5 * recipe.windowShiftX).rounded())
            let dxR = Int((+0.5 * recipe.windowShiftX).rounded())
            let startX = max(0, max(dxL, dxR))
            let endX = min(w, min(w + dxL, w + dxR))
            let cropW = endX - startX
            if cropW >= 16 {
                synthL = StereoImageComposer.cropHorizontalSlice(synthL, srcW: w, height: h, srcX: startX - dxL, cropW: cropW)
                synthR = StereoImageComposer.cropHorizontalSlice(synthR, srcW: w, height: h, srcX: startX - dxR, cropW: cropW)
                outW = cropW
            }
        }

        let finalL = recipe.isSwapped ? synthR : synthL
        let finalR = recipe.isSwapped ? synthL : synthR

        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let stem = item.url.deletingPathExtension().lastPathComponent
        let ext = imageFormat.fileExtension

        switch layout {
        case .spatialPhoto:
            let outURL = outputDir.appendingPathComponent("\(stem)_Spatial.heic")
            guard let cgL = TwoDToStereoDepthSynthesizer.createCGImage(from: finalL, width: outW, height: h),
                  let cgR = TwoDToStereoDepthSynthesizer.createCGImage(from: finalR, width: outW, height: h) else {
                throw NSError(domain: "TwoDToStereoBatch", code: -12, userInfo: [NSLocalizedDescriptionKey: "CGImage 変換に失敗しました"])
            }
            let ok = SpatialPhotoExporter.export(
                leftImage: cgL,
                rightImage: cgR,
                to: outURL,
                fovHorizontalDegrees: 55.0,
                baselineMM: 63.0,
                disparityAdjustment: 0.0
            )
            if !ok {
                throw NSError(domain: "TwoDToStereoBatch", code: -12, userInfo: [NSLocalizedDescriptionKey: "空間写真 (HEIC) の書き出しに失敗しました"])
            }
            return outURL

        case .mpo:
            let outURL = outputDir.appendingPathComponent("\(stem).mpo")
            guard StereoImageIO.saveMPO(left: finalL, right: finalR, width: outW, height: h, to: outURL) else {
                throw NSError(domain: "TwoDToStereoBatch", code: -13, userInfo: [NSLocalizedDescriptionKey: "MPO 保存に失敗しました"])
            }
            return outURL

        case .separateLR:
            let outL = outputDir.appendingPathComponent("\(stem)_L.\(ext)")
            let outR = outputDir.appendingPathComponent("\(stem)_R.\(ext)")
            _ = StereoImageIO.saveRGB(finalL, width: outW, height: h, to: outL, type: imageFormat.utType)
            _ = StereoImageIO.saveRGB(finalR, width: outW, height: h, to: outR, type: imageFormat.utType)
            return outL

        case .sbs:
            let outURL = outputDir.appendingPathComponent("\(stem)_SBS.\(ext)")
            let sbs = StereoImageComposer.combineSBS(left: finalL, right: finalR, width: outW, height: h)
            _ = StereoImageIO.saveRGB(sbs, width: outW * 2, height: h, to: outURL, type: imageFormat.utType)
            return outURL

        case .lrrl:
            let outURL = outputDir.appendingPathComponent("\(stem)_LRRL.\(ext)")
            let grid = StereoImageComposer.combineLRRL(left: finalL, right: finalR, width: outW, height: h)
            _ = StereoImageIO.saveRGB(grid, width: outW * 2, height: h * 2, to: outURL, type: imageFormat.utType)
            return outURL

        case .dubois, .colorAnaglyph, .grayAnaglyph:
            let type: AnaglyphType = (layout == .dubois) ? .dubois : (layout == .colorAnaglyph ? .color : .gray)
            let suffix = (layout == .dubois) ? "_Dubois" : (layout == .colorAnaglyph ? "_ColorAnaglyph" : "_GrayAnaglyph")
            let outURL = outputDir.appendingPathComponent("\(stem)\(suffix).\(ext)")
            let ana = StereoImageComposer.makeAnaglyph(left: finalL, right: finalR, width: outW, height: h, type: type)
            _ = StereoImageIO.saveRGB(ana, width: outW, height: h, to: outURL, type: imageFormat.utType)
            return outURL

        case .polarized:
            let outURL = outputDir.appendingPathComponent("\(stem)_Polarized.\(ext)")
            let pol = StereoImageComposer.makePolarized(left: finalL, right: finalR, width: outW, height: h)
            _ = StereoImageIO.saveRGB(pol, width: outW, height: h, to: outURL, type: imageFormat.utType)
            return outURL

        case .twoD:
            let outURL = outputDir.appendingPathComponent("\(stem)_2D.\(ext)")
            _ = StereoImageIO.saveRGB(finalL, width: outW, height: h, to: outURL, type: imageFormat.utType)
            return outURL
        }
    }

    /// 写真・動画の一括バッチ変換キューを実行する
    public static func runBatch(
        items: [TwoDToStereoMediaItem],
        config: BatchExportConfig,
        shouldCancel: @escaping @Sendable () -> Bool,
        onItemStatus: @escaping @MainActor (String, WorkspaceItemStatus) -> Void,
        onProgress: @escaping @MainActor (BatchProgressSnapshot) -> Void,
        onItemCompleted: (@MainActor (TwoDToStereoMediaItem, MediaItemRecipe) -> Void)? = nil
    ) async -> BatchRunSummary {
        let targets = filterBatchItems(items, includeVideos: config.includeVideos)
        let skippedCount = items.count - targets.count
        var succeededPhotos = 0
        var succeededVideos = 0
        var failedCount = 0
        var wasCancelled = false

        try? FileManager.default.createDirectory(at: config.outputRootURL, withIntermediateDirectories: true)

        for (idx, item) in targets.enumerated() {
            if shouldCancel() || Task.isCancelled {
                wasCancelled = true
                break
            }

            let normKey = TwoDToStereoLibraryManager.normalizedItemKey(for: item.url)
            let baseRecipe = config.perItemRecipes[normKey] ?? config.perItemRecipes[item.id] ?? config.defaultRecipe
            let resolvedEngine = baseRecipe.depthEngineRaw.flatMap(StudioDepthEngine.init(rawValue:)) ?? config.preferredEngine
            var appliedRecipe = baseRecipe
            appliedRecipe.depthEngineRaw = resolvedEngine.rawValue
            appliedRecipe.exportLayoutRaw = config.photoLayout.rawValue
            appliedRecipe.exportImageFormatRaw = config.photoFormat.rawValue
            appliedRecipe.videoExportFormatRaw = config.videoFormat.rawValue
            appliedRecipe.isProcessed = true
            appliedRecipe.lastEngineName = resolvedEngine.shortLabel
            appliedRecipe.updatedAt = Date()

            let targetDir = resolveOutputSubdirectory(
                for: item,
                outputRoot: config.outputRootURL,
                preserveSubfolders: config.preserveSubfolders
            )

            await onItemStatus(item.id, .processing)
            await onProgress(BatchProgressSnapshot(
                currentIndex: idx + 1,
                totalCount: targets.count,
                currentItemName: item.displayName,
                currentItemKind: item.kind,
                currentItemProgress: 0.0,
                overallProgress: Double(idx) / Double(max(1, targets.count)),
                statusDetail: item.kind == .video ? "動画を 2D→3D 変換中..." : "写真を 2D→3D 変換中...",
                succeededCount: succeededPhotos + succeededVideos,
                failedCount: failedCount,
                skippedCount: skippedCount
            ))

            do {
                switch item.kind {
                case .photo:
                    let photoRecipe = appliedRecipe
                    _ = try await Task.detached(priority: .userInitiated) {
                        try convertAndExportPhoto(
                            item: item,
                            recipe: photoRecipe,
                            preferredEngine: resolvedEngine,
                            layout: config.photoLayout,
                            imageFormat: config.photoFormat,
                            outputDir: targetDir
                        )
                    }.value
                    succeededPhotos += 1
                    await onItemCompleted?(item, appliedRecipe)
                    await onItemStatus(item.id, .completed)

                case .video:
                    guard let meta = await TwoDToStereoVideoProcessor.shared.loadMetadata(url: item.url) else {
                        throw NSError(domain: "TwoDToStereoBatch", code: -20, userInfo: [NSLocalizedDescriptionKey: "動画メタデータを取得できませんでした"])
                    }
                    try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
                    let stem = item.url.deletingPathExtension().lastPathComponent
                    let outURL = targetDir.appendingPathComponent("\(stem)\(config.videoFormat.suffix).\(config.videoFormat.fileExtension)")
                    let inputSrc = VideoInputStereoSource(rawValue: appliedRecipe.videoInputStereoSourceRaw) ?? .full2D

                    _ = try await TwoDToStereoVideoProcessor.shared.exportVideo(
                        sourceURL: item.url,
                        outputURL: outURL,
                        metadata: meta,
                        format: config.videoFormat,
                        preferredEngine: resolvedEngine,
                        virtualDepthBasePercent: appliedRecipe.virtualDepthBasePercent,
                        depthGamma: appliedRecipe.depthGamma,
                        temporalSmoothing: appliedRecipe.videoTemporalSmoothing,
                        lockDepthRange: appliedRecipe.videoLockDepthRange,
                        autoCutDetection: appliedRecipe.videoAutoCutDetection,
                        isSwapped: appliedRecipe.isSwapped,
                        isNegativeInverted: appliedRecipe.isNegativeInverted,
                        inputSource: inputSrc,
                        preserveHDR: appliedRecipe.videoPreserveHDR,
                        toneOptions: appliedRecipe.toneOptions,
                        detailOptions: appliedRecipe.detailOptions,
                        colorOptions: appliedRecipe.colorOptions,
                        useLaMaCleanPlate: appliedRecipe.useLaMaCleanPlate,
                        autoCropBorders: appliedRecipe.autoCropBorders,
                        releaseAfterExport: false,
                        shouldCancel: shouldCancel
                    ) { frameProg, frameIdx, totalFrames, fps in
                        let overall = (Double(idx) + frameProg) / Double(max(1, targets.count))
                        onProgress(BatchProgressSnapshot(
                            currentIndex: idx + 1,
                            totalCount: targets.count,
                            currentItemName: item.displayName,
                            currentItemKind: .video,
                            currentItemProgress: frameProg,
                            overallProgress: overall,
                            statusDetail: String(format: "動画フレーム %d / %d (%.1f fps)", frameIdx, totalFrames, fps),
                            succeededCount: succeededPhotos + succeededVideos,
                            failedCount: failedCount,
                            skippedCount: skippedCount
                        ))
                    }
                    succeededVideos += 1
                    await onItemCompleted?(item, appliedRecipe)
                    await onItemStatus(item.id, .completed)
                }
            } catch is CancellationError {
                wasCancelled = true
                await onItemStatus(item.id, .idle)
                break
            } catch {
                failedCount += 1
                await onItemStatus(item.id, .failed(error.localizedDescription))
            }
        }

        if config.releaseModelsAfterBatch {
            TwoDToStereoDepthSynthesizer.shared.releaseCachedModels()
        }

        await onProgress(BatchProgressSnapshot(
            currentIndex: targets.count,
            totalCount: targets.count,
            currentItemName: "",
            currentItemKind: .photo,
            currentItemProgress: 1.0,
            overallProgress: 1.0,
            statusDetail: wasCancelled ? "キャンセルされました" : "一括変換が完了しました",
            succeededCount: succeededPhotos + succeededVideos,
            failedCount: failedCount,
            skippedCount: skippedCount
        ))

        return BatchRunSummary(
            totalCount: targets.count,
            succeededPhotos: succeededPhotos,
            succeededVideos: succeededVideos,
            failedCount: failedCount,
            skippedCount: skippedCount,
            wasCancelled: wasCancelled,
            outputDirectoryURL: config.outputRootURL
        )
    }
}
