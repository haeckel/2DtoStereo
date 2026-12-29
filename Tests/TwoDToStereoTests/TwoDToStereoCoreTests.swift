import Foundation
import StereoCore
import StereoStudioCore
import XCTest
@testable import TwoDToStereo

final class TwoDToStereoCoreTests: XCTestCase {

    // MARK: - 1. 3-Tab & 8-Mode Purification + Legacy StereoView Safe Fallback

    @MainActor
    func testLegacyStereoViewFallbackAnd3Tab8ModePurification() throws {
        XCTAssertEqual(StereoDisplayMode.allCases.count, 8)
        XCTAssertEqual(TwoDToStereoInspectorTab.allCases.count, 3)

        // 旧 Int rawValue（0 = stereoviewCard, 1 = sbs, 2 = lrrl, ..., 8 = depthMap）のマイグレーション検証
        XCTAssertEqual(StereoDisplayMode.resolvedFromLegacyRawValue(0), .sbs)
        XCTAssertEqual(StereoDisplayMode.resolvedFromLegacyRawValue(1), .sbs)
        XCTAssertEqual(StereoDisplayMode.resolvedFromLegacyRawValue(2), .lrrl)
        XCTAssertEqual(StereoDisplayMode.resolvedFromLegacyRawValue(8), .depthMap)
        XCTAssertEqual(StereoDisplayMode.resolvedFromLegacyRawValue(99), .sbs)

        // 旧永続化キーからの安全フォールバック
        XCTAssertEqual(StereoDisplayMode(persistenceKey: "stereoviewCard"), .sbs)
        XCTAssertEqual(StereoDisplayMode(persistenceKey: "StereoView"), .sbs)
        XCTAssertEqual(StereoDisplayMode(persistenceKey: "depthMap"), .depthMap)

        // 出力形式の旧 Stereoview Card フォールバック（SBS へ安全移行）
        XCTAssertEqual(StereoExportLayout.resolved(fromRaw: "Stereoview Card"), .sbs)
        XCTAssertEqual(StereoVideoExportFormat.resolved(fromRaw: "Stereoview Card"), .sbs)
        XCTAssertEqual(StereoExportLayout.resolved(fromRaw: "UnknownLayout"), .spatialPhoto)
        XCTAssertEqual(StereoVideoExportFormat.resolved(fromRaw: "UnknownVideoLayout"), .spatialVideo)

        // 2D 向け彩色モードのフィルタ（ペア専用 harmonizeExisting を除外）
        XCTAssertEqual(StereoColorizationMode.supportedIn2DToStereo.count, 3)
        XCTAssertFalse(StereoColorizationMode.supportedIn2DToStereo.contains(.harmonizeExisting))
        XCTAssertEqual(StereoColorizationMode.harmonizeExisting.sanitizedFor2DToStereo, .off)
        XCTAssertEqual(StereoColorizationMode.naturalAI.sanitizedFor2DToStereo, .naturalAI)

        // 旧 JSON（台紙フィールド＋旧 Stereoview Card 出力＋harmonizeExisting を含む）の後方互換デコード
        let legacyJSON = """
        {
          "virtualDepthBasePercent": 3.5,
          "depthGamma": 1.15,
          "cardTitle": "Legacy Card",
          "cardMountPresetRaw": "1900s Keystone Dark",
          "exportLayoutRaw": "Stereoview Card",
          "videoExportFormatRaw": "Stereoview Card",
          "colorModeRaw": "Harmonize Existing Hand-Tint"
        }
        """
        let decoded = try JSONDecoder().decode(MediaItemRecipe.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.virtualDepthBasePercent, 3.5)
        XCTAssertEqual(decoded.colorOptions.mode, .off)

        let vm = TwoDToStereoViewModel()
        vm.applyRecipe(decoded, triggerRender: false)
        XCTAssertEqual(vm.exportLayout, .sbs)
        XCTAssertEqual(vm.videoExportFormat, .sbs)
        XCTAssertEqual(vm.colorMode, .off)
    }

    // MARK: - 2. Workspace Scanner & Output Folder Exclusion

    func testWorkspaceScannerDetectsPhotosAndVideosAndExcludesOutputFolder() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("T2STest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let sub = tmp.appendingPathComponent("Trip", isDirectory: true)
        let outDir = tmp.appendingPathComponent(WorkspaceScanner.defaultOutputFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        try Data([0xFF, 0xD8]).write(to: tmp.appendingPathComponent("a.jpg"))
        try Data([0x00, 0x00]).write(to: sub.appendingPathComponent("b.mp4"))
        try Data([0xFF, 0xD8]).write(to: outDir.appendingPathComponent("should_ignore.jpg"))

        let nodes = WorkspaceScanner.scanDirectory(tmp)
        let media = WorkspaceScanner.flattenMediaNodes(nodes, excludeOutputFolders: true)
        XCTAssertEqual(media.count, 2)
        XCTAssertTrue(media.contains { $0.displayName == "a.jpg" && $0.isPhoto })
        XCTAssertTrue(media.contains { $0.displayName == "b.mp4" && $0.isVideo })
        XCTAssertFalse(media.contains { $0.displayName == "should_ignore.jpg" })
    }

    // MARK: - 3. Unified Photo & Video Batch Filtering

    func testUnifiedBatchFilteringAndOutputPathResolution() {
        let root = URL(fileURLWithPath: "/tmp/input", isDirectory: true)
        let outRoot = root.appendingPathComponent("2DtoStereo_Output", isDirectory: true)
        let items = [
            TwoDToStereoMediaItem(url: root.appendingPathComponent("p1.jpg"), kind: .photo, relativeSubpath: ""),
            TwoDToStereoMediaItem(url: root.appendingPathComponent("sub/v1.mov"), kind: .video, relativeSubpath: "sub"),
            TwoDToStereoMediaItem(url: root.appendingPathComponent("sub/p2.heic"), kind: .photo, relativeSubpath: "sub")
        ]

        let both = TwoDToStereoBatchProcessor.filterBatchItems(items, includeVideos: true)
        XCTAssertEqual(both.count, 3)

        let photosOnly = TwoDToStereoBatchProcessor.filterBatchItems(items, includeVideos: false)
        XCTAssertEqual(photosOnly.count, 2)
        XCTAssertTrue(photosOnly.allSatisfy { $0.kind == .photo })

        let subOut = TwoDToStereoBatchProcessor.resolveOutputSubdirectory(for: items[1], outputRoot: outRoot, preserveSubfolders: true)
        XCTAssertEqual(subOut.lastPathComponent, "sub")

        let flatOut = TwoDToStereoBatchProcessor.resolveOutputSubdirectory(for: items[1], outputRoot: outRoot, preserveSubfolders: false)
        XCTAssertEqual(flatOut.path, outRoot.path)
    }

    // MARK: - 4. Depth Window Optimization & Heatmap Rendering

    func testDepthWindowSetupAndHeatmapGeneration() {
        let dw = 32, dh = 24
        var disp = [Float](repeating: 0, count: dw * dh)
        for y in 0..<dh {
            for x in 0..<dw {
                // 中央手前・周辺奥の自然な深度勾配
                let dx = (Float(x) / Float(dw - 1)) - 0.5
                let dy = (Float(y) / Float(dh - 1)) - 0.5
                disp[y * dw + x] = max(0.0, min(1.0, 1.0 - hypot(dx, dy) * 1.4))
            }
        }
        let setup = StereoWindowOptimizer.computeDepthWindowSetup(
            disparityMap: disp,
            depthW: dw,
            depthH: dh,
            imageWidth: 640,
            imageHeight: 480,
            targetDisparityPercent: 3.0,
            depthGamma: 1.0
        )
        XCTAssertGreaterThanOrEqual(setup.focusRatio, 0.0)
        XCTAssertLessThanOrEqual(setup.focusRatio, 1.0)
        XCTAssertFalse(setup.samples.isEmpty)

        let heat = TwoDToStereoDepthSynthesizer.renderDepthHeatmapRGB(
            disparityMap: disp,
            depthW: dw,
            depthH: dh,
            targetWidth: 64,
            targetHeight: 48,
            depthGamma: 1.0
        )
        XCTAssertEqual(heat.count, 64 * 48 * 3)
    }

    // MARK: - 5. Persistence, Sidecar (.tstereo), and Undo/Redo

    @MainActor
    func testSidecarRoundTripAndUndoRedo() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("T2SPersist_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let imgURL = tmp.appendingPathComponent("sample.jpg")
        try Data([0xFF, 0xD8]).write(to: imgURL)

        var recipe = MediaItemRecipe()
        recipe.virtualDepthBasePercent = 4.2
        recipe.depthGamma = 1.35
        recipe.isNegativeInverted = true
        recipe.videoPreserveHDR = false

        let savedURL = TwoDToStereoLibraryManager.shared.saveSidecar(recipe: recipe, for: imgURL)
        XCTAssertNotNil(savedURL)
        XCTAssertEqual(savedURL?.pathExtension, "tstereo")

        let loaded = TwoDToStereoLibraryManager.shared.loadSidecar(for: imgURL)
        XCTAssertEqual(loaded?.virtualDepthBasePercent, 4.2)
        XCTAssertEqual(loaded?.depthGamma, 1.35)
        XCTAssertEqual(loaded?.isNegativeInverted, true)
        XCTAssertEqual(loaded?.videoPreserveHDR, false)

        // Undo / Redo テスト
        let undo = StereoRecipeUndoController()
        let initial = MediaItemRecipe()
        _ = undo.push(initial, actionName: "Base")
        var current = recipe
        let afterUndo = undo.performUndo(currentSnapshot: current) { restored in
            current = restored
        }
        XCTAssertEqual(current.virtualDepthBasePercent, 3.0)
        XCTAssertEqual(afterUndo?.canRedo, true)

        _ = undo.performRedo(currentSnapshot: current) { restored in
            current = restored
        }
        XCTAssertEqual(current.virtualDepthBasePercent, 4.2)
    }

    // MARK: - 6. 16-bit Depth Export

    func testDepth16Export() throws {
        let tmpDepth = FileManager.default.temporaryDirectory.appendingPathComponent("test_depth16_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmpDepth) }
        let disp = [Float](repeating: 0.5, count: 32 * 32)
        XCTAssertTrue(StereoImageIO.saveDepth16PNG(disparityMap: disp, width: 32, height: 32, to: tmpDepth))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmpDepth.path))
    }

    // MARK: - 7. Regression: Batch Persistence of Per-Item Settings & Reload Restoration

    @MainActor
    func testBatchPersistsPerItemRecipesToFolderSettingsAndRestoresOnReload() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("T2SBatchPersist_\(UUID().uuidString)", isDirectory: true)
        let libRoot = FileManager.default.temporaryDirectory.appendingPathComponent("T2SLib_\(UUID().uuidString).2dslib", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tmp)
            try? FileManager.default.removeItem(at: libRoot)
        }

        // テスト用の2D写真2枚を生成（日本語ファイル名を含む）
        let img1 = tmp.appendingPathComponent("風景_01.png")
        let img2 = tmp.appendingPathComponent("風景_02.png")
        let rgb = [UInt8](repeating: 128, count: 64 * 64 * 3)
        XCTAssertTrue(StereoImageIO.saveRGB(rgb, width: 64, height: 64, to: img1, type: .png))
        XCTAssertTrue(StereoImageIO.saveRGB(rgb, width: 64, height: 64, to: img2, type: .png))

        let lib = TwoDToStereoLibraryManager.shared
        let prevLibURL = lib.libraryRootURL
        let prevUseCentral = lib.useCentralLibrary
        lib.useCentralLibrary = true
        lib.libraryRootURL = libRoot
        defer {
            lib.libraryRootURL = prevLibURL
            lib.useCentralLibrary = prevUseCentral
        }

        let items = [
            TwoDToStereoMediaItem(url: img1, kind: .photo),
            TwoDToStereoMediaItem(url: img2, kind: .photo)
        ]
        var defaultRecipe = MediaItemRecipe()
        defaultRecipe.virtualDepthBasePercent = 3.8
        defaultRecipe.depthGamma = 1.25
        defaultRecipe.autoLevelStrength = 0.25

        var customForSecond = defaultRecipe
        customForSecond.virtualDepthBasePercent = 4.6
        customForSecond.isSwapped = true

        let config = TwoDToStereoBatchProcessor.BatchExportConfig(
            outputRootURL: tmp.appendingPathComponent(WorkspaceScanner.defaultOutputFolderName, isDirectory: true),
            preserveSubfolders: true,
            includeVideos: true,
            preferredEngine: .depthAnythingV2Small,
            photoLayout: .sbs,
            photoFormat: .png,
            videoFormat: .spatialVideo,
            defaultRecipe: defaultRecipe,
            perItemRecipes: [TwoDToStereoLibraryManager.normalizedItemKey(for: img2): customForSecond],
            releaseModelsAfterBatch: false
        )

        var savedDoc = WorkspaceFolderSettingsDocument()
        let summary = await TwoDToStereoBatchProcessor.runBatch(
            items: items,
            config: config,
            shouldCancel: { false },
            onItemStatus: { _, _ in },
            onProgress: { _ in },
            onItemCompleted: { item, applied in
                let key = TwoDToStereoLibraryManager.normalizedItemKey(for: item.url)
                savedDoc.items[key] = applied
                lib.saveFolderSettings(savedDoc, for: tmp)
            }
        )

        XCTAssertEqual(summary.succeededPhotos, 2)
        XCTAssertEqual(summary.failedCount, 0)

        // ディスクから再読み込みして2枚それぞれの設定・完了状態が保存されていることを検証
        let reloaded = lib.loadFolderSettings(for: tmp)
        let r1 = TwoDToStereoLibraryManager.recipe(for: img1, in: reloaded)
        let r2 = TwoDToStereoLibraryManager.recipe(for: img2, in: reloaded)
        XCTAssertNotNil(r1)
        XCTAssertNotNil(r2)
        XCTAssertEqual(r1?.isProcessed, true)
        XCTAssertEqual(r2?.isProcessed, true)
        XCTAssertEqual(r1?.virtualDepthBasePercent, 3.8)
        XCTAssertEqual(r2?.virtualDepthBasePercent, 4.6)
        XCTAssertEqual(r2?.isSwapped, true)
        XCTAssertEqual(r1?.exportLayoutRaw, StereoExportLayout.sbs.rawValue)
        XCTAssertEqual(r1?.depthEngineRaw, StudioDepthEngine.depthAnythingV2Small.rawValue)
    }

    // MARK: - 8. Regression: Initial Launch & New Session (resetToInitialState) Clears Folder, Browser, Inspector & Telemetry

    @MainActor
    func testResetToInitialStateClearsSelectionAndTelemetry() throws {
        let vm = TwoDToStereoViewModel()
        vm.useBundledCoreMLForRestoration = false
        vm.useLaMaCleanPlate = false
        vm.photoDepthEstimatorOverride = { _, _, _ in
            ([Float](repeating: 0.5, count: 16 * 16), 16, 16, "MockDepth", 1.0)
        }
        // 初回未ロード時はファイルブラウザ・ツールパレット両方閉じた全面ウェルカム状態
        XCTAssertFalse(vm.isShowingFileBrowser)
        XCTAssertFalse(vm.isShowingInspector)
        XCTAssertNil(vm.workspaceRootFolder)
        XCTAssertFalse(vm.hasReadyDepthForExport)

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("T2SReset_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let sample = tmp.appendingPathComponent("sample.png")
        let rgb = [UInt8](repeating: 120, count: 32 * 32 * 3)
        XCTAssertTrue(StereoImageIO.saveRGB(rgb, width: 32, height: 32, to: sample, type: .png))

        // 空フォルダを開いた場合はファイルブラウザのみ自動で開き、ツールパレットは閉じたまま
        let emptyDir = tmp.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        vm.setWorkspaceRootFolder(emptyDir)
        XCTAssertTrue(vm.isShowingFileBrowser)
        XCTAssertFalse(vm.isShowingInspector)

        // 単体メディアを開くとツールパレットが自動で開く
        vm.resetToInitialState()
        XCTAssertFalse(vm.isShowingFileBrowser)
        XCTAssertFalse(vm.isShowingInspector)
        vm.openMediaURL(sample)
        XCTAssertTrue(vm.isShowingInspector)
        XCTAssertFalse(vm.isShowingFileBrowser)

        // 手動でツールパレットを閉じた状態も尊重される
        vm.isShowingInspector = false
        XCTAssertFalse(vm.isShowingInspector)

        // メディア入りフォルダを開くと自動でファイルブラウザが開く
        vm.setWorkspaceRootFolder(tmp)
        XCTAssertTrue(vm.isShowingFileBrowser)
        XCTAssertNotNil(vm.workspaceRootFolder)
        XCTAssertEqual(vm.flatMediaNodes.count, 1)

        vm.currentMediaURL = sample
        vm.currentSourceName = "sample.png"
        vm.activeItemID = sample.path
        vm.selectedNodeIDs = [sample.path]
        vm.lastImageWidth = 4032
        vm.lastImageHeight = 3024
        vm.lastDepthInferenceMs = 9889.0
        vm.activeDepthEngineLabel = "Depth Pro (1536px)"
        vm.nearParallaxPercent = -0.8
        vm.farParallaxPercent = 2.2
        vm.isComparingBefore = true
        vm.hasDepthData = true
        vm.isShowingInspector = true

        // 新規（⌘N）でメディア・フォルダ・ファイルブラウザ・ツールパレット・深度状態をすべてクリア
        vm.resetToInitialState()

        XCTAssertNil(vm.workspaceRootFolder)
        XCTAssertFalse(vm.isShowingFileBrowser)
        XCTAssertFalse(vm.isShowingInspector)
        XCTAssertTrue(vm.browserNodes.isEmpty)
        XCTAssertTrue(vm.flatMediaNodes.isEmpty)
        XCTAssertTrue(vm.resolvedBatchTargetItems.isEmpty)
        XCTAssertNil(vm.currentMediaURL)
        XCTAssertNil(vm.activeItemID)
        XCTAssertTrue(vm.selectedNodeIDs.isEmpty)
        XCTAssertEqual(vm.lastImageWidth, 0)
        XCTAssertEqual(vm.lastImageHeight, 0)
        XCTAssertEqual(vm.lastDepthInferenceMs, 0.0)
        XCTAssertEqual(vm.activeDepthEngineLabel, "")
        XCTAssertEqual(vm.nearParallaxPercent, 0.0)
        XCTAssertEqual(vm.farParallaxPercent, 0.0)
        XCTAssertFalse(vm.isComparingBefore)
        XCTAssertFalse(vm.hasDepthData)
        XCTAssertFalse(vm.hasReadyDepthForExport)
    }

    // MARK: - 9. Step 2: 3-Stage Cache Boundaries, Monocular-First Pipeline & Negative Invert Invalidation

    @MainActor
    func testMonocularPipelineStageBoundariesAndNegativeInvertInvalidation() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("T2SStage_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let imgURL = tmp.appendingPathComponent("mono_test.png")
        let w = 64, h = 64
        var rgb = [UInt8](repeating: 0, count: w * h * 3)
        for y in 0..<h {
            for x in 0..<w {
                let p = (y * w + x) * 3
                let v = UInt8(60 + ((x + y) % 80))
                rgb[p] = v
                rgb[p + 1] = v
                rgb[p + 2] = v
            }
        }
        XCTAssertTrue(StereoImageIO.saveRGB(rgb, width: w, height: h, to: imgURL, type: .png))

        final class CapturedInputs: @unchecked Sendable {
            private let lock = NSLock()
            var firstPixelRValues: [UInt8] = []
            func append(_ v: UInt8) {
                lock.lock(); firstPixelRValues.append(v); lock.unlock()
            }
        }
        let captured = CapturedInputs()

        let vm = TwoDToStereoViewModel()
        vm.useBundledCoreMLForRestoration = false
        vm.useLaMaCleanPlate = false
        vm.photoDepthEstimatorOverride = { inputRGB, iw, ih in
            captured.append(inputRGB[0])
            let disp = [Float](repeating: 0.5, count: 16 * 16)
            return (disp, 16, 16, "MockDepth", 1.0)
        }

        vm.currentMediaURL = imgURL
        vm.loadPhoto(url: imgURL, resetRecipe: false)
        for _ in 0..<60 where vm.depthInferenceExecutionCount < 1 {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.depthInferenceExecutionCount, 1)
        XCTAssertTrue(vm.hasCachedDepthDisparity)
        XCTAssertEqual(captured.firstPixelRValues.first, 60)

        // Stage 2（復元・鮮鋭化・彩色）パラメータを変更しても Stage 1 深度は再推論されないこと
        let prevStage2Count = vm.stage2MonoRestoreExecutionCount
        vm.printTone = .albumenSepia
        vm.autoLevelStrength = 0.6
        vm.deblurStrength = 0.4
        vm.colorMode = .handTinted1890s
        for _ in 0..<40 where vm.stage2MonoRestoreExecutionCount <= prevStage2Count {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.depthInferenceExecutionCount, 1, "復元・彩色パラメータ変更で深度再推論が走ってはならない")
        XCTAssertGreaterThan(vm.stage2MonoRestoreExecutionCount, prevStage2Count)
        XCTAssertTrue(vm.hasCachedStage2MonoRGB)

        // 「復元前と比較」トグルでも同じ深度マップで立体比較プレビューを生成し、深度再推論は走らないこと
        vm.isComparingBefore = true
        vm.rerenderCurrentDisplay()
        XCTAssertNotNil(vm.previewImage)
        XCTAssertEqual(vm.depthInferenceExecutionCount, 1)

        // Stage 0（ネガポジ反転）切替時は Stage 1 深度キャッシュが無効化され、反転後画像で深度推論が再実行されること
        vm.isNegativeInverted = true
        XCTAssertFalse(vm.hasCachedDepthDisparity, "ネガ反転直後に Stage 1 深度キャッシュが即座に無効化されるべき")
        for _ in 0..<60 where vm.depthInferenceExecutionCount < 2 {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.depthInferenceExecutionCount, 2)
        XCTAssertEqual(captured.firstPixelRValues.last, 255 - 60, "ネガ反転後の画像に対して深度推論が走るべき")
    }

    func testVideoRestorationGuardrailStripsAutoLevelAndCLAHE() {
        let rawTone = VintageRestorationOptions(
            autoLevelStrength: 0.8,
            localContrastStrength: 0.7,
            printTone: .warmSilver
        )
        let rawDetail = StereoDetailRestorationOptions(deblurStrength: 0.65, textureProtection: 0.55)
        let rawColor = StereoColorizationOptions(mode: .naturalAI, colorStrength: 0.75, paperWarmth: 0.25)

        // 停止プレビュー・動画書き出し・一括バッチ（isLivePlayback: false）:
        // Auto-Level と CLAHE のみ除外し、Print Tone・NAFNet・DDColor AI 彩色を通すこと
        let exportOpts = StereoVintageRestorationEngine.sanitizedVideoOptions(
            toneOptions: rawTone,
            detailOptions: rawDetail,
            colorOptions: rawColor,
            isLivePlayback: false
        )
        XCTAssertEqual(exportOpts.toneOptions.autoLevelStrength, 0.0)
        XCTAssertEqual(exportOpts.toneOptions.localContrastStrength, 0.0)
        XCTAssertEqual(exportOpts.toneOptions.printTone, .warmSilver)
        XCTAssertEqual(exportOpts.detailOptions.deblurStrength, 0.65)
        XCTAssertEqual(exportOpts.detailOptions.textureProtection, 0.55)
        XCTAssertEqual(exportOpts.colorOptions.mode, .naturalAI)
        XCTAssertEqual(exportOpts.colorOptions.colorStrength, 0.75)
        XCTAssertEqual(exportOpts.colorOptions.paperWarmth, 0.25)

        // ライブ再生中（isLivePlayback: true）: NAFNet のみスキップし、Print Tone・DDColor は維持すること
        let liveOpts = StereoVintageRestorationEngine.sanitizedVideoOptions(
            toneOptions: rawTone,
            detailOptions: rawDetail,
            colorOptions: rawColor,
            isLivePlayback: true
        )
        XCTAssertTrue(liveOpts.detailOptions.isIdentity)
        XCTAssertEqual(liveOpts.toneOptions.printTone, .warmSilver)
        XCTAssertEqual(liveOpts.colorOptions.mode, .naturalAI)

        // ペア前提の harmonizeExisting は動画でも .off にサニタイズされること
        let legacyColor = StereoVintageRestorationEngine.sanitizedVideoOptions(
            toneOptions: rawTone,
            detailOptions: rawDetail,
            colorOptions: StereoColorizationOptions(mode: .harmonizeExisting, colorStrength: 0.9),
            isLivePlayback: false
        )
        XCTAssertEqual(legacyColor.colorOptions.mode, .off)
    }

    func testMotionAdaptiveTemporalChromaEMASmoothingGhostSuppressionAndSceneCutReset() {
        let smoother = VideoTemporalChromaSmoother()
        XCTAssertFalse(smoother.hasHistory)

        let w = 4, h = 2 // 8 画素（x = 0,1 が静止背景 / x = 2,3 が動体領域）
        func makeFrame(staticRGB: (UInt8, UInt8, UInt8), movingRGB: (UInt8, UInt8, UInt8)) -> [UInt8] {
            var buf = [UInt8](repeating: 0, count: w * h * 3)
            for y in 0..<h {
                for x in 0..<w {
                    let p = (y * w + x) * 3
                    let c = (x < 2) ? staticRGB : movingRGB
                    buf[p] = c.0; buf[p + 1] = c.1; buf[p + 2] = c.2
                }
            }
            return buf
        }

        // Frame 1: 静止・動体とも暖色（赤寄り、Y ≈ 100）
        let f1 = makeFrame(staticRGB: (150, 88, 70), movingRGB: (150, 88, 70))
        let out1 = smoother.smooth(colorizedRGB: f1, width: w, height: h, temporalSmoothing: 0.85, isSceneCut: false)
        XCTAssertEqual(out1, f1)
        XCTAssertTrue(smoother.hasHistory)

        // Frame 2:
        // - 静止背景（左）: ほぼ同輝度 (Y ≈ 100) のまま寒色（青寄り）へ振れたフリッカーを模擬
        // - 動体領域（右）: 輝度が大きく変化 (+80, Y ≈ 180) しつつ寒色（青寄り）へ移動
        let f2 = makeFrame(staticRGB: (65, 102, 165), movingRGB: (140, 182, 235))
        let out2 = smoother.smooth(colorizedRGB: f2, width: w, height: h, temporalSmoothing: 0.85, isSceneCut: false)

        // 静止背景 (x=0, y=0): 前フレームの暖色クロマが強くブレンドされ、R が f2(65) より大幅に高いこと（フリッカー抑制）
        let staticIdx = 0
        XCTAssertGreaterThan(Int(out2[staticIdx]), Int(f2[staticIdx]) + 35, "静止背景は前フレームのクロマを強めに平滑化すべき")
        XCTAssertLessThan(Int(out2[staticIdx + 2]), Int(f2[staticIdx + 2]) - 35)

        // 動体領域 (x=2, y=0): 輝度差 >= 28 のため現在フレームのクロマを優先し、前フレームの残像がないこと（誤差 <= 1）
        let movingIdx = 2 * 3
        XCTAssertLessThanOrEqual(abs(Int(out2[movingIdx]) - Int(f2[movingIdx])), 1, "動体領域は現在フレームのクロマを優先してゴーストを防ぐべき")
        XCTAssertLessThanOrEqual(abs(Int(out2[movingIdx + 1]) - Int(f2[movingIdx + 1])), 1)
        XCTAssertLessThanOrEqual(abs(Int(out2[movingIdx + 2]) - Int(f2[movingIdx + 2])), 1)

        // Frame 3 (シーンカット検出): 静止領域と同じ輝度でも履歴を即座にリセットし、現在フレーム色がそのまま出力されること
        let f3 = makeFrame(staticRGB: (65, 102, 165), movingRGB: (140, 182, 235))
        let out3 = smoother.smooth(colorizedRGB: f3, width: w, height: h, temporalSmoothing: 0.85, isSceneCut: true)
        XCTAssertEqual(out3, f3, "シーンカット時はクロマ履歴をリセットして現在フレームをそのまま出力すべき")

        smoother.reset()
        XCTAssertFalse(smoother.hasHistory)
    }

    func testColorizerModelResolutionPriorityAndFallback() throws {
        let fm = FileManager.default
        let tmpBase = fm.temporaryDirectory.appendingPathComponent("T2SColorizerRes-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpBase, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpBase) }

        // 1. どちらも未導入（バンドルフォールバック無効）の場合は nil
        XCTAssertNil(
            StereoVintageRestorationEngine.resolveColorizerModel(
                preferred: .ddColorLarge,
                overrideAppSupportBaseURL: tmpBase,
                includeBundleFallback: false
            )
        )

        // 2. DepthStereo 側の DDColor_Tiny のみ導入済みの場合、Large 優先指定でも Tiny へ自動フォールバック
        let tinyURL = tmpBase.appendingPathComponent("DepthStereo/Models/DDColor_Tiny.mlpackage", isDirectory: true)
        try fm.createDirectory(at: tinyURL, withIntermediateDirectories: true)

        let fbHit = StereoVintageRestorationEngine.resolveColorizerModel(
            preferred: .ddColorLarge,
            overrideAppSupportBaseURL: tmpBase,
            includeBundleFallback: false
        )
        XCTAssertEqual(fbHit?.url.path, tinyURL.path)
        XCTAssertEqual(fbHit?.model, .ddColorTiny)
        XCTAssertEqual(fbHit?.ownerFolder, "DepthStereo")

        // 3. 共通フォルダ StereoStudio/Models に DDColor-Large が導入されると Large 優先指定で Large が選ばれる
        let largeURL = tmpBase.appendingPathComponent("StereoStudio/Models/StereoColorizer.mlpackage", isDirectory: true)
        try fm.createDirectory(at: largeURL, withIntermediateDirectories: true)

        let largeHit = StereoVintageRestorationEngine.resolveColorizerModel(
            preferred: .ddColorLarge,
            overrideAppSupportBaseURL: tmpBase,
            includeBundleFallback: false
        )
        XCTAssertEqual(largeHit?.url.path, largeURL.path)
        XCTAssertEqual(largeHit?.model, .ddColorLarge)
        XCTAssertEqual(largeHit?.ownerFolder, "StereoStudio")

        // 4. 設定で Tiny 優先を選んだ場合は Tiny が選ばれる
        let tinyPrefHit = StereoVintageRestorationEngine.resolveColorizerModel(
            preferred: .ddColorTiny,
            overrideAppSupportBaseURL: tmpBase,
            includeBundleFallback: false
        )
        XCTAssertEqual(tinyPrefHit?.url.path, tinyURL.path)
        XCTAssertEqual(tinyPrefHit?.model, .ddColorTiny)
    }

    // MARK: - 13. 16-bit RGB+D Side-by-Side PNG Roundtrip Accuracy & Polarity

    func testSaveRGBDPNG16BitRoundtripAccuracyAndPolarity() throws {
        let w = 128, h = 64
        var colorRGB = [UInt8](repeating: 0, count: w * h * 3)
        for y in 0..<h {
            for x in 0..<w {
                let p = (y * w + x) * 3
                colorRGB[p] = UInt8((x * 255) / max(1, w - 1))
                colorRGB[p + 1] = UInt8((y * 255) / max(1, h - 1))
                colorRGB[p + 2] = 140
            }
        }

        // 5 段階のチェックポイント (0.0, 0.25, 0.50, 0.75, 1.0) + 滑らかなグラデーション
        let checkpoints: [Float] = [0.0, 0.25, 0.50, 0.75, 1.0]
        var disp = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                if y < h / 2 {
                    let band = min(checkpoints.count - 1, (x * checkpoints.count) / w)
                    disp[y * w + x] = checkpoints[band]
                } else {
                    disp[y * w + x] = Float(x) / Float(w - 1)
                }
            }
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("T2SRGBD16_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let outURL = tmpDir.appendingPathComponent("sample_rgbd.png")
        XCTAssertTrue(
            StereoImageIO.saveRGBDPNG(
                colorRGB: colorRGB,
                width: w,
                height: h,
                disparityMap: disp,
                depthW: w,
                depthH: h,
                to: outURL,
                depthGamma: 1.0
            )
        )

        guard let split = RGBDImageCodec.autoSplitRGBDFileIfApplicable(url: outURL) else {
            XCTFail("RGBDImageCodec.autoSplitRGBDFileIfApplicable must decode 16-bit RGB+D PNG written by 2DtoStereo")
            return
        }
        XCTAssertEqual(split.width, w)
        XCTAssertEqual(split.height, h)
        XCTAssertEqual(split.disparityValues.count, w * h)

        // StereoImageIO.saveRGBDPNG は DepthStereo / PanorStereo 規約 (0=near, 1=far = 1.0 - disp) へ変換して保存する
        var maxAbsErr: Float = 0.0
        for i in 0..<(w * h) {
            let expected = 1.0 - disp[i]
            maxAbsErr = max(maxAbsErr, abs(split.disparityValues[i] - expected))
        }
        XCTAssertLessThan(maxAbsErr, 1e-4, "16-bit RGB+D roundtrip maxAbsError must be < 1e-4 (got \(maxAbsErr))")
    }
}
