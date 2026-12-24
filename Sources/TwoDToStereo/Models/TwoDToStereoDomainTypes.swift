import CoreGraphics
import Foundation
import StereoCore
import StereoStudioCore
import UniformTypeIdentifiers

// MARK: - アナグリフ合成方式

public enum AnaglyphType: Sendable {
    case dubois
    case color
    case gray
}

/// フレームスタイル（補助用）
public enum StereoFrameStyle: String, CaseIterable, Identifiable, Sendable {
    case off = "Off"
    case arch = "Arch Top"
    case rounded = "Rounded Corners"

    public var id: String { rawValue }
}

// MARK: - プレビュー表示モード（8モード：立体視7方式 + 深度マップ可視化）

public enum StereoDisplayMode: Int, CaseIterable, Identifiable, Sendable {
    case sbs = 0
    case lrrl
    case dubois
    case colorAnaglyph
    case grayAnaglyph
    case polarized
    case twoD
    case depthMap

    public var id: Int { rawValue }

    /// 安定した永続化用文字列キー（将来の並び変更に影響されない）
    public var persistenceKey: String {
        switch self {
        case .sbs: return "sbs"
        case .lrrl: return "lrrl"
        case .dubois: return "dubois"
        case .colorAnaglyph: return "colorAnaglyph"
        case .grayAnaglyph: return "grayAnaglyph"
        case .polarized: return "polarized"
        case .twoD: return "twoD"
        case .depthMap: return "depthMap"
        }
    }

    public init?(persistenceKey: String) {
        switch persistenceKey.lowercased() {
        case "sbs": self = .sbs
        case "lrrl": self = .lrrl
        case "dubois": self = .dubois
        case "coloranaglyph": self = .colorAnaglyph
        case "grayanaglyph": self = .grayAnaglyph
        case "polarized": self = .polarized
        case "twod", "2d": self = .twoD
        case "depthmap": self = .depthMap
        case "stereoview", "stereoviewcard": self = .sbs // 旧 StereoView からの安全フォールバック
        default: return nil
        }
    }

    /// 旧バージョンの Int rawValue（0=旧StereoView, 1=SBS, ..., 8=DepthMap）から安全にマイグレーション解決する
    public static func resolvedFromLegacyRawValue(_ legacyRaw: Int) -> StereoDisplayMode {
        switch legacyRaw {
        case 0: return .sbs // 旧 .stereoviewCard → .sbs へ安全フォールバック
        case 1: return .sbs
        case 2: return .lrrl
        case 3: return .dubois
        case 4: return .colorAnaglyph
        case 5: return .grayAnaglyph
        case 6: return .polarized
        case 7: return .twoD
        case 8: return .depthMap
        default: return .sbs
        }
    }

    public var label: String {
        switch self {
        case .sbs: return "SBS"
        case .lrrl: return "LR/RL"
        case .dubois: return "Dubois"
        case .colorAnaglyph: return "Color Anaglyph"
        case .grayAnaglyph: return "Gray Anaglyph"
        case .polarized: return "Polarized"
        case .twoD: return "2D"
        case .depthMap: return "Depth Map"
        }
    }

    public var iconName: String {
        switch self {
        case .sbs: return "rectangle.split.2x1"
        case .lrrl: return "square.grid.2x2"
        case .dubois, .colorAnaglyph, .grayAnaglyph: return "eyeglasses"
        case .polarized: return "line.3.horizontal"
        case .twoD: return "square"
        case .depthMap: return "square.3.layers.3d"
        }
    }

    public var correspondingExportLayout: StereoExportLayout? {
        switch self {
        case .sbs: return .sbs
        case .lrrl: return .lrrl
        case .dubois: return .dubois
        case .colorAnaglyph: return .colorAnaglyph
        case .grayAnaglyph: return .grayAnaglyph
        case .polarized: return .polarized
        case .twoD: return .twoD
        case .depthMap: return nil
        }
    }

    public var correspondingVideoExportFormat: StereoVideoExportFormat {
        switch self {
        case .sbs: return .sbs
        case .lrrl: return .lrrl
        case .dubois: return .dubois
        case .colorAnaglyph: return .colorAnaglyph
        case .grayAnaglyph: return .grayAnaglyph
        case .polarized: return .polarized
        case .twoD, .depthMap: return .twoD
        }
    }
}

// MARK: - 静止画書き出しレイアウト（10形式）

public enum StereoExportLayout: String, CaseIterable, Identifiable, Sendable {
    case spatialPhoto = "Spatial Photo (HEIC)"
    case sbs = "SBS"
    case lrrl = "LR/RL (4-Way)"
    case dubois = "Dubois"
    case colorAnaglyph = "Color Anaglyph"
    case grayAnaglyph = "Gray Anaglyph"
    case polarized = "Polarized"
    case separateLR = "Separate L/R"
    case mpo = "MPO (3D Camera)"
    case twoD = "2D"

    public var id: String { rawValue }

    /// 旧設定の "Stereoview Card" 等を安全にフォールバック解決する
    public static func resolved(fromRaw raw: String) -> StereoExportLayout {
        if let exact = StereoExportLayout(rawValue: raw) {
            return exact
        }
        if raw.lowercased().contains("stereoview") || raw.lowercased().contains("card") {
            return .sbs
        }
        return .spatialPhoto
    }

    public var supportsCustomImageFormat: Bool {
        switch self {
        case .spatialPhoto, .mpo: return false
        default: return true
        }
    }

    public var fixedFormatLabel: String {
        switch self {
        case .spatialPhoto: return "HEIC (MV-HEVC)"
        case .mpo: return "MPO"
        default: return ""
        }
    }

    public var correspondingDisplayMode: StereoDisplayMode? {
        switch self {
        case .twoD: return .twoD
        case .sbs: return .sbs
        case .lrrl: return .lrrl
        case .dubois: return .dubois
        case .colorAnaglyph: return .colorAnaglyph
        case .grayAnaglyph: return .grayAnaglyph
        case .polarized: return .polarized
        case .separateLR, .spatialPhoto, .mpo: return nil
        }
    }
}

// MARK: - 動画書き出しフォーマット（9形式）

public enum StereoVideoExportFormat: String, CaseIterable, Identifiable, Sendable {
    case spatialVideo = "Spatial Video (MV-HEVC .mov)"
    case sbs = "SBS"
    case lrrl = "LR/RL (4-Way)"
    case dubois = "Dubois"
    case colorAnaglyph = "Color Anaglyph"
    case grayAnaglyph = "Gray Anaglyph"
    case polarized = "Polarized"
    case separateLR = "Separate L/R"
    case twoD = "2D"

    public var id: String { rawValue }

    /// 旧設定の "Stereoview Card" 等を安全にフォールバック解決する
    public static func resolved(fromRaw raw: String) -> StereoVideoExportFormat {
        if let exact = StereoVideoExportFormat(rawValue: raw) {
            return exact
        }
        if raw.lowercased().contains("stereoview") || raw.lowercased().contains("card") {
            return .sbs
        }
        return .spatialVideo
    }

    public var fileExtension: String {
        switch self {
        case .spatialVideo: return "mov"
        default: return "mp4"
        }
    }

    public var suffix: String {
        switch self {
        case .sbs: return "_SBS"
        case .lrrl: return "_LRRL"
        case .dubois: return "_Dubois"
        case .colorAnaglyph: return "_ColorAnaglyph"
        case .grayAnaglyph: return "_GrayAnaglyph"
        case .polarized: return "_Polarized"
        case .twoD: return "_2D"
        case .separateLR: return ""
        case .spatialVideo: return "_Spatial"
        }
    }

    public var correspondingDisplayMode: StereoDisplayMode? {
        switch self {
        case .sbs: return .sbs
        case .lrrl: return .lrrl
        case .dubois: return .dubois
        case .colorAnaglyph: return .colorAnaglyph
        case .grayAnaglyph: return .grayAnaglyph
        case .polarized: return .polarized
        case .twoD: return .twoD
        case .separateLR, .spatialVideo: return nil
        }
    }
}

// MARK: - 静止画ファイル形式

public enum StereoExportImageFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg = "JPEG"
    case png = "PNG"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        }
    }

    public var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        }
    }
}

// MARK: - 動画入力のソース解釈（2D フル or 既存 SBS 動画の片眼サルベージ）

public enum VideoInputStereoSource: String, CaseIterable, Identifiable, Sendable {
    case full2D = "2D Full Frame"
    case sbsLeft = "SBS → Left Eye"
    case sbsRight = "SBS → Right Eye"

    public var id: String { rawValue }

    public var localizedLabel: String {
        String(localized: String.LocalizationValue(rawValue))
    }
}

// MARK: - 動画クリップメタデータ

public struct VideoClipMetadata: Sendable, Equatable {
    public let url: URL
    public let durationSeconds: Double
    public let naturalWidth: Int
    public let naturalHeight: Int
    public let nominalFPS: Double
    public let estimatedFrameCount: Int
    public let hasAudio: Bool
    public let isHDR: Bool
    public let isLikelySBS: Bool
}

// MARK: - メディア種別・バッチアイテム

public enum MediaItemKind: String, Codable, Sendable, Equatable {
    case photo
    case video
}

public struct TwoDToStereoMediaItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let displayName: String
    public let kind: MediaItemKind
    public let relativeSubpath: String

    public init(url: URL, kind: MediaItemKind, relativeSubpath: String = "") {
        let std = url.standardizedFileURL
        self.id = std.path
        self.url = std
        self.displayName = std.lastPathComponent
        self.kind = kind
        self.relativeSubpath = relativeSubpath
    }
}

// MARK: - 対応ファイル拡張子定義

public enum SupportedMediaExtensions {
    public static let photoExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp", "avif", "jxl", "bmp", "gif"
    ]
    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "webm"
    ]

    public static func mediaKind(for url: URL) -> MediaItemKind? {
        let ext = url.pathExtension.lowercased()
        if photoExtensions.contains(ext) { return .photo }
        if videoExtensions.contains(ext) { return .video }
        return nil
    }

    public static var allOpenableUTTypes: [UTType] {
        var types: [UTType] = [.image, .movie, .mpeg4Movie, .quickTimeMovie, .jpeg, .png, .heic, .tiff]
        if let avif = UTType(filenameExtension: "avif") { types.append(avif) }
        if let jxl = UTType(filenameExtension: "jxl") { types.append(jxl) }
        if let webp = UTType(filenameExtension: "webp") { types.append(webp) }
        return types
    }
}

// MARK: - 2DtoStereo 向け AI 彩色モードフィルタ（ペア前提の harmonizeExisting を除外）

public extension StereoColorizationMode {
    static var supportedIn2DToStereo: [StereoColorizationMode] {
        [.off, .naturalAI, .handTinted1890s]
    }

    var sanitizedFor2DToStereo: StereoColorizationMode {
        switch self {
        case .harmonizeExisting:
            return .off
        default:
            return self
        }
    }
}

// MARK: - インスペクター3タブ定義（2D→3D / 復元・彩色 / 出力）

public enum TwoDToStereoInspectorTab: Int, CaseIterable, Identifiable, Sendable {
    case convert2D3D = 0
    case restoreColor = 1
    case exportBatch = 2

    public var id: Int { rawValue }

    public var titleKey: String {
        switch self {
        case .convert2D3D: return "tab_2d3d_short"
        case .restoreColor: return "tab_restore_color_short"
        case .exportBatch: return "tab_export_short"
        }
    }

    public var iconName: String {
        switch self {
        case .convert2D3D: return "cube.transparent.fill"
        case .restoreColor: return "sparkles"
        case .exportBatch: return "square.and.arrow.up.fill"
        }
    }
}
