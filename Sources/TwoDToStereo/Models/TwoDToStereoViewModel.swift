import AppKit
import Combine
import CoreGraphics
import Foundation
import StereoCore
import StereoStudioCore
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// 2DtoStereo の中心状態管理・2D写真/動画3D変換・復元/彩色・一括バッチ・配信を統括する ViewModel
@MainActor
final class TwoDToStereoViewModel: ObservableObject {

    // MARK: - Workspace & File Browser

    @Published var workspaceRootFolder: URL? = nil
    @Published var browserNodes: [WorkspaceBrowserNode] = []
    @Published var flatMediaNodes: [WorkspaceBrowserNode] = []
    @Published var selectedNodeIDs: Set<String> = []
    @Published var activeItemID: String? = nil
    @Published var itemStatuses: [String: WorkspaceItemStatus] = [:]
    @Published var thumbnails: [String: NSImage] = [:]
    @Published var browserSearchText: String = ""
    @Published var browserFilterKind: MediaItemKind? = nil
    @Published var browserViewMode: WorkspaceBrowserViewMode = .compactList
    @Published var isShowingFileBrowser: Bool = false
    @Published var isShowingInspector: Bool = false
    @Published var fileBrowserWidth: CGFloat = 260
    @Published var selectedInspectorTab: TwoDToStereoInspectorTab = .convert2D3D
    @Published var lastDepthInferenceMs: Double = 0.0
    @Published var hasUnsavedFolderSettings: Bool = false
    @Published var hasDepthData: Bool = false

    // MARK: - Current Loaded Media & Preview

    @Published var currentMediaURL: URL? = nil
    @Published var currentSourceName: String = ""
    @Published var isVideoLoaded: Bool = false
    @Published var videoMetadata: VideoClipMetadata? = nil
    @Published var videoCurrentTimeSeconds: Double = 0.0
    @Published var isVideoPlaying: Bool = false
    @Published var videoActiveEngineLabel: String = ""
    @Published var activeDepthEngineLabel: String = ""

    @Published var previewImage: NSImage? = nil
    @Published var isComparingBefore: Bool = false
    @Published var isProcessing: Bool = false
    @Published var processingMessage: String = ""
    @Published var processingProgress: Double = 0.0
    @Published var statusMessage: String = ""
    @Published var errorMessage: String? = nil

    // MARK: - Display & Export Selection

    @Published var displayMode: StereoDisplayMode = .sbs {
        didSet {
            UserDefaults.standard.set(displayMode.persistenceKey, forKey: "T2S.displayModeKey")
            UserDefaults.standard.removeObject(forKey: "T2S.displayMode")
            if !isSyncingModes {
                isSyncingModes = true
                if let layout = displayMode.correspondingExportLayout, !isVideoLoaded {
                    exportLayout = layout
                }
                if isVideoLoaded {
                    videoExportFormat = displayMode.correspondingVideoExportFormat
                }
                isSyncingModes = false
            }
            rerenderCurrentDisplay()
        }
    }

    @Published var exportLayout: StereoExportLayout = .spatialPhoto {
        didSet {
            UserDefaults.standard.set(exportLayout.rawValue, forKey: "T2S.exportLayout")
            if !isSyncingModes, let mode = exportLayout.correspondingDisplayMode, !isVideoLoaded {
                isSyncingModes = true
                displayMode = mode
                isSyncingModes = false
                rerenderCurrentDisplay()
            }
        }
    }

    @Published var exportImageFormat: StereoExportImageFormat = .jpeg {
        didSet { UserDefaults.standard.set(exportImageFormat.rawValue, forKey: "T2S.exportImageFormat") }
    }

    @Published var videoExportFormat: StereoVideoExportFormat = .spatialVideo {
        didSet {
            UserDefaults.standard.set(videoExportFormat.rawValue, forKey: "T2S.videoExportFormat")
            if !isSyncingModes, let mode = videoExportFormat.correspondingDisplayMode, isVideoLoaded {
                isSyncingModes = true
                displayMode = mode
                isSyncingModes = false
                rerenderCurrentDisplay()
            }
        }
    }

    // MARK: - 2D → 3D Conversion Parameters

    @Published var virtualDepthBasePercent: Double = 3.0 {
        didSet { scheduleStage3ResynthesisIfNeeded() }
    }
    @Published var depthGamma: Double = 1.0 {
        didSet { scheduleStage3ResynthesisIfNeeded() }
    }
    @Published var windowShiftX: Double = 0.0
    @Published var isSwapped: Bool = false {
        didSet { rerenderCurrentDisplay() }
    }
    @Published var isNegativeInverted: Bool = false {
        didSet {
            guard !isSuppressingReactiveRebuild else { return }
            if isVideoLoaded {
                // 動画でも Stage 0 としてネガ反転後に深度推論から再実行する
                cachedBeforeCompareVideoLeftRGB = nil
                cachedBeforeCompareVideoRightRGB = nil
                seekVideoAndRender(to: videoCurrentTimeSeconds, resetSession: true, progressiveWarmup: true)
                return
            }
            // Stage 0 変更時は Stage 1（深度）を含む全下流キャッシュを確実に無効化し、ネガのまま深度推論されないことを保証
            invalidateAllPhotoPipelineCaches()
            if let url = currentMediaURL {
                loadPhoto(url: url, resetRecipe: false)
            }
        }
    }
    @Published var useLaMaCleanPlate: Bool = TwoDToStereoSettings.shared.useLaMaCleanPlate {
        didSet {
            TwoDToStereoSettings.shared.useLaMaCleanPlate = useLaMaCleanPlate
            scheduleStage3ResynthesisIfNeeded()
        }
    }
    @Published var autoCropBorders: Bool = TwoDToStereoSettings.shared.autoCropBorders {
        didSet {
            TwoDToStereoSettings.shared.autoCropBorders = autoCropBorders
            scheduleStage3ResynthesisIfNeeded()
        }
    }

    // MARK: - Disparity & Ergonomics Telemetry

    @Published var nearParallaxPercent: Double = 0.0
    @Published var farParallaxPercent: Double = 0.0
    @Published var hasWindowViolationRisk: Bool = false
    @Published var lastImageWidth: Int = 0
    @Published var lastImageHeight: Int = 0

    // MARK: - Video Specific Controls

    @Published var videoInputStereoSource: VideoInputStereoSource = .full2D
    @Published var videoTemporalSmoothing: Double = 0.85
    @Published var videoLockDepthRange: Bool = false
    @Published var videoAutoCutDetection: Bool = true
    @Published var videoPreserveHDR: Bool = true
    @Published var isExportingVideo: Bool = false
    @Published var videoExportProgress: Double = 0.0
    @Published var videoExportStatusText: String = ""

    // MARK: - Vintage Restoration / Deblur / AI Colorization

    @Published var printTone: VintagePrintTone = .original {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var autoLevelStrength: Double = 0.0 {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var localContrastStrength: Double = 0.0 {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var deblurStrength: Double = 0.0 {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var textureProtection: Double = 0.60 {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var colorMode: StereoColorizationMode = .off {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var colorStrength: Double = 0.70 {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }
    @Published var paperWarmth: Double = 0.30 {
        didSet { scheduleStage2MonoRestoreAndResynthIfNeeded() }
    }

    // MARK: - Batch Queue State (Photos & Videos)

    @Published var isBatchRunning: Bool = false
    @Published var batchProgress: TwoDToStereoBatchProcessor.BatchProgressSnapshot? = nil
    @Published var lastBatchSummary: TwoDToStereoBatchProcessor.BatchRunSummary? = nil
    @Published var batchCustomOutputFolder: URL? = nil
    @Published var batchPreserveSubfolders: Bool = true
    @Published var batchIncludeVideos: Bool = TwoDToStereoSettings.shared.batchIncludeVideos {
        didSet { TwoDToStereoSettings.shared.batchIncludeVideos = batchIncludeVideos }
    }

    // MARK: - Undo / Redo & Persistence

    @Published var undoState: RecipeUndoState = RecipeUndoState(canUndo: false, canRedo: false, undoActionName: nil, redoActionName: nil)
    @Published var lastSavedNotice: String = ""
    @Published var isDeliveringSpatial: Bool = false

    // MARK: - Internal 3-Stage Pipeline Caches & Coordinators
    // Stage 0: 入力正規化（元 RGB ＋ ネガポジ反転済み）
    private var cachedSourceRGB: [UInt8]? = nil
    private var cachedSourceW: Int = 0
    private var cachedSourceH: Int = 0
    // Stage 1: 単眼深度キャッシュ（Stage 0 のみに依存。復元・彩色変更で再推論しない）
    private var cachedDisparity: [Float]? = nil
    private var cachedDepthW: Int = 0
    private var cachedDepthH: Int = 0
    private var cachedFocusRatio: Double = 0.75
    private var cachedDisparitySamples: [DisparitySample] = []

    // Stage 2: 単眼復元・鮮鋭化・AI 彩色キャッシュ（Stage 0 から 1 回だけ実行）
    private var cachedStage2MonoRGB: [UInt8]? = nil

    // Stage 3: DIBR ＆ LaMa クリーンプレート合成済み L/R と、復元前立体比較用キャッシュ
    private var cachedSynthLeftRGB: [UInt8]? = nil
    private var cachedSynthRightRGB: [UInt8]? = nil
    private var cachedSynthW: Int = 0
    private var cachedSynthH: Int = 0
    private var cachedBeforeCompareLeftRGB: [UInt8]? = nil
    private var cachedBeforeCompareRightRGB: [UInt8]? = nil

    // スライダードラッグ中の軽量プレビュー＆確定時 LaMa 更新制御
    private var isSliderDragging: Bool = false
    private var needsLaMaFinalizeAfterDrag: Bool = false

    // 決定論的テスト・パイプライン検証用フック／カウンタ
    var photoDepthEstimatorOverride: (@Sendable (_ rgb: [UInt8], _ width: Int, _ height: Int) -> (disparity: [Float], width: Int, height: Int, engineName: String, elapsedMs: Double)?)? = nil
    var useBundledCoreMLForRestoration: Bool = true
    private(set) var depthInferenceExecutionCount: Int = 0
    private(set) var stage2MonoRestoreExecutionCount: Int = 0
    private(set) var stage3DIBRExecutionCount: Int = 0
    var hasCachedDepthDisparity: Bool { cachedDisparity != nil && cachedDepthW > 0 && cachedDepthH > 0 }
    var hasCachedStage2MonoRGB: Bool { cachedStage2MonoRGB != nil }

    // 動画プレビュー用キャッシュ
    private var cachedVideoFrameLeftRGB: [UInt8]? = nil
    private var cachedVideoFrameRightRGB: [UInt8]? = nil
    private var cachedBeforeCompareVideoLeftRGB: [UInt8]? = nil
    private var cachedBeforeCompareVideoRightRGB: [UInt8]? = nil
    private var cachedVideoFrameW: Int = 0
    private var cachedVideoFrameH: Int = 0
    private var cachedVideoRawRGB: [UInt8]? = nil

    private var folderSettingsDoc = WorkspaceFolderSettingsDocument()
    private let undoController = StereoRecipeUndoController()
    private let videoCoordinator = StereoVideoPlaybackCoordinator()
    let slideshowManager = SlideshowManager()

    private var isSyncingModes = false
    private var isSuppressingReactiveRebuild = false
    private var activePhotoLoadGeneration: Int = 0
    private var photoResynthTask: Task<Void, Never>? = nil
    private var photoPostTask: Task<Void, Never>? = nil
    private var thumbnailTask: Task<Void, Never>? = nil
    private var batchTask: Task<Void, Never>? = nil
    private var videoExportTask: Task<Void, Never>? = nil
    private let batchCancelFlag = LockedBoolFlag()
    private let videoExportCancelFlag = LockedBoolFlag()

    // MARK: - Computed Helpers

    var hasLoadedMedia: Bool {
        currentMediaURL != nil
    }

    var hasReadyDepthForExport: Bool {
        hasLoadedMedia && hasDepthData && !isProcessing && !isExportingVideo && !isBatchRunning
    }

    var shouldShowMissingDepthModelBanner: Bool {
        !TwoDToStereoDepthSynthesizer.shared.hasAnyCoreMLDepthModel
    }

    var filteredMediaNodes: [WorkspaceBrowserNode] {
        let q = browserSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return flatMediaNodes.filter { node in
            guard let item = node.item else { return false }
            if let fk = browserFilterKind, item.kind != fk { return false }
            if !q.isEmpty && !node.displayName.lowercased().contains(q) { return false }
            return true
        }
    }

    var resolvedBatchTargetItems: [TwoDToStereoMediaItem] {
        let allItems = flatMediaNodes.compactMap(\.item)
        let selectedItems: [TwoDToStereoMediaItem]
        if !selectedNodeIDs.isEmpty {
            selectedItems = allItems.filter { selectedNodeIDs.contains($0.id) }
        } else {
            selectedItems = allItems
        }
        return TwoDToStereoBatchProcessor.filterBatchItems(selectedItems, includeVideos: batchIncludeVideos)
    }

    var batchTargetPhotoCount: Int {
        resolvedBatchTargetItems.filter { $0.kind == .photo }.count
    }

    var batchTargetVideoCount: Int {
        resolvedBatchTargetItems.filter { $0.kind == .video }.count
    }

    var appliedToneOptions: VintageRestorationOptions {
        VintageRestorationOptions(
            autoLevelStrength: autoLevelStrength,
            localContrastStrength: localContrastStrength,
            printTone: printTone
        )
    }

    var appliedDetailOptions: StereoDetailRestorationOptions {
        StereoDetailRestorationOptions(
            deblurStrength: deblurStrength,
            textureProtection: textureProtection
        )
    }

    var appliedColorOptions: StereoColorizationOptions {
        StereoColorizationOptions(
            mode: colorMode.sanitizedFor2DToStereo,
            colorStrength: colorStrength,
            paperWarmth: paperWarmth
        )
    }

    // MARK: - Init

    init() {
        isSyncingModes = true
        if let savedKey = UserDefaults.standard.string(forKey: "T2S.displayModeKey") {
            self.displayMode = StereoDisplayMode(persistenceKey: savedKey) ?? .sbs
        } else if let legacyRaw = UserDefaults.standard.object(forKey: "T2S.displayMode") as? Int {
            let migrated = StereoDisplayMode.resolvedFromLegacyRawValue(legacyRaw)
            self.displayMode = migrated
            UserDefaults.standard.set(migrated.persistenceKey, forKey: "T2S.displayModeKey")
            UserDefaults.standard.removeObject(forKey: "T2S.displayMode")
        }
        if let raw = UserDefaults.standard.string(forKey: "T2S.exportLayout") {
            self.exportLayout = StereoExportLayout.resolved(fromRaw: raw)
        }
        if let raw = UserDefaults.standard.string(forKey: "T2S.exportImageFormat"),
           let fmt = StereoExportImageFormat(rawValue: raw) {
            self.exportImageFormat = fmt
        }
        if let raw = UserDefaults.standard.string(forKey: "T2S.videoExportFormat") {
            self.videoExportFormat = StereoVideoExportFormat.resolved(fromRaw: raw)
        }
        isSyncingModes = false
    }

    private func applyRenderedVideoFrame(_ out: StereoVideoPlaybackCoordinator.RenderedFrameResult) {
        self.videoCurrentTimeSeconds = out.actualSeconds
        self.videoActiveEngineLabel = out.engineName
        self.activeDepthEngineLabel = out.engineName
        self.cachedVideoFrameLeftRGB = out.leftRGB
        self.cachedVideoFrameRightRGB = out.rightRGB
        self.cachedBeforeCompareVideoLeftRGB = nil
        self.cachedBeforeCompareVideoRightRGB = nil
        self.cachedVideoFrameW = out.width
        self.cachedVideoFrameH = out.height
        self.cachedVideoRawRGB = out.baseRGB
        self.cachedDisparity = out.disparityMap
        self.cachedDepthW = out.depthW
        self.cachedDepthH = out.depthH
        self.hasDepthData = !out.disparityMap.isEmpty && out.depthW > 0 && out.depthH > 0
        self.cachedFocusRatio = out.focusRatio
        self.lastImageWidth = out.naturalWidth
        self.lastImageHeight = out.naturalHeight
        self.cachedDisparitySamples = out.disparitySamples
        self.nearParallaxPercent = out.nearParallaxPercent
        self.farParallaxPercent = out.farParallaxPercent
        self.hasWindowViolationRisk = false
        self.isProcessing = false
        self.rerenderCurrentDisplay()
    }

    // MARK: - Startup & Folder Handling

    func handleStartupAction() {
        let settings = TwoDToStereoSettings.shared
        switch settings.startupFolderAction {
        case .reopenLastFolder:
            if let url = settings.preferredInitialFolderURL() {
                setWorkspaceRootFolder(url)
            }
        case .showSheet:
            openWorkspaceFolderPanel()
        case .doNothing:
            break
        }
    }

    func openWorkspaceFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Open Folder")
        if let initDir = TwoDToStereoSettings.shared.preferredInitialFolderURL() {
            panel.directoryURL = initDir
        }
        if panel.runModal() == .OK, let url = panel.url {
            setWorkspaceRootFolder(url)
            isShowingFileBrowser = true
        }
    }

    func openSingleMediaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = SupportedMediaExtensions.allOpenableUTTypes
        if panel.runModal() == .OK, let url = panel.url {
            openMediaURL(url)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        guard let first = urls.first else { return }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), isDir.boolValue {
            setWorkspaceRootFolder(first)
            isShowingFileBrowser = true
            return
        }
        // 複数ファイルまたは単一ファイル
        if urls.count > 1 {
            let parent = first.deletingLastPathComponent()
            setWorkspaceRootFolder(parent)
            selectedNodeIDs = Set(urls.map { $0.standardizedFileURL.path })
        }
        openMediaURL(first)
    }

    func setWorkspaceRootFolder(_ folderURL: URL) {
        let std = folderURL.standardizedFileURL
        saveWorkspaceFolderSettings(silent: true)
        workspaceRootFolder = std
        isShowingFileBrowser = true
        TwoDToStereoSettings.shared.recordRecentWorkspaceFolder(std)
        folderSettingsDoc = TwoDToStereoLibraryManager.shared.loadFolderSettings(for: std)
        itemStatuses.removeAll()
        refreshWorkspaceTree()
    }

    func refreshWorkspaceTree() {
        guard let root = workspaceRootFolder else { return }
        let nodes = WorkspaceScanner.scanDirectory(root, customOutputFolder: batchCustomOutputFolder)
        browserNodes = nodes
        flatMediaNodes = WorkspaceScanner.flattenMediaNodes(nodes, excludeOutputFolders: true)
        // 保存済み設定（2DtoStereo_Settings.json）から処理済みステータスを自動復元
        for node in flatMediaNodes {
            guard let item = node.item else { continue }
            if itemStatuses[item.id] == nil,
               let saved = TwoDToStereoLibraryManager.recipe(for: item.url, in: folderSettingsDoc),
               saved.isProcessed == true {
                itemStatuses[item.id] = .completed
            }
        }
        startThumbnailPrefetch()
        if activeItemID == nil, let firstItem = flatMediaNodes.first?.item {
            selectAndOpenItem(firstItem)
        }
    }

    private func startThumbnailPrefetch() {
        thumbnailTask?.cancel()
        let items = flatMediaNodes.compactMap(\.item)
        thumbnailTask = Task { [weak self] in
            for item in items {
                if Task.isCancelled { break }
                guard let self else { break }
                if self.thumbnails[item.id] != nil { continue }
                if let img = await WorkspaceScanner.generateThumbnail(for: item) {
                    self.thumbnails[item.id] = img
                }
            }
        }
    }

    func resetToInitialState() {
        saveWorkspaceFolderSettings(silent: true)
        activePhotoLoadGeneration += 1
        stopVideoPlayback()
        videoCoordinator.teardownSession(releaseModel: TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration)
        photoResynthTask?.cancel()
        photoResynthTask = nil
        photoPostTask?.cancel()
        photoPostTask = nil
        thumbnailTask?.cancel()
        thumbnailTask = nil
        isProcessing = false
        processingMessage = ""
        processingProgress = 0.0
        workspaceRootFolder = nil
        browserNodes.removeAll()
        flatMediaNodes.removeAll()
        itemStatuses.removeAll()
        thumbnails.removeAll()
        folderSettingsDoc = WorkspaceFolderSettingsDocument()
        browserSearchText = ""
        browserFilterKind = nil
        batchProgress = nil
        lastBatchSummary = nil
        hasUnsavedFolderSettings = false
        isShowingFileBrowser = false
        isShowingInspector = false
        currentMediaURL = nil
        currentSourceName = ""
        activeItemID = nil
        selectedNodeIDs.removeAll()
        isVideoLoaded = false
        videoMetadata = nil
        videoCurrentTimeSeconds = 0.0
        videoActiveEngineLabel = ""
        activeDepthEngineLabel = ""
        lastImageWidth = 0
        lastImageHeight = 0
        lastDepthInferenceMs = 0.0
        nearParallaxPercent = 0.0
        farParallaxPercent = 0.0
        hasWindowViolationRisk = false
        isComparingBefore = false
        previewImage = nil
        cachedSourceRGB = nil
        cachedSourceW = 0
        cachedSourceH = 0
        cachedDisparity = nil
        cachedDepthW = 0
        cachedDepthH = 0
        hasDepthData = false
        cachedDisparitySamples.removeAll()
        cachedStage2MonoRGB = nil
        cachedSynthLeftRGB = nil
        cachedSynthRightRGB = nil
        cachedSynthW = 0
        cachedSynthH = 0
        cachedBeforeCompareLeftRGB = nil
        cachedBeforeCompareRightRGB = nil
        isSliderDragging = false
        needsLaMaFinalizeAfterDrag = false
        cachedVideoFrameLeftRGB = nil
        cachedVideoFrameRightRGB = nil
        cachedBeforeCompareVideoLeftRGB = nil
        cachedBeforeCompareVideoRightRGB = nil
        cachedVideoFrameW = 0
        cachedVideoFrameH = 0
        cachedVideoRawRGB = nil
        errorMessage = nil
        statusMessage = ""
        undoState = undoController.clear()
    }

    // MARK: - Media Selection & Navigation

    func selectAndOpenItem(_ item: TwoDToStereoMediaItem) {
        saveCurrentRecipeToFolderDoc()
        activeItemID = item.id
        if selectedNodeIDs.count <= 1 {
            selectedNodeIDs = [item.id]
        }
        openMediaURL(item.url)
    }

    func openMediaURL(_ url: URL) {
        let std = url.standardizedFileURL
        guard let kind = SupportedMediaExtensions.mediaKind(for: std) else {
            errorMessage = "未対応のファイル形式です: \(std.lastPathComponent)"
            return
        }
        errorMessage = nil
        hasDepthData = false
        cachedDisparity = nil
        cachedDepthW = 0
        cachedDepthH = 0
        currentMediaURL = std
        currentSourceName = std.lastPathComponent
        activeItemID = std.path
        isShowingInspector = true
        undoState = undoController.clear()

        // フォルダ設定またはサイドカーからレシピ復元（NFC/NFD 正規化キー対応）
        let savedRecipe = TwoDToStereoLibraryManager.recipe(for: std, in: folderSettingsDoc)
            ?? TwoDToStereoLibraryManager.shared.loadSidecar(for: std)
        if let savedRecipe {
            applyRecipe(savedRecipe, triggerRender: false)
        } else if !TwoDToStereoSettings.shared.keepRecipeAcrossImages {
            applyRecipe(MediaItemRecipe(), triggerRender: false)
        }

        switch kind {
        case .photo:
            stopVideoPlayback()
            isVideoLoaded = false
            videoMetadata = nil
            loadPhoto(url: std, resetRecipe: false)
        case .video:
            isVideoLoaded = true
            cachedSourceRGB = nil
            cachedSynthLeftRGB = nil
            cachedSynthRightRGB = nil
            loadVideo(url: std)
        }
    }

    func selectNextItem() {
        let list = filteredMediaNodes.compactMap(\.item)
        guard !list.isEmpty else { return }
        if let cur = activeItemID, let idx = list.firstIndex(where: { $0.id == cur }) {
            let next = list[(idx + 1) % list.count]
            selectAndOpenItem(next)
        } else {
            selectAndOpenItem(list[0])
        }
    }

    func selectPreviousItem() {
        let list = filteredMediaNodes.compactMap(\.item)
        guard !list.isEmpty else { return }
        if let cur = activeItemID, let idx = list.firstIndex(where: { $0.id == cur }) {
            let prev = list[(idx - 1 + list.count) % list.count]
            selectAndOpenItem(prev)
        } else {
            selectAndOpenItem(list[0])
        }
    }

    // MARK: - 2D Photo → 3D Monocular-First 4-Stage Pipeline

    /// Stage 0（ネガポジ反転切替等）に伴う全下流キャッシュ（Stage 1 深度・Stage 2 単眼復元・Stage 3 DIBR）の確実な無効化
    func invalidateAllPhotoPipelineCaches() {
        photoResynthTask?.cancel()
        photoPostTask?.cancel()
        cachedSourceRGB = nil
        cachedSourceW = 0
        cachedSourceH = 0
        cachedDisparity = nil
        cachedDepthW = 0
        cachedDepthH = 0
        hasDepthData = false
        cachedDisparitySamples.removeAll()
        cachedStage2MonoRGB = nil
        cachedSynthLeftRGB = nil
        cachedSynthRightRGB = nil
        cachedSynthW = 0
        cachedSynthH = 0
        cachedBeforeCompareLeftRGB = nil
        cachedBeforeCompareRightRGB = nil
        needsLaMaFinalizeAfterDrag = false
    }

    func loadPhoto(url: URL, resetRecipe: Bool = false) {
        activePhotoLoadGeneration += 1
        let gen = activePhotoLoadGeneration
        photoResynthTask?.cancel()
        photoPostTask?.cancel()

        if resetRecipe {
            applyRecipe(MediaItemRecipe(), triggerRender: false)
        }

        isProcessing = true
        processingProgress = 0.1
        processingMessage = "画像を読み込み・AI 深度推定中..."
        let engine = TwoDToStereoSettings.shared.preferredDepthEngine
        let releaseAfter = TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration
        let negInv = isNegativeInverted
        let basePct = virtualDepthBasePercent
        let gamma = depthGamma
        let lama = useLaMaCleanPlate
        let crop = autoCropBorders
        let toneOpts = appliedToneOptions
        let detailOpts = appliedDetailOptions
        let colorOpts = appliedColorOptions
        let customEstimator = photoDepthEstimatorOverride
        let useCoreMLRestore = useBundledCoreMLForRestoration

        Task { [weak self] in
            let result: Result<(
                stage0RGB: [UInt8], w: Int, h: Int,
                disp: [Float], dw: Int, dh: Int, engineName: String, elapsedMs: Double,
                focusRatio: Double, samples: [DisparitySample],
                erg: StereoWindowOptimizer.WindowErgonomicsResult,
                stage2MonoRGB: [UInt8], didRunStage2: Bool,
                synthL: [UInt8], synthR: [UInt8]
            ), Error> = await Task.detached(priority: .userInitiated) {
                guard let (rawRGB, w, h) = StereoImageIO.loadNormalizedRGB(url: url) else {
                    return .failure(NSError(domain: "2DtoStereo", code: -1, userInfo: [NSLocalizedDescriptionKey: "画像をデコードできませんでした"]))
                }
                // Stage 0: 入力正規化（ネガポジ反転）
                var stage0RGB = rawRGB
                if negInv {
                    StereoImageComposer.invertNegativeRGB(&stage0RGB)
                }
                // Stage 1: 単眼深度推定（Stage 0 に対して 1 回だけ実行）
                let estTuple: (disparity: [Float], width: Int, height: Int, engineName: String, elapsedMs: Double)?
                if let customEstimator {
                    estTuple = customEstimator(stage0RGB, w, h)
                } else if let e = TwoDToStereoDepthSynthesizer.shared.estimateDisparity(
                    rgb: stage0RGB,
                    width: w,
                    height: h,
                    preferredEngine: engine,
                    releaseAfterInference: releaseAfter
                ) {
                    estTuple = (e.disparity, e.width, e.height, e.engineName, e.elapsedMs)
                } else {
                    estTuple = nil
                }
                guard let est = estTuple else {
                    return .failure(NSError(domain: "2DtoStereo", code: -2, userInfo: [NSLocalizedDescriptionKey: "AI 深度推定に失敗しました"]))
                }
                let setup = StereoWindowOptimizer.computeDepthWindowSetup(
                    disparityMap: est.disparity,
                    depthW: est.width,
                    depthH: est.height,
                    imageWidth: w,
                    imageHeight: h,
                    targetDisparityPercent: basePct,
                    depthGamma: gamma
                )
                // Stage 2: 単眼ファースト復元・鮮鋭化・AI 彩色（1 回だけ実行）
                let needsStage2 = !toneOpts.isIdentity || !detailOpts.isIdentity || !colorOpts.isIdentity
                let stage2MonoRGB: [UInt8]
                if needsStage2 {
                    stage2MonoRGB = StereoVintageRestorationEngine.applyMonoPipeline(
                        rgb: stage0RGB,
                        width: w,
                        height: h,
                        toneOptions: toneOpts,
                        detailOptions: detailOpts,
                        colorOptions: colorOpts,
                        useBundledCoreML: useCoreMLRestore
                    )
                } else {
                    stage2MonoRGB = stage0RGB
                }
                // Stage 3: 復元・彩色済み単眼 RGB ＋ Stage 1 深度から DIBR ＆ 高解像度 ROI タイル LaMa クリーンプレート合成
                let (sL, sR) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
                    baseRGB: stage2MonoRGB,
                    width: w,
                    height: h,
                    disparityMap: est.disparity,
                    depthW: est.width,
                    depthH: est.height,
                    targetDisparityPercent: basePct,
                    depthGamma: gamma,
                    focusRatio: setup.focusRatio,
                    useLaMaCleanPlate: lama,
                    autoCropBorders: crop,
                    highResCleanPlate: lama
                )
                if releaseAfter {
                    TwoDToStereoDepthSynthesizer.shared.releaseCachedModels()
                }
                let erg = StereoWindowOptimizer.WindowErgonomicsResult(
                    hasWindowViolationRisk: setup.hasWindowViolationRisk,
                    requiresFloatingWindow: setup.requiresFloatingWindow,
                    dispRangePct: setup.dispRangePct,
                    nearPct: setup.nearPct,
                    farPct: setup.farPct
                )
                return .success((stage0RGB, w, h, est.disparity, est.width, est.height, est.engineName, est.elapsedMs, setup.focusRatio, setup.samples, erg, stage2MonoRGB, needsStage2, sL, sR))
            }.value

            guard let self, self.activePhotoLoadGeneration == gen else { return }
            self.isProcessing = false
            self.processingProgress = 1.0
            switch result {
            case .success(let res):
                self.depthInferenceExecutionCount += 1
                if res.didRunStage2 { self.stage2MonoRestoreExecutionCount += 1 }
                self.stage3DIBRExecutionCount += 1
                self.cachedSourceRGB = res.stage0RGB
                self.cachedSourceW = res.w
                self.cachedSourceH = res.h
                self.cachedDisparity = res.disp
                self.cachedDepthW = res.dw
                self.cachedDepthH = res.dh
                self.hasDepthData = !res.disp.isEmpty && res.dw > 0 && res.dh > 0
                self.cachedFocusRatio = res.focusRatio
                self.cachedDisparitySamples = res.samples
                self.cachedStage2MonoRGB = res.stage2MonoRGB
                self.cachedSynthLeftRGB = res.synthL
                self.cachedSynthRightRGB = res.synthR
                self.cachedSynthW = res.w
                self.cachedSynthH = res.h
                self.cachedBeforeCompareLeftRGB = nil
                self.cachedBeforeCompareRightRGB = nil
                self.lastImageWidth = res.w
                self.lastImageHeight = res.h
                self.activeDepthEngineLabel = res.engineName
                self.lastDepthInferenceMs = res.elapsedMs
                self.nearParallaxPercent = res.erg.nearPct
                self.farParallaxPercent = res.erg.farPct
                self.hasWindowViolationRisk = res.erg.hasWindowViolationRisk
                self.statusMessage = "\(res.w)×\(res.h) · \(res.engineName)"
                if let id = self.activeItemID {
                    self.itemStatuses[id] = .completed
                }
                self.saveCurrentRecipeToFolderDoc(markProcessed: true, engineName: res.engineName)
                self.rerenderCurrentDisplay()
            case .failure(let err):
                self.errorMessage = err.localizedDescription
                if let id = self.activeItemID {
                    self.itemStatuses[id] = .failed(err.localizedDescription)
                }
            }
        }
    }

    func rerunCurrentConversion() {
        if isVideoLoaded {
            refreshVideoEngineAndReprocess()
        } else if let url = currentMediaURL {
            loadPhoto(url: url, resetRecipe: false)
        }
    }

    /// Stage 3 のみ再合成（Stage 1 深度キャッシュと Stage 2 単眼復元キャッシュをそのまま再利用）
    private func scheduleStage3ResynthesisIfNeeded(forceLaMaUpdate: Bool = false) {
        guard !isSuppressingReactiveRebuild else { return }
        if isVideoLoaded {
            seekVideoAndRender(to: videoCurrentTimeSeconds, resetSession: false, progressiveWarmup: false)
            return
        }
        guard let monoRGB = cachedStage2MonoRGB ?? cachedSourceRGB,
              let disp = cachedDisparity,
              cachedSourceW > 0, cachedDepthW > 0 else { return }
        let w = cachedSourceW, h = cachedSourceH
        let dw = cachedDepthW, dh = cachedDepthH
        let basePct = virtualDepthBasePercent
        let gamma = depthGamma
        let effectiveLaMa = forceLaMaUpdate ? useLaMaCleanPlate : (isSliderDragging ? false : useLaMaCleanPlate)
        if isSliderDragging && useLaMaCleanPlate {
            needsLaMaFinalizeAfterDrag = true
        }
        let crop = autoCropBorders

        // Stereo Base / Gamma / Crop が変わるため復元前立体比較キャッシュを無効化
        cachedBeforeCompareLeftRGB = nil
        cachedBeforeCompareRightRGB = nil

        photoResynthTask?.cancel()
        photoResynthTask = Task { [weak self] in
            if !forceLaMaUpdate {
                try? await Task.sleep(nanoseconds: 55_000_000)
            }
            if Task.isCancelled { return }
            let out = await Task.detached(priority: .userInitiated) {
                let setup = StereoWindowOptimizer.computeDepthWindowSetup(
                    disparityMap: disp,
                    depthW: dw,
                    depthH: dh,
                    imageWidth: w,
                    imageHeight: h,
                    targetDisparityPercent: basePct,
                    depthGamma: gamma
                )
                let (sL, sR) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
                    baseRGB: monoRGB,
                    width: w,
                    height: h,
                    disparityMap: disp,
                    depthW: dw,
                    depthH: dh,
                    targetDisparityPercent: basePct,
                    depthGamma: gamma,
                    focusRatio: setup.focusRatio,
                    useLaMaCleanPlate: effectiveLaMa,
                    autoCropBorders: crop,
                    highResCleanPlate: effectiveLaMa
                )
                return (setup, sL, sR)
            }.value
            if Task.isCancelled { return }
            guard let self else { return }
            self.stage3DIBRExecutionCount += 1
            self.cachedFocusRatio = out.0.focusRatio
            self.cachedDisparitySamples = out.0.samples
            self.nearParallaxPercent = out.0.nearPct
            self.farParallaxPercent = out.0.farPct
            self.hasWindowViolationRisk = out.0.hasWindowViolationRisk
            self.cachedSynthLeftRGB = out.1
            self.cachedSynthRightRGB = out.2
            self.cachedSynthW = w
            self.cachedSynthH = h
            self.rerenderCurrentDisplay()
        }
    }

    /// Stage 2（単眼復元・鮮鋭化・AI 彩色）→ Stage 3（DIBR）のみ更新（Stage 1 深度は絶対に再推論しない）
    private func scheduleStage2MonoRestoreAndResynthIfNeeded() {
        guard !isSuppressingReactiveRebuild else { return }
        if isVideoLoaded {
            // 動画停止中（現在フレームキャッシュ済み）なら深度再推論なしで単眼復元・彩色 → DIBR を即時反映
            guard let stage0 = cachedVideoRawRGB,
                  let disp = cachedDisparity,
                  cachedVideoFrameW > 0, cachedDepthW > 0 else { return }
            let w = cachedVideoFrameW, h = cachedVideoFrameH
            let dw = cachedDepthW, dh = cachedDepthH
            let basePct = virtualDepthBasePercent
            let gamma = depthGamma
            let focus = cachedFocusRatio
            let crop = autoCropBorders
            let toneOpts = appliedToneOptions
            let detailOpts = appliedDetailOptions
            let colorOpts = appliedColorOptions
            let livePlaying = isVideoPlaying
            let smooth = videoTemporalSmoothing
            let useCoreMLRestore = useBundledCoreMLForRestoration

            photoPostTask?.cancel()
            photoPostTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 70_000_000)
                if Task.isCancelled { return }
                let out = await Task.detached(priority: .userInitiated) { () -> (leftRGB: [UInt8], rightRGB: [UInt8]) in
                    let mono = StereoVintageRestorationEngine.applyVideoMonoPipeline(
                        stage0RGB: stage0,
                        width: w,
                        height: h,
                        toneOptions: toneOpts,
                        detailOptions: detailOpts,
                        colorOptions: colorOpts,
                        isLivePlayback: livePlaying,
                        chromaSmoother: nil,
                        isSceneCut: true,
                        temporalSmoothing: smooth,
                        useBundledCoreML: useCoreMLRestore
                    )
                    return TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
                        baseRGB: mono,
                        width: w,
                        height: h,
                        disparityMap: disp,
                        depthW: dw,
                        depthH: dh,
                        targetDisparityPercent: basePct,
                        depthGamma: gamma,
                        focusRatio: focus,
                        useLaMaCleanPlate: false,
                        autoCropBorders: crop
                    )
                }.value
                if Task.isCancelled { return }
                guard let self, self.isVideoLoaded else { return }
                self.stage2MonoRestoreExecutionCount += 1
                self.cachedVideoFrameLeftRGB = out.leftRGB
                self.cachedVideoFrameRightRGB = out.rightRGB
                self.rerenderCurrentDisplay()
            }
            return
        }
        guard let stage0RGB = cachedSourceRGB,
              let disp = cachedDisparity,
              cachedSourceW > 0, cachedDepthW > 0 else { return }
        let w = cachedSourceW, h = cachedSourceH
        let dw = cachedDepthW, dh = cachedDepthH
        let basePct = virtualDepthBasePercent
        let gamma = depthGamma
        let focus = cachedFocusRatio
        let effectiveLaMa = isSliderDragging ? false : useLaMaCleanPlate
        if isSliderDragging && useLaMaCleanPlate {
            needsLaMaFinalizeAfterDrag = true
        }
        let crop = autoCropBorders
        let toneOpts = appliedToneOptions
        let detailOpts = appliedDetailOptions
        let colorOpts = appliedColorOptions
        let useCoreMLRestore = useBundledCoreMLForRestoration
        let releaseAfter = TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration

        photoPostTask?.cancel()
        photoPostTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 70_000_000)
            if Task.isCancelled { return }
            let out = await Task.detached(priority: .userInitiated) { () -> (mono: [UInt8], left: [UInt8], right: [UInt8]) in
                let mono: [UInt8]
                if toneOpts.isIdentity && detailOpts.isIdentity && colorOpts.isIdentity {
                    mono = stage0RGB
                } else {
                    mono = StereoVintageRestorationEngine.applyMonoPipeline(
                        rgb: stage0RGB,
                        width: w,
                        height: h,
                        toneOptions: toneOpts,
                        detailOptions: detailOpts,
                        colorOptions: colorOpts,
                        useBundledCoreML: useCoreMLRestore
                    )
                }
                let (sL, sR) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
                    baseRGB: mono,
                    width: w,
                    height: h,
                    disparityMap: disp,
                    depthW: dw,
                    depthH: dh,
                    targetDisparityPercent: basePct,
                    depthGamma: gamma,
                    focusRatio: focus,
                    useLaMaCleanPlate: effectiveLaMa,
                    autoCropBorders: crop,
                    highResCleanPlate: effectiveLaMa
                )
                if releaseAfter {
                    TwoDToStereoDepthSynthesizer.shared.releaseCachedModels()
                }
                return (mono, sL, sR)
            }.value
            if Task.isCancelled { return }
            guard let self else { return }
            self.stage2MonoRestoreExecutionCount += 1
            self.stage3DIBRExecutionCount += 1
            self.cachedStage2MonoRGB = out.mono
            self.cachedSynthLeftRGB = out.left
            self.cachedSynthRightRGB = out.right
            self.cachedSynthW = w
            self.cachedSynthH = h
            self.rerenderCurrentDisplay()
        }
    }

    /// 復元前立体比較用の L/R ペア（Stage 0 無加工 RGB ＋ 同一 Stage 1 深度から軽量 DIBR）を遅延生成・取得する
    private func resolveBeforeCompareStereoPair() -> (left: [UInt8], right: [UInt8], width: Int, height: Int)? {
        if let bl = cachedBeforeCompareLeftRGB, let br = cachedBeforeCompareRightRGB, cachedSynthW > 0 {
            return (bl, br, cachedSynthW, cachedSynthH)
        }
        guard let stage0 = cachedSourceRGB,
              let disp = cachedDisparity,
              cachedSourceW > 0, cachedDepthW > 0 else { return nil }
        let (bl, br) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
            baseRGB: stage0,
            width: cachedSourceW,
            height: cachedSourceH,
            disparityMap: disp,
            depthW: cachedDepthW,
            depthH: cachedDepthH,
            targetDisparityPercent: virtualDepthBasePercent,
            depthGamma: depthGamma,
            focusRatio: cachedFocusRatio,
            useLaMaCleanPlate: false,
            autoCropBorders: autoCropBorders
        )
        cachedBeforeCompareLeftRGB = bl
        cachedBeforeCompareRightRGB = br
        return (bl, br, cachedSourceW, cachedSourceH)
    }

    /// 動画モードでの復元前立体比較用 L/R ペア（Stage 0 無加工フレーム ＋ 同一深度からの軽量 DIBR）を遅延生成・取得する
    private func resolveBeforeCompareVideoStereoPair() -> (left: [UInt8], right: [UInt8], width: Int, height: Int)? {
        if let bl = cachedBeforeCompareVideoLeftRGB, let br = cachedBeforeCompareVideoRightRGB, cachedVideoFrameW > 0 {
            return (bl, br, cachedVideoFrameW, cachedVideoFrameH)
        }
        guard let stage0 = cachedVideoRawRGB,
              let disp = cachedDisparity,
              cachedVideoFrameW > 0, cachedDepthW > 0 else { return nil }
        let (bl, br) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
            baseRGB: stage0,
            width: cachedVideoFrameW,
            height: cachedVideoFrameH,
            disparityMap: disp,
            depthW: cachedDepthW,
            depthH: cachedDepthH,
            targetDisparityPercent: virtualDepthBasePercent,
            depthGamma: depthGamma,
            focusRatio: cachedFocusRatio,
            useLaMaCleanPlate: false,
            autoCropBorders: autoCropBorders
        )
        cachedBeforeCompareVideoLeftRGB = bl
        cachedBeforeCompareVideoRightRGB = br
        return (bl, br, cachedVideoFrameW, cachedVideoFrameH)
    }

    // MARK: - Realtime Preview Rendering & Zero-Latency Window Drag

    func updateRealtimeDragPreview() {
        guard !isVideoLoaded else { return }
        let pair: (left: [UInt8], right: [UInt8], width: Int, height: Int)?
        if isComparingBefore {
            pair = resolveBeforeCompareStereoPair()
        } else if let rL = cachedSynthLeftRGB, let rR = cachedSynthRightRGB, cachedSynthW > 0 {
            pair = (rL, rR, cachedSynthW, cachedSynthH)
        } else {
            pair = nil
        }
        guard let pair else { return }
        let depthTuple: (disparity: [Float], width: Int, height: Int, gamma: Double)? = cachedDisparity.map {
            ($0, cachedDepthW, cachedDepthH, depthGamma)
        }
        if let res = StereoWindowOptimizer.renderFastDragPreview(
            rectLeftRGB: pair.left,
            rectRightRGB: pair.right,
            rectWidth: pair.width,
            rectHeight: pair.height,
            baseWidth: pair.width,
            fullImageWidth: pair.width,
            fullImageHeight: pair.height,
            shiftX: windowShiftX,
            displayMode: displayMode,
            isSwapped: isSwapped,
            isNegativeInverted: false,
            restorationOptions: VintageRestorationOptions(),
            disparitySamples: cachedDisparitySamples,
            depthMap: depthTuple
        ) {
            previewImage = res.image
            nearParallaxPercent = res.ergonomics.nearPct
            farParallaxPercent = res.ergonomics.farPct
            hasWindowViolationRisk = res.ergonomics.hasWindowViolationRisk
        }
    }

    func rerenderCurrentDisplay() {
        let depthTuple: (disparity: [Float], width: Int, height: Int, gamma: Double)? = cachedDisparity.map {
            ($0, cachedDepthW, cachedDepthH, depthGamma)
        }

        if isVideoLoaded {
            if isComparingBefore {
                guard let beforePair = resolveBeforeCompareVideoStereoPair() else { return }
                previewImage = StereoImageComposer.renderPreviewNSImage(
                    left: beforePair.left,
                    right: beforePair.right,
                    width: beforePair.width,
                    height: beforePair.height,
                    mode: displayMode,
                    isSwapped: isSwapped,
                    transparentCorners: false,
                    depthMap: depthTuple
                )
                return
            }
            guard let l = cachedVideoFrameLeftRGB, let r = cachedVideoFrameRightRGB, cachedVideoFrameW > 0 else { return }
            previewImage = StereoImageComposer.renderPreviewNSImage(
                left: l,
                right: r,
                width: cachedVideoFrameW,
                height: cachedVideoFrameH,
                mode: displayMode,
                isSwapped: isSwapped,
                transparentCorners: false,
                depthMap: depthTuple
            )
            return
        }

        // 静止画：「復元前と比較」時は Stage 0（無加工）＋同一深度からの軽量 DIBR L/R ペアで立体視比較
        if isComparingBefore {
            guard let beforePair = resolveBeforeCompareStereoPair() else { return }
            if abs(windowShiftX) > 0.5 {
                updateRealtimeDragPreview()
                return
            }
            previewImage = StereoImageComposer.renderPreviewNSImage(
                left: beforePair.left,
                right: beforePair.right,
                width: beforePair.width,
                height: beforePair.height,
                mode: displayMode,
                isSwapped: isSwapped,
                transparentCorners: false,
                depthMap: depthTuple
            )
            return
        }

        guard let rL = cachedSynthLeftRGB,
              let rR = cachedSynthRightRGB,
              cachedSynthW > 0 else { return }

        if abs(windowShiftX) > 0.5 {
            updateRealtimeDragPreview()
            return
        }
        previewImage = StereoImageComposer.renderPreviewNSImage(
            left: rL,
            right: rR,
            width: cachedSynthW,
            height: cachedSynthH,
            mode: displayMode,
            isSwapped: isSwapped,
            transparentCorners: false,
            depthMap: depthTuple
        )
    }

    // MARK: - 2D Video → 3D Controls

    func loadVideo(url: URL) {
        isProcessing = true
        processingMessage = "動画を読み込み中..."
        let engine = TwoDToStereoSettings.shared.preferredDepthEngine
        let releaseOnCancel = TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration
        videoCoordinator.startLoadVideo(
            url: url,
            preferredEngine: engine,
            releaseModelOnCancel: releaseOnCancel
        ) { [weak self] event in
            guard let self else { return }
            switch event {
            case .failed(let failedURL):
                self.isProcessing = false
                self.errorMessage = "動画を読み込めませんでした: \(failedURL.lastPathComponent)"
            case .ready(_, let meta, let engineName):
                self.videoMetadata = meta
                self.videoActiveEngineLabel = engineName
                self.activeDepthEngineLabel = engineName
                self.lastImageWidth = meta.naturalWidth
                self.lastImageHeight = meta.naturalHeight
                self.statusMessage = "\(meta.naturalWidth)×\(meta.naturalHeight) · \(engineName)"
                self.seekVideoAndRender(to: 0.0, resetSession: true, progressiveWarmup: true)
            }
        }
    }

    func toggleVideoPlayback() {
        guard isVideoLoaded, let meta = videoMetadata else { return }
        if isVideoPlaying {
            stopVideoPlayback()
        } else {
            isVideoPlaying = true
            videoCoordinator.startPlayback(
                durationSeconds: meta.durationSeconds,
                nominalFPS: meta.nominalFPS,
                resetTemporalStateIfNeeded: false,
                currentTimeProvider: { [weak self] in self?.videoCurrentTimeSeconds ?? 0.0 },
                onAdvanceToTime: { [weak self] nextT in
                    guard let self else { return }
                    self.videoCurrentTimeSeconds = nextT
                    self.seekVideoAndRender(to: nextT, resetSession: false, progressiveWarmup: false, isPlaybackFrame: true)
                },
                onPlaybackEnded: { [weak self] in
                    self?.isVideoPlaying = false
                }
            )
        }
    }

    func stopVideoPlayback() {
        videoCoordinator.stopPlayback()
        isVideoPlaying = false
    }

    func seekVideoAndRender(
        to seconds: Double,
        resetSession: Bool,
        progressiveWarmup: Bool,
        isPlaybackFrame: Bool = false
    ) {
        guard isVideoLoaded, let url = currentMediaURL, let meta = videoMetadata else { return }
        videoCurrentTimeSeconds = seconds
        let req = StereoVideoPlaybackCoordinator.SeekRequest(
            url: url,
            metadata: meta,
            seconds: seconds,
            resetSession: resetSession,
            isPlaybackFrame: isPlaybackFrame,
            progressiveWarmup: progressiveWarmup,
            preferredEngine: TwoDToStereoSettings.shared.preferredDepthEngine,
            targetDisparityPercent: virtualDepthBasePercent,
            depthGamma: depthGamma,
            temporalSmoothing: videoTemporalSmoothing,
            lockDepthRange: videoLockDepthRange,
            autoCutDetection: videoAutoCutDetection,
            inputSource: videoInputStereoSource,
            isNegativeInverted: isNegativeInverted,
            toneOptions: appliedToneOptions,
            detailOptions: appliedDetailOptions,
            colorOptions: appliedColorOptions
        )
        videoCoordinator.seekAndRender(request: req) { [weak self] out in
            self?.applyRenderedVideoFrame(out)
        }
    }

    func refreshVideoEngineAndReprocess() {
        guard isVideoLoaded else { return }
        let name = videoCoordinator.refreshEngine(preferredEngine: TwoDToStereoSettings.shared.preferredDepthEngine)
        if !name.isEmpty {
            videoActiveEngineLabel = name
            activeDepthEngineLabel = name
        }
        seekVideoAndRender(to: videoCurrentTimeSeconds, resetSession: true, progressiveWarmup: true)
    }

    func stepVideoFrame(deltaFrames: Int) {
        guard isVideoLoaded, let meta = videoMetadata else { return }
        stopVideoPlayback()
        let fps = max(1.0, meta.nominalFPS)
        let next = min(meta.durationSeconds, max(0.0, videoCurrentTimeSeconds + Double(deltaFrames) / fps))
        seekVideoAndRender(to: next, resetSession: false, progressiveWarmup: false)
    }

    /// 出力フォルダ（2DtoStereo_Output またはカスタム）へワンクリックでクイック書き出し
    func quickExportToWorkspaceOutput() {
        guard let url = currentMediaURL else { return }
        let outputRoot: URL
        if let custom = batchCustomOutputFolder {
            outputRoot = custom
        } else if let ws = workspaceRootFolder {
            outputRoot = ws.appendingPathComponent(WorkspaceScanner.defaultOutputFolderName, isDirectory: true)
        } else {
            outputRoot = url.deletingLastPathComponent().appendingPathComponent(WorkspaceScanner.defaultOutputFolderName, isDirectory: true)
        }
        if isVideoLoaded {
            guard let meta = videoMetadata else { return }
            try? FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
            let stem = url.deletingPathExtension().lastPathComponent
            let outURL = outputRoot.appendingPathComponent("\(stem)\(videoExportFormat.suffix).\(videoExportFormat.fileExtension)")
            runVideoExport(to: outURL, sourceURL: url, meta: meta)
        } else {
            runSinglePhotoExportToDirectory(outputRoot)
        }
    }

    /// SpatialDeliveryMenuButton 向けの配信アイテム準備（写真・動画対応）
    func prepareCurrentMediaForDelivery() async throws -> [SpatialDeliveryItem] {
        guard let url = currentMediaURL else {
            throw NSError(domain: "2DtoStereo", code: -40, userInfo: [NSLocalizedDescriptionKey: "メディアが読み込まれていません"])
        }
        let stem = url.deletingPathExtension().lastPathComponent
        if isVideoLoaded, let meta = videoMetadata {
            let ext = videoExportFormat.fileExtension
            let tmpURL = try SpatialDeliveryService.makeTemporaryDeliveryURL(filename: "\(stem)\(videoExportFormat.suffix)", ext: ext)
            let saved = try await TwoDToStereoVideoProcessor.shared.exportVideo(
                sourceURL: url,
                outputURL: tmpURL,
                metadata: meta,
                format: videoExportFormat,
                preferredEngine: TwoDToStereoSettings.shared.preferredDepthEngine,
                virtualDepthBasePercent: virtualDepthBasePercent,
                depthGamma: depthGamma,
                temporalSmoothing: videoTemporalSmoothing,
                lockDepthRange: videoLockDepthRange,
                autoCutDetection: videoAutoCutDetection,
                isSwapped: isSwapped,
                isNegativeInverted: isNegativeInverted,
                inputSource: videoInputStereoSource,
                preserveHDR: videoPreserveHDR,
                toneOptions: appliedToneOptions,
                detailOptions: appliedDetailOptions,
                colorOptions: appliedColorOptions,
                useLaMaCleanPlate: useLaMaCleanPlate,
                autoCropBorders: autoCropBorders,
                releaseAfterExport: TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration,
                shouldCancel: { false }
            ) { _, _, _, _ in }
            let kind: SpatialDeliverableKind = (videoExportFormat == .spatialVideo) ? .spatialVideo : .video
            return [SpatialDeliveryItem(url: saved, kind: kind, isTemporaryFile: true)]
        } else {
            let ext = (exportLayout == .spatialPhoto) ? "heic" : ((exportLayout == .mpo) ? "mpo" : exportImageFormat.fileExtension)
            let tmpURL = try SpatialDeliveryService.makeTemporaryDeliveryURL(filename: "\(stem)_Spatial", ext: ext)
            let tmpDir = tmpURL.deletingLastPathComponent()
            let recipe = snapshotCurrentRecipe()
            let item = TwoDToStereoMediaItem(url: url, kind: .photo)
            let engine = TwoDToStereoSettings.shared.preferredDepthEngine
            let layout = exportLayout
            let fmt = exportImageFormat
            let written = try await Task.detached(priority: .userInitiated) {
                try TwoDToStereoBatchProcessor.convertAndExportPhoto(
                    item: item,
                    recipe: recipe,
                    preferredEngine: engine,
                    layout: layout,
                    imageFormat: fmt,
                    outputDir: tmpDir
                )
            }.value
            let kind: SpatialDeliverableKind = (layout == .spatialPhoto) ? .spatialPhoto : .image
            return [SpatialDeliveryItem(url: written, kind: kind, isTemporaryFile: true)]
        }
    }

    private func runVideoExport(to outURL: URL, sourceURL srcURL: URL, meta: VideoClipMetadata) {
        stopVideoPlayback()
        isExportingVideo = true
        videoExportProgress = 0.0
        videoExportStatusText = "準備中..."
        videoExportCancelFlag.set(false)

        let fmt = videoExportFormat
        let engine = TwoDToStereoSettings.shared.preferredDepthEngine
        let basePct = virtualDepthBasePercent
        let gamma = depthGamma
        let smooth = videoTemporalSmoothing
        let lockRange = videoLockDepthRange
        let autoCut = videoAutoCutDetection
        let swapped = isSwapped
        let negInv = isNegativeInverted
        let inputSrc = videoInputStereoSource
        let hdr = videoPreserveHDR
        let toneOpts = appliedToneOptions
        let detailOpts = appliedDetailOptions
        let colorOpts = appliedColorOptions
        let lama = useLaMaCleanPlate
        let crop = autoCropBorders
        let releaseAfter = TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration
        let cancelFlag = videoExportCancelFlag

        videoExportTask = Task { [weak self] in
            do {
                let saved = try await TwoDToStereoVideoProcessor.shared.exportVideo(
                    sourceURL: srcURL,
                    outputURL: outURL,
                    metadata: meta,
                    format: fmt,
                    preferredEngine: engine,
                    virtualDepthBasePercent: basePct,
                    depthGamma: gamma,
                    temporalSmoothing: smooth,
                    lockDepthRange: lockRange,
                    autoCutDetection: autoCut,
                    isSwapped: swapped,
                    isNegativeInverted: negInv,
                    inputSource: inputSrc,
                    preserveHDR: hdr,
                    toneOptions: toneOpts,
                    detailOptions: detailOpts,
                    colorOptions: colorOpts,
                    useLaMaCleanPlate: lama,
                    autoCropBorders: crop,
                    releaseAfterExport: releaseAfter,
                    shouldCancel: { cancelFlag.get() }
                ) { prog, frame, total, fps in
                    self?.videoExportProgress = prog
                    self?.videoExportStatusText = String(format: "%d / %d (%.1f fps)", frame, total, fps)
                }
                guard let self else { return }
                self.isExportingVideo = false
                self.videoExportProgress = 1.0
                if let id = self.activeItemID {
                    self.itemStatuses[id] = .completed
                }
                self.saveCurrentRecipeToFolderDoc(markProcessed: true, engineName: self.videoActiveEngineLabel)
                self.statusMessage = "動画書き出し完了: \(saved.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([saved])
            } catch is CancellationError {
                self?.isExportingVideo = false
                self?.statusMessage = "動画書き出しをキャンセルしました"
            } catch {
                self?.isExportingVideo = false
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Single Export (Photo 11 Formats / Video 10 Formats / 16-bit Depth & RGB+D)

    func exportCurrentMedia() {
        if isVideoLoaded {
            exportCurrentVideo()
        } else {
            exportCurrentPhoto()
        }
    }

    func exportCurrentPhoto() {
        guard let url = currentMediaURL else { return }
        let stem = url.deletingPathExtension().lastPathComponent
        let panel = NSSavePanel()
        switch exportLayout {
        case .spatialPhoto:
            panel.nameFieldStringValue = "\(stem)_Spatial.heic"
            panel.allowedContentTypes = [.heic]
        case .mpo:
            panel.nameFieldStringValue = "\(stem).mpo"
            panel.allowedContentTypes = [UTType(filenameExtension: "mpo") ?? .jpeg]
        case .separateLR:
            let openPanel = NSOpenPanel()
            openPanel.canChooseDirectories = true
            openPanel.canChooseFiles = false
            openPanel.prompt = String(localized: "Export Here")
            if openPanel.runModal() == .OK, let dir = openPanel.url {
                runSinglePhotoExportToDirectory(dir)
            }
            return
        default:
            panel.nameFieldStringValue = "\(stem)_\(exportLayout.rawValue.replacingOccurrences(of: " ", with: "")).\(exportImageFormat.fileExtension)"
            panel.allowedContentTypes = [exportImageFormat.utType]
        }
        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        let targetDir = destURL.deletingLastPathComponent()
        isProcessing = true
        processingMessage = "書き出し中..."
        let recipe = snapshotCurrentRecipe()
        let item = TwoDToStereoMediaItem(url: url, kind: .photo)
        let engine = TwoDToStereoSettings.shared.preferredDepthEngine
        let layout = exportLayout
        let fmt = exportImageFormat

        Task { [weak self] in
            do {
                let written = try await Task.detached(priority: .userInitiated) {
                    try TwoDToStereoBatchProcessor.convertAndExportPhoto(
                        item: item,
                        recipe: recipe,
                        preferredEngine: engine,
                        layout: layout,
                        imageFormat: fmt,
                        outputDir: targetDir
                    )
                }.value
                // ユーザー指定ファイル名へリネーム（別名だった場合）
                if written.standardizedFileURL != destURL.standardizedFileURL {
                    try? FileManager.default.removeItem(at: destURL)
                    try? FileManager.default.moveItem(at: written, to: destURL)
                }
                guard let self else { return }
                self.isProcessing = false
                self.statusMessage = "書き出し完了: \(destURL.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([destURL])
            } catch {
                guard let self else { return }
                self.isProcessing = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func runSinglePhotoExportToDirectory(_ dir: URL) {
        guard let url = currentMediaURL else { return }
        isProcessing = true
        let recipe = snapshotCurrentRecipe()
        let item = TwoDToStereoMediaItem(url: url, kind: .photo)
        let engine = TwoDToStereoSettings.shared.preferredDepthEngine
        let layout = exportLayout
        let fmt = exportImageFormat
        Task { [weak self] in
            do {
                let out = try await Task.detached(priority: .userInitiated) {
                    try TwoDToStereoBatchProcessor.convertAndExportPhoto(
                        item: item, recipe: recipe, preferredEngine: engine,
                        layout: layout, imageFormat: fmt, outputDir: dir
                    )
                }.value
                guard let self else { return }
                self.isProcessing = false
                self.statusMessage = "L/R 書き出し完了"
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } catch {
                guard let self else { return }
                self.isProcessing = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func exportCurrentVideo() {
        guard let srcURL = currentMediaURL, let meta = videoMetadata else { return }
        stopVideoPlayback()
        let stem = srcURL.deletingPathExtension().lastPathComponent
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(stem)\(videoExportFormat.suffix).\(videoExportFormat.fileExtension)"
        panel.allowedContentTypes = (videoExportFormat == .spatialVideo) ? [.quickTimeMovie] : [.mpeg4Movie]
        guard panel.runModal() == .OK, let outURL = panel.url else { return }

        isExportingVideo = true
        videoExportProgress = 0.0
        videoExportStatusText = "準備中..."
        videoExportCancelFlag.set(false)

        let fmt = videoExportFormat
        let engine = TwoDToStereoSettings.shared.preferredDepthEngine
        let basePct = virtualDepthBasePercent
        let gamma = depthGamma
        let smooth = videoTemporalSmoothing
        let lockRange = videoLockDepthRange
        let autoCut = videoAutoCutDetection
        let swapped = isSwapped
        let negInv = isNegativeInverted
        let inputSrc = videoInputStereoSource
        let hdr = videoPreserveHDR
        let toneOpts = appliedToneOptions
        let detailOpts = appliedDetailOptions
        let colorOpts = appliedColorOptions
        let lama = useLaMaCleanPlate
        let crop = autoCropBorders
        let releaseAfter = TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration
        let cancelFlag = videoExportCancelFlag

        videoExportTask = Task { [weak self] in
            do {
                let saved = try await TwoDToStereoVideoProcessor.shared.exportVideo(
                    sourceURL: srcURL,
                    outputURL: outURL,
                    metadata: meta,
                    format: fmt,
                    preferredEngine: engine,
                    virtualDepthBasePercent: basePct,
                    depthGamma: gamma,
                    temporalSmoothing: smooth,
                    lockDepthRange: lockRange,
                    autoCutDetection: autoCut,
                    isSwapped: swapped,
                    isNegativeInverted: negInv,
                    inputSource: inputSrc,
                    preserveHDR: hdr,
                    toneOptions: toneOpts,
                    detailOptions: detailOpts,
                    colorOptions: colorOpts,
                    useLaMaCleanPlate: lama,
                    autoCropBorders: crop,
                    releaseAfterExport: releaseAfter,
                    shouldCancel: { cancelFlag.get() }
                ) { prog, frame, total, fps in
                    self?.videoExportProgress = prog
                    self?.videoExportStatusText = String(format: "%d / %d (%.1f fps)", frame, total, fps)
                }
                guard let self else { return }
                self.isExportingVideo = false
                self.videoExportProgress = 1.0
                if let id = self.activeItemID {
                    self.itemStatuses[id] = .completed
                }
                self.saveCurrentRecipeToFolderDoc(markProcessed: true, engineName: self.videoActiveEngineLabel)
                self.statusMessage = "動画書き出し完了: \(saved.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([saved])
            } catch is CancellationError {
                self?.isExportingVideo = false
                self?.statusMessage = "動画書き出しをキャンセルしました"
            } catch {
                self?.isExportingVideo = false
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    func cancelVideoExport() {
        videoExportCancelFlag.set(true)
        videoExportTask?.cancel()
    }

    func exportDepth16PNG() {
        guard let disp = cachedDisparity, cachedDepthW > 0 else { return }
        let stem = currentMediaURL?.deletingPathExtension().lastPathComponent ?? "depth"
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(stem)_depth16.png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if StereoImageIO.saveDepth16PNG(disparityMap: disp, width: cachedDepthW, height: cachedDepthH, to: url, depthGamma: depthGamma) {
            statusMessage = "16-bit 深度マップを保存しました"
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func exportRGBDPNG() {
        guard let disp = cachedDisparity, cachedDepthW > 0,
              let color = isVideoLoaded ? cachedVideoRawRGB : cachedSourceRGB else { return }
        let w = isVideoLoaded ? cachedVideoFrameW : cachedSourceW
        let h = isVideoLoaded ? cachedVideoFrameH : cachedSourceH
        guard w > 0, h > 0 else { return }
        let stem = currentMediaURL?.deletingPathExtension().lastPathComponent ?? "image"
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(stem)_rgbd.png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if StereoImageIO.saveRGBDPNG(colorRGB: color, width: w, height: h, disparityMap: disp, depthW: cachedDepthW, depthH: cachedDepthH, to: url, depthGamma: depthGamma) {
            statusMessage = "16-bit RGB+D PNG を保存しました"
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - Unified Photo & Video Batch Conversion

    func chooseBatchOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Select Output Folder")
        if panel.runModal() == .OK, let url = panel.url {
            batchCustomOutputFolder = url
            refreshWorkspaceTree()
        }
    }

    func startUnifiedBatchExport() {
        guard !isBatchRunning else { return }
        let targets = resolvedBatchTargetItems
        guard !targets.isEmpty else {
            errorMessage = "変換対象のファイルが見つかりません"
            return
        }
        let outputRoot: URL
        if let custom = batchCustomOutputFolder {
            outputRoot = custom
        } else if let ws = workspaceRootFolder {
            outputRoot = ws.appendingPathComponent(WorkspaceScanner.defaultOutputFolderName, isDirectory: true)
        } else {
            outputRoot = targets[0].url.deletingLastPathComponent().appendingPathComponent(WorkspaceScanner.defaultOutputFolderName, isDirectory: true)
        }

        saveCurrentRecipeToFolderDoc()
        stopVideoPlayback()
        isBatchRunning = true
        lastBatchSummary = nil
        batchCancelFlag.set(false)

        let config = TwoDToStereoBatchProcessor.BatchExportConfig(
            outputRootURL: outputRoot,
            preserveSubfolders: batchPreserveSubfolders,
            includeVideos: batchIncludeVideos,
            preferredEngine: TwoDToStereoSettings.shared.preferredDepthEngine,
            photoLayout: exportLayout,
            photoFormat: exportImageFormat,
            videoFormat: videoExportFormat,
            defaultRecipe: snapshotCurrentRecipe(),
            perItemRecipes: folderSettingsDoc.items,
            releaseModelsAfterBatch: TwoDToStereoSettings.shared.releaseAIModelsAfterGeneration
        )
        let cancelFlag = batchCancelFlag

        batchTask = Task { [weak self] in
            let summary = await TwoDToStereoBatchProcessor.runBatch(
                items: targets,
                config: config,
                shouldCancel: { cancelFlag.get() },
                onItemStatus: { id, status in
                    self?.itemStatuses[id] = status
                },
                onProgress: { snap in
                    self?.batchProgress = snap
                },
                onItemCompleted: { item, appliedRecipe in
                    self?.recordCompletedBatchItemRecipe(item: item, recipe: appliedRecipe)
                }
            )
            guard let self else { return }
            self.isBatchRunning = false
            self.lastBatchSummary = summary
            if let root = self.workspaceRootFolder {
                TwoDToStereoLibraryManager.shared.saveFolderSettings(self.folderSettingsDoc, for: root)
            }
            self.statusMessage = summary.wasCancelled
                ? "一括変換をキャンセルしました"
                : "一括変換完了: 写真 \(summary.succeededPhotos) / 動画 \(summary.succeededVideos)（失敗 \(summary.failedCount)）"
            self.refreshWorkspaceTree()
        }
    }

    private func recordCompletedBatchItemRecipe(item: TwoDToStereoMediaItem, recipe: MediaItemRecipe) {
        let key = TwoDToStereoLibraryManager.normalizedItemKey(for: item.url)
        folderSettingsDoc.items[key] = recipe
        if let root = workspaceRootFolder {
            TwoDToStereoLibraryManager.shared.saveFolderSettings(folderSettingsDoc, for: root)
        } else {
            let parent = item.url.deletingLastPathComponent()
            var parentDoc = TwoDToStereoLibraryManager.shared.loadFolderSettings(for: parent)
            parentDoc.items[key] = recipe
            TwoDToStereoLibraryManager.shared.saveFolderSettings(parentDoc, for: parent)
        }
        hasUnsavedFolderSettings = false
    }

    func cancelBatchExport() {
        batchCancelFlag.set(true)
        batchTask?.cancel()
    }

    // MARK: - Spatial Delivery & Send to Studio Handoff

    func deliverSpatialToPhotos() {
        guard let url = currentMediaURL, !isVideoLoaded,
              let l = cachedSynthLeftRGB,
              let r = cachedSynthRightRGB,
              cachedSynthW > 0 else { return }
        let finalL = isSwapped ? r : l
        let finalR = isSwapped ? l : r
        let w = cachedSynthW, h = cachedSynthH
        isDeliveringSpatial = true
        Task { [weak self] in
            do {
                let tmpURL = try SpatialDeliveryService.makeTemporaryDeliveryURL(
                    filename: "\(url.deletingPathExtension().lastPathComponent)_Spatial",
                    ext: "heic"
                )
                guard let cgL = TwoDToStereoDepthSynthesizer.createCGImage(from: finalL, width: w, height: h),
                      let cgR = TwoDToStereoDepthSynthesizer.createCGImage(from: finalR, width: w, height: h) else {
                    throw NSError(domain: "2DtoStereo", code: -30, userInfo: [NSLocalizedDescriptionKey: "画像変換エラー"])
                }
                let ok = SpatialPhotoExporter.export(
                    leftImage: cgL,
                    rightImage: cgR,
                    to: tmpURL,
                    fovHorizontalDegrees: 55.0,
                    baselineMM: 63.0,
                    disparityAdjustment: 0.0
                )
                guard ok else {
                    throw NSError(domain: "2DtoStereo", code: -31, userInfo: [NSLocalizedDescriptionKey: "空間写真エンコードに失敗しました"])
                }
                try await SpatialDeliveryService.shared.saveToPhotoLibrary(
                    SpatialDeliveryItem(url: tmpURL, kind: .spatialPhoto, isTemporaryFile: true)
                )
                self?.isDeliveringSpatial = false
                self?.statusMessage = "macOS「写真」アプリへ空間写真を配信しました"
            } catch {
                self?.isDeliveringSpatial = false
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    func sendToStudioApp(_ target: StudioAppTarget) {
        guard let color = isVideoLoaded ? cachedVideoRawRGB : cachedSourceRGB,
              let disp = cachedDisparity, cachedDepthW > 0 else {
            errorMessage = "送信可能な画像・深度データがありません"
            return
        }
        let w = isVideoLoaded ? cachedVideoFrameW : cachedSourceW
        let h = isVideoLoaded ? cachedVideoFrameH : cachedSourceH
        guard let colorCG = TwoDToStereoDepthSynthesizer.createCGImage(from: color, width: w, height: h) else { return }
        // フル解像度へ深度をリサンプリングしてパッケージ化
        var fullDepth = [Float](repeating: 0, count: w * h)
        let invW = 1.0 / Float(max(1, w - 1))
        let invH = 1.0 / Float(max(1, h - 1))
        for y in 0..<h {
            let v = Float(y) * invH
            let row = y * w
            for x in 0..<w {
                let u = Float(x) * invW
                fullDepth[row + x] = TwoDToStereoDepthSynthesizer.sampleNormalizedDisparity(
                    disparityMap: disp,
                    depthW: cachedDepthW,
                    depthH: cachedDepthH,
                    u: u,
                    v: v,
                    depthGamma: depthGamma
                )
            }
        }
        do {
            let pkg = try StudioHandoffManager.writePackage(
                sourceApp: "2DtoStereo",
                sourceTitle: currentSourceName,
                colorImage: colorCG,
                depthValues: fullDepth,
                depthConvention: .disparityNearHigh,
                zeroDisparityPlane: cachedFocusRatio,
                includeRGBDSideBySide: true
            )
            if StudioHandoffManager.openTargetApp(target, id: pkg.id) {
                statusMessage = "\(target.displayName) へ送信しました"
            } else {
                errorMessage = "\(target.displayName) を起動できませんでした（インストールをご確認ください）"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Slideshow

    func startSlideshow() {
        let photoItems = filteredMediaNodes.compactMap(\.item).filter { $0.kind == .photo }
        guard !photoItems.isEmpty else { return }
        let startIdx = photoItems.firstIndex(where: { $0.id == activeItemID }) ?? 0
        slideshowManager.start(
            items: photoItems,
            startIndex: startIdx,
            displayMode: (displayMode == .depthMap) ? .sbs : displayMode,
            defaultRecipe: snapshotCurrentRecipe(),
            perItemRecipes: folderSettingsDoc.items,
            preferredEngine: TwoDToStereoSettings.shared.preferredDepthEngine
        )
    }

    // MARK: - Recipe Snapshot / Persistence / Undo-Redo

    func snapshotCurrentRecipe() -> MediaItemRecipe {
        var r = MediaItemRecipe()
        r.virtualDepthBasePercent = virtualDepthBasePercent
        r.depthGamma = depthGamma
        r.windowShiftX = windowShiftX
        r.isSwapped = isSwapped
        r.isNegativeInverted = isNegativeInverted
        r.useLaMaCleanPlate = useLaMaCleanPlate
        r.autoCropBorders = autoCropBorders
        r.depthEngineRaw = TwoDToStereoSettings.shared.depthModelEngineRaw
        r.videoInputStereoSourceRaw = videoInputStereoSource.rawValue
        r.videoTemporalSmoothing = videoTemporalSmoothing
        r.videoLockDepthRange = videoLockDepthRange
        r.videoAutoCutDetection = videoAutoCutDetection
        r.videoPreserveHDR = videoPreserveHDR
        r.printToneRaw = printTone.rawValue
        r.autoLevelStrength = autoLevelStrength
        r.localContrastStrength = localContrastStrength
        r.deblurStrength = deblurStrength
        r.textureProtection = textureProtection
        r.colorModeRaw = colorMode.sanitizedFor2DToStereo.rawValue
        r.colorStrength = colorStrength
        r.paperWarmth = paperWarmth
        r.exportLayoutRaw = exportLayout.rawValue
        r.exportImageFormatRaw = exportImageFormat.rawValue
        r.videoExportFormatRaw = videoExportFormat.rawValue
        return r
    }

    func applyRecipe(_ r: MediaItemRecipe, triggerRender: Bool = true) {
        isSuppressingReactiveRebuild = true
        isSyncingModes = true
        if let engineRaw = r.depthEngineRaw, StudioDepthEngine(rawValue: engineRaw) != nil {
            TwoDToStereoSettings.shared.depthModelEngineRaw = engineRaw
        }
        exportLayout = StereoExportLayout.resolved(fromRaw: r.exportLayoutRaw)
        if let fmt = StereoExportImageFormat(rawValue: r.exportImageFormatRaw) {
            exportImageFormat = fmt
        }
        videoExportFormat = StereoVideoExportFormat.resolved(fromRaw: r.videoExportFormatRaw)
        virtualDepthBasePercent = r.virtualDepthBasePercent
        depthGamma = r.depthGamma
        windowShiftX = r.windowShiftX
        isSwapped = r.isSwapped
        isNegativeInverted = r.isNegativeInverted
        useLaMaCleanPlate = r.useLaMaCleanPlate
        autoCropBorders = r.autoCropBorders
        videoInputStereoSource = VideoInputStereoSource(rawValue: r.videoInputStereoSourceRaw) ?? .full2D
        videoTemporalSmoothing = r.videoTemporalSmoothing
        videoLockDepthRange = r.videoLockDepthRange
        videoAutoCutDetection = r.videoAutoCutDetection
        videoPreserveHDR = r.videoPreserveHDR
        printTone = VintagePrintTone(rawValue: r.printToneRaw) ?? .original
        autoLevelStrength = r.autoLevelStrength
        localContrastStrength = r.localContrastStrength
        deblurStrength = r.deblurStrength
        textureProtection = r.textureProtection
        colorMode = (StereoColorizationMode(rawValue: r.colorModeRaw) ?? .off).sanitizedFor2DToStereo
        colorStrength = r.colorStrength
        paperWarmth = r.paperWarmth
        isSyncingModes = false
        isSuppressingReactiveRebuild = false
        if triggerRender {
            scheduleStage2MonoRestoreAndResynthIfNeeded()
        }
    }

    func beginRecipeSliderUndo(actionName: String) {
        isSliderDragging = true
        undoController.beginSliderTransaction(snapshotProvider: { [weak self] in
            self?.snapshotCurrentRecipe() ?? MediaItemRecipe()
        }, actionName: actionName)
    }

    func endRecipeSliderUndo() {
        isSliderDragging = false
        if let state = undoController.endSliderTransaction(currentSnapshot: snapshotCurrentRecipe()) {
            undoState = state
        }
        saveCurrentRecipeToFolderDoc()
        // スライダードラッグ中は軽量プレビュー（LaMa オフ）で即時追従していたため、確定時に LaMa を反映
        if needsLaMaFinalizeAfterDrag {
            needsLaMaFinalizeAfterDrag = false
            if !isVideoLoaded && useLaMaCleanPlate {
                scheduleStage3ResynthesisIfNeeded(forceLaMaUpdate: true)
            }
        }
    }

    func performUndo() {
        if let state = undoController.performUndo(currentSnapshot: snapshotCurrentRecipe(), apply: { [weak self] snap in
            self?.applyRecipe(snap, triggerRender: true)
        }) {
            undoState = state
        }
    }

    func performRedo() {
        if let state = undoController.performRedo(currentSnapshot: snapshotCurrentRecipe(), apply: { [weak self] snap in
            self?.applyRecipe(snap, triggerRender: true)
        }) {
            undoState = state
        }
    }

    func saveCurrentRecipeToFolderDoc(markProcessed: Bool = false, engineName: String? = nil) {
        guard let url = currentMediaURL else { return }
        let key = TwoDToStereoLibraryManager.normalizedItemKey(for: url)
        var recipe = snapshotCurrentRecipe()
        if markProcessed {
            recipe.isProcessed = true
            recipe.lastEngineName = engineName ?? activeDepthEngineLabel
        } else if let existing = TwoDToStereoLibraryManager.recipe(for: url, in: folderSettingsDoc) {
            recipe.isProcessed = existing.isProcessed
            recipe.lastEngineName = existing.lastEngineName
        }
        folderSettingsDoc.items[key] = recipe
        if let root = workspaceRootFolder {
            TwoDToStereoLibraryManager.shared.saveFolderSettings(folderSettingsDoc, for: root)
        }
        hasUnsavedFolderSettings = false
    }

    func saveWorkspaceFolderSettings(silent: Bool = false) {
        saveCurrentRecipeToFolderDoc()
        if let url = currentMediaURL {
            _ = TwoDToStereoLibraryManager.shared.saveSidecar(recipe: snapshotCurrentRecipe(), for: url)
        }
        if !silent {
            lastSavedNotice = "保存しました (.tstereo)"
            statusMessage = "設定を非破壊保存しました"
        }
    }
}

/// Sendable スレッドセーフキャンセルフラグ
final class LockedBoolFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool = false

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
