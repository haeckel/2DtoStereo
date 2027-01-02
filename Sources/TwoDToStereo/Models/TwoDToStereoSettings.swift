import Combine
import Foundation
import StereoStudioCore

/// 設定ウィンドウのタブ識別子
public enum TwoDToStereoSettingsTab: Int, Hashable {
    case general = 0
    case aiModels = 1
    case library = 2
}

/// 起動時の作業フォルダ動作設定
public enum StartupFolderAction: String, CaseIterable, Identifiable, Sendable {
    case reopenLastFolder = "Reopen Last Folder"
    case showSheet = "Ask for Workspace Folder"
    case doNothing = "Show Welcome Screen"

    public var id: String { rawValue }
}

/// 2DtoStereo アプリ設定（UserDefaults プレフィックス: T2S.）
public final class TwoDToStereoSettings: ObservableObject {
    public static let shared = TwoDToStereoSettings()
    public static let maxRecentWorkspaceFolderCount: Int = 10

    @Published public var selectedSettingsTab: TwoDToStereoSettingsTab = .general

    @Published public var useLargeTextMode: Bool = UserDefaults.standard.object(forKey: "T2S.useLargeTextMode") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(useLargeTextMode, forKey: "T2S.useLargeTextMode")
            StudioAccessibilityState.shared.useLargeTextMode = useLargeTextMode
        }
    }

    @Published public var depthModelEngineRaw: Int {
        didSet {
            UserDefaults.standard.set(depthModelEngineRaw, forKey: "T2S.depthModelEngine")
        }
    }

    public var preferredDepthEngine: StudioDepthEngine {
        get { StudioDepthEngine(rawValue: depthModelEngineRaw) ?? .depthPro2Base }
        set { depthModelEngineRaw = newValue.rawValue }
    }

    @Published public var depthPro2HighRes720p: Bool = UserDefaults.standard.bool(forKey: "T2S.depthPro2HighRes720p") {
        didSet {
            UserDefaults.standard.set(depthPro2HighRes720p, forKey: "T2S.depthPro2HighRes720p")
        }
    }

    @Published public var preferredColorizerModelRaw: String = UserDefaults.standard.string(forKey: "T2S.preferredColorizerModel") ?? StudioAuxiliaryModel.ddColorLarge.rawValue {
        didSet {
            UserDefaults.standard.set(preferredColorizerModelRaw, forKey: "T2S.preferredColorizerModel")
        }
    }

    public var preferredColorizerModel: StudioAuxiliaryModel {
        get {
            if let model = StudioAuxiliaryModel(rawValue: preferredColorizerModelRaw), model.isColorizerModel {
                return model
            }
            return .ddColorLarge
        }
        set {
            guard newValue.isColorizerModel else { return }
            preferredColorizerModelRaw = newValue.rawValue
        }
    }

    @Published public var releaseAIModelsAfterGeneration: Bool = UserDefaults.standard.object(forKey: "T2S.releaseAIModelsAfterGeneration") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(releaseAIModelsAfterGeneration, forKey: "T2S.releaseAIModelsAfterGeneration")
        }
    }

    @Published public var useLaMaCleanPlate: Bool = UserDefaults.standard.object(forKey: "T2S.useLaMaCleanPlate") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(useLaMaCleanPlate, forKey: "T2S.useLaMaCleanPlate")
        }
    }

    @Published public var autoCropBorders: Bool = UserDefaults.standard.object(forKey: "T2S.autoCropBorders") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoCropBorders, forKey: "T2S.autoCropBorders")
        }
    }

    @Published public var batchIncludeVideos: Bool = UserDefaults.standard.object(forKey: "T2S.batchIncludeVideos") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(batchIncludeVideos, forKey: "T2S.batchIncludeVideos")
        }
    }

    @Published public var startupFolderActionRaw: String = UserDefaults.standard.string(forKey: "T2S.startupFolderAction") ?? StartupFolderAction.reopenLastFolder.rawValue {
        didSet {
            UserDefaults.standard.set(startupFolderActionRaw, forKey: "T2S.startupFolderAction")
        }
    }

    public var startupFolderAction: StartupFolderAction {
        get { StartupFolderAction(rawValue: startupFolderActionRaw) ?? .reopenLastFolder }
        set { startupFolderActionRaw = newValue.rawValue }
    }

    @Published public var keepRecipeAcrossImages: Bool = UserDefaults.standard.object(forKey: "T2S.keepRecipeAcrossImages") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(keepRecipeAcrossImages, forKey: "T2S.keepRecipeAcrossImages")
        }
    }

    @Published public var lastWorkspaceFolderPath: String? = UserDefaults.standard.string(forKey: "T2S.lastWorkspaceFolderPath") {
        didSet {
            UserDefaults.standard.set(lastWorkspaceFolderPath, forKey: "T2S.lastWorkspaceFolderPath")
        }
    }

    @Published public var recentWorkspaceFolderPaths: [String] = UserDefaults.standard.stringArray(forKey: "T2S.recentWorkspaceFolderPaths") ?? [] {
        didSet {
            UserDefaults.standard.set(recentWorkspaceFolderPaths, forKey: "T2S.recentWorkspaceFolderPaths")
        }
    }

    private init() {
        let savedRaw = UserDefaults.standard.object(forKey: "T2S.depthModelEngine") as? Int
        if let raw = savedRaw, StudioDepthEngine(rawValue: raw) != nil {
            self.depthModelEngineRaw = raw
        } else if let installed = StudioDepthEngine.allCases.first(where: { $0.isInstalled(preferredAppFolder: "2DtoStereo") }) {
            self.depthModelEngineRaw = installed.rawValue
        } else {
            self.depthModelEngineRaw = StudioDepthEngine.depthPro2Base.rawValue
        }
        StudioAccessibilityState.shared.useLargeTextMode = self.useLargeTextMode
    }

    public func recordRecentWorkspaceFolder(_ url: URL) {
        let std = url.standardizedFileURL.path
        lastWorkspaceFolderPath = std
        var list = recentWorkspaceFolderPaths.filter { $0 != std }
        list.insert(std, at: 0)
        if list.count > Self.maxRecentWorkspaceFolderCount {
            list = Array(list.prefix(Self.maxRecentWorkspaceFolderCount))
        }
        recentWorkspaceFolderPaths = list
    }

    public func clearRecentWorkspaceFolders() {
        recentWorkspaceFolderPaths = []
    }

    public func preferredInitialFolderURL(
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        if let lastPath = lastWorkspaceFolderPath, !lastPath.isEmpty, fileExists(lastPath) {
            return URL(fileURLWithPath: lastPath, isDirectory: true)
        }
        return nil
    }
}
