import CryptoKit
import Foundation
import StereoCore
import StereoStudioCore

// MARK: - 1アイテム分の完全非破壊レシピ（写真・動画共通・2D→3D純化版）

public struct MediaItemRecipe: Codable, Equatable, Sendable {
    public var updatedAt: Date = Date()
    public var virtualDepthBasePercent: Double = 3.0
    public var depthGamma: Double = 1.0
    public var windowShiftX: Double = 0.0
    public var isSwapped: Bool = false
    public var isNegativeInverted: Bool = false
    public var useLaMaCleanPlate: Bool = true
    public var autoCropBorders: Bool = true
    public var depthEngineRaw: Int? = nil

    // 動画固有設定
    public var videoInputStereoSourceRaw: String = VideoInputStereoSource.full2D.rawValue
    public var videoTemporalSmoothing: Double = 0.85
    public var videoLockDepthRange: Bool = false
    public var videoAutoCutDetection: Bool = true
    public var videoPreserveHDR: Bool = true

    // 退色・階調・鮮鋭復元
    public var printToneRaw: String = VintagePrintTone.original.rawValue
    public var autoLevelStrength: Double = 0.0
    public var localContrastStrength: Double = 0.0
    public var deblurStrength: Double = 0.0
    public var textureProtection: Double = 0.60

    // AI 彩色（2D 向けに harmonizeExisting は除外）
    public var colorModeRaw: String = StereoColorizationMode.off.rawValue
    public var colorStrength: Double = 0.70
    public var paperWarmth: Double = 0.30

    // 書き出し設定
    public var exportLayoutRaw: String = StereoExportLayout.spatialPhoto.rawValue
    public var exportImageFormatRaw: String = StereoExportImageFormat.jpeg.rawValue
    public var videoExportFormatRaw: String = StereoVideoExportFormat.spatialVideo.rawValue

    // 変換完了メタデータ（バッチ・単体共通・後方互換オプショナル）
    public var isProcessed: Bool? = nil
    public var lastEngineName: String? = nil

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = MediaItemRecipe()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? def.updatedAt
        virtualDepthBasePercent = try c.decodeIfPresent(Double.self, forKey: .virtualDepthBasePercent) ?? def.virtualDepthBasePercent
        depthGamma = try c.decodeIfPresent(Double.self, forKey: .depthGamma) ?? def.depthGamma
        windowShiftX = try c.decodeIfPresent(Double.self, forKey: .windowShiftX) ?? def.windowShiftX
        isSwapped = try c.decodeIfPresent(Bool.self, forKey: .isSwapped) ?? def.isSwapped
        isNegativeInverted = try c.decodeIfPresent(Bool.self, forKey: .isNegativeInverted) ?? def.isNegativeInverted
        useLaMaCleanPlate = try c.decodeIfPresent(Bool.self, forKey: .useLaMaCleanPlate) ?? def.useLaMaCleanPlate
        autoCropBorders = try c.decodeIfPresent(Bool.self, forKey: .autoCropBorders) ?? def.autoCropBorders
        depthEngineRaw = try c.decodeIfPresent(Int.self, forKey: .depthEngineRaw)
        videoInputStereoSourceRaw = try c.decodeIfPresent(String.self, forKey: .videoInputStereoSourceRaw) ?? def.videoInputStereoSourceRaw
        videoTemporalSmoothing = try c.decodeIfPresent(Double.self, forKey: .videoTemporalSmoothing) ?? def.videoTemporalSmoothing
        videoLockDepthRange = try c.decodeIfPresent(Bool.self, forKey: .videoLockDepthRange) ?? def.videoLockDepthRange
        videoAutoCutDetection = try c.decodeIfPresent(Bool.self, forKey: .videoAutoCutDetection) ?? def.videoAutoCutDetection
        videoPreserveHDR = try c.decodeIfPresent(Bool.self, forKey: .videoPreserveHDR) ?? def.videoPreserveHDR
        printToneRaw = try c.decodeIfPresent(String.self, forKey: .printToneRaw) ?? def.printToneRaw
        autoLevelStrength = try c.decodeIfPresent(Double.self, forKey: .autoLevelStrength) ?? def.autoLevelStrength
        localContrastStrength = try c.decodeIfPresent(Double.self, forKey: .localContrastStrength) ?? def.localContrastStrength
        deblurStrength = try c.decodeIfPresent(Double.self, forKey: .deblurStrength) ?? def.deblurStrength
        textureProtection = try c.decodeIfPresent(Double.self, forKey: .textureProtection) ?? def.textureProtection
        colorModeRaw = try c.decodeIfPresent(String.self, forKey: .colorModeRaw) ?? def.colorModeRaw
        colorStrength = try c.decodeIfPresent(Double.self, forKey: .colorStrength) ?? def.colorStrength
        paperWarmth = try c.decodeIfPresent(Double.self, forKey: .paperWarmth) ?? def.paperWarmth
        exportLayoutRaw = try c.decodeIfPresent(String.self, forKey: .exportLayoutRaw) ?? def.exportLayoutRaw
        exportImageFormatRaw = try c.decodeIfPresent(String.self, forKey: .exportImageFormatRaw) ?? def.exportImageFormatRaw
        videoExportFormatRaw = try c.decodeIfPresent(String.self, forKey: .videoExportFormatRaw) ?? def.videoExportFormatRaw
        isProcessed = try c.decodeIfPresent(Bool.self, forKey: .isProcessed)
        lastEngineName = try c.decodeIfPresent(String.self, forKey: .lastEngineName)
    }

    public func isSameValues(as other: MediaItemRecipe) -> Bool {
        var a = self
        var b = other
        a.updatedAt = .distantPast
        b.updatedAt = .distantPast
        a.isProcessed = nil
        b.isProcessed = nil
        a.lastEngineName = nil
        b.lastEngineName = nil
        return a == b
    }

    public var toneOptions: VintageRestorationOptions {
        VintageRestorationOptions(
            autoLevelStrength: autoLevelStrength,
            localContrastStrength: localContrastStrength,
            printTone: VintagePrintTone(rawValue: printToneRaw) ?? .original
        )
    }

    public var detailOptions: StereoDetailRestorationOptions {
        StereoDetailRestorationOptions(
            deblurStrength: deblurStrength,
            textureProtection: textureProtection
        )
    }

    public var colorOptions: StereoColorizationOptions {
        let mode = (StereoColorizationMode(rawValue: colorModeRaw) ?? .off).sanitizedFor2DToStereo
        return StereoColorizationOptions(
            mode: mode,
            colorStrength: colorStrength,
            paperWarmth: paperWarmth
        )
    }
}

// MARK: - フォルダ単位設定ドキュメント（2DtoStereo_Settings.json）

public struct WorkspaceFolderSettingsDocument: Codable, Equatable, Sendable {
    public var version: Int = 1
    public var updatedAt: Date = Date()
    public var items: [String: MediaItemRecipe] = [:]

    public init() {}
}

// MARK: - .tstereo 非破壊サイドカードキュメント

public struct TwoDToStereoSidecarDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion: Int = 1

    public var schemaVersion: Int = Self.currentSchemaVersion
    public var appVersion: String
    public var updatedAt: Date
    public var sourceFilename: String
    public var recipe: MediaItemRecipe

    public init(appVersion: String, sourceFilename: String, recipe: MediaItemRecipe) {
        self.appVersion = appVersion
        self.updatedAt = Date()
        self.sourceFilename = sourceFilename
        self.recipe = recipe
    }
}

// MARK: - Undo / Redo コントローラ

public struct RecipeUndoState: Equatable, Sendable {
    public let canUndo: Bool
    public let canRedo: Bool
    public let undoActionName: String?
    public let redoActionName: String?
}

@MainActor
final class StereoRecipeUndoController {
    private let history: StudioSnapshotUndoStack<MediaItemRecipe>
    private var pendingSliderSnapshot: MediaItemRecipe? = nil
    private var pendingSliderActionName: String? = nil
    private(set) var isApplyingUndoRedo: Bool = false

    init(maxDepth: Int = 50) {
        self.history = StudioSnapshotUndoStack<MediaItemRecipe>(maxDepth: maxDepth)
    }

    var currentState: RecipeUndoState {
        RecipeUndoState(
            canUndo: history.canUndo,
            canRedo: history.canRedo,
            undoActionName: history.undoActionName,
            redoActionName: history.redoActionName
        )
    }

    @discardableResult
    func clear() -> RecipeUndoState {
        history.clear()
        pendingSliderSnapshot = nil
        pendingSliderActionName = nil
        return currentState
    }

    @discardableResult
    func push(_ snapshot: MediaItemRecipe, actionName: String? = nil) -> RecipeUndoState {
        guard !isApplyingUndoRedo else { return currentState }
        history.push(snapshot, actionName: actionName) { $0.isSameValues(as: $1) }
        return currentState
    }

    func beginSliderTransaction(snapshotProvider: () -> MediaItemRecipe, actionName: String? = nil) {
        guard !isApplyingUndoRedo else { return }
        if pendingSliderSnapshot == nil {
            pendingSliderSnapshot = snapshotProvider()
            pendingSliderActionName = actionName
        }
    }

    @discardableResult
    func endSliderTransaction(currentSnapshot: MediaItemRecipe) -> RecipeUndoState? {
        guard let startSnap = pendingSliderSnapshot else { return nil }
        let actionName = pendingSliderActionName
        pendingSliderSnapshot = nil
        pendingSliderActionName = nil
        guard !startSnap.isSameValues(as: currentSnapshot) else { return nil }
        return push(startSnap, actionName: actionName)
    }

    @discardableResult
    func performUndo(currentSnapshot: MediaItemRecipe, apply: (MediaItemRecipe) -> Void) -> RecipeUndoState? {
        guard let prev = history.undo(currentSnapshot: currentSnapshot) else { return nil }
        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }
        apply(prev)
        return currentState
    }

    @discardableResult
    func performRedo(currentSnapshot: MediaItemRecipe, apply: (MediaItemRecipe) -> Void) -> RecipeUndoState? {
        guard let next = history.redo(currentSnapshot: currentSnapshot) else { return nil }
        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }
        apply(next)
        return currentState
    }
}

// MARK: - 集中ライブラリ管理（~/Pictures/2DtoStereo Library.2dslib）＆ サイドカー永続化

public final class TwoDToStereoLibraryManager: @unchecked Sendable {
    public static let shared = TwoDToStereoLibraryManager()
    public static let settingsFilename = "2DtoStereo_Settings.json"
    public static let sidecarExtension = "tstereo"

    private let lock = NSLock()
    private init() {}

    public var useCentralLibrary: Bool {
        get {
            if UserDefaults.standard.object(forKey: "T2S.useCentralLibrary") == nil { return true }
            return UserDefaults.standard.bool(forKey: "T2S.useCentralLibrary")
        }
        set { UserDefaults.standard.set(newValue, forKey: "T2S.useCentralLibrary") }
    }

    public var defaultLibraryRootURL: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
        return pictures.appendingPathComponent("2DtoStereo Library.2dslib", isDirectory: true).standardizedFileURL
    }

    public var libraryRootURL: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: "T2S.libraryURLPath"), !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            }
            return defaultLibraryRootURL
        }
        set {
            UserDefaults.standard.set(newValue.standardizedFileURL.path, forKey: "T2S.libraryURLPath")
        }
    }

    public func folderHash(for folderURL: URL) -> String {
        let path = folderURL.standardizedFileURL.path.precomposedStringWithCanonicalMapping
        let digest = SHA256.hash(data: Data(path.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// 日本語ファイル名等の NFC/NFD 揺れを吸収した一意なアイテムキー
    public static func normalizedItemKey(for url: URL) -> String {
        url.standardizedFileURL.path.precomposedStringWithCanonicalMapping
    }

    /// フォルダ設定ドキュメントからアイテムのレシピを検索（正規化キー優先＋旧パス互換）
    public static func recipe(for url: URL, in doc: WorkspaceFolderSettingsDocument) -> MediaItemRecipe? {
        let normKey = normalizedItemKey(for: url)
        if let hit = doc.items[normKey] { return hit }
        let rawKey = url.standardizedFileURL.path
        if let hit = doc.items[rawKey] { return hit }
        return nil
    }

    public func folderStorageURL(for folderURL: URL) -> URL {
        let hash = folderHash(for: folderURL)
        return libraryRootURL.appendingPathComponent("Folders", isDirectory: true).appendingPathComponent(hash, isDirectory: true)
    }

    public func settingsFileURL(for folderURL: URL) -> URL {
        if useCentralLibrary {
            return folderStorageURL(for: folderURL).appendingPathComponent(Self.settingsFilename)
        }
        return folderURL.appendingPathComponent(Self.settingsFilename)
    }

    public func loadFolderSettings(for folderURL: URL) -> WorkspaceFolderSettingsDocument {
        lock.lock()
        defer { lock.unlock() }
        let url = settingsFileURL(for: folderURL)
        guard let data = try? Data(contentsOf: url) else {
            return WorkspaceFolderSettingsDocument()
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(WorkspaceFolderSettingsDocument.self, from: data)) ?? WorkspaceFolderSettingsDocument()
    }

    public func saveFolderSettings(_ doc: WorkspaceFolderSettingsDocument, for folderURL: URL) {
        lock.lock()
        defer { lock.unlock() }
        let url = settingsFileURL(for: folderURL)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var copy = doc
        copy.updatedAt = Date()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(copy) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public func saveSidecar(recipe: MediaItemRecipe, for sourceURL: URL, appVersion: String = "0.1.0") -> URL? {
        let doc = TwoDToStereoSidecarDocument(
            appVersion: appVersion,
            sourceFilename: sourceURL.lastPathComponent,
            recipe: recipe
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(doc) else { return nil }
        let primary = sourceURL.deletingPathExtension().appendingPathExtension(Self.sidecarExtension)
        do {
            try data.write(to: primary, options: .atomic)
            return primary
        } catch {
            let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("2DtoStereo/Sidecars", isDirectory: true)
            if let appSup {
                try? FileManager.default.createDirectory(at: appSup, withIntermediateDirectories: true)
                let fallback = appSup.appendingPathComponent(folderHash(for: sourceURL) + "_" + sourceURL.deletingPathExtension().lastPathComponent + "." + Self.sidecarExtension)
                try? data.write(to: fallback, options: .atomic)
                return fallback
            }
            return nil
        }
    }

    public func loadSidecar(for sourceURL: URL) -> MediaItemRecipe? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let primary = sourceURL.deletingPathExtension().appendingPathExtension(Self.sidecarExtension)
        if let data = try? Data(contentsOf: primary),
           let doc = try? dec.decode(TwoDToStereoSidecarDocument.self, from: data) {
            return doc.recipe
        }
        if let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("2DtoStereo/Sidecars", isDirectory: true) {
            let fallback = appSup.appendingPathComponent(folderHash(for: sourceURL) + "_" + sourceURL.deletingPathExtension().lastPathComponent + "." + Self.sidecarExtension)
            if let data = try? Data(contentsOf: fallback),
               let doc = try? dec.decode(TwoDToStereoSidecarDocument.self, from: data) {
                return doc.recipe
            }
        }
        return nil
    }

    public func libraryTotalBytes() -> Int64 {
        let root = libraryRootURL
        guard FileManager.default.fileExists(atPath: root.path),
              let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey]), let sz = vals.fileSize {
                total += Int64(sz)
            }
        }
        return total
    }
}
