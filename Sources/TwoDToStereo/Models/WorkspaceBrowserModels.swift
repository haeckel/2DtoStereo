import AppKit
import AVFoundation
import Foundation
import ImageIO

/// ブラウザ表示モード
public enum WorkspaceBrowserViewMode: String, CaseIterable, Identifiable, Sendable {
    case compactList = "List"
    case largeThumbnail = "Thumbnails"

    public var id: String { rawValue }
}

/// ブラウザ上の各アイテム処理状態
public enum WorkspaceItemStatus: Equatable, Sendable {
    case idle
    case processing
    case completed
    case warning(String)
    case failed(String)

    public var isWarningOrError: Bool {
        switch self {
        case .warning, .failed: return true
        default: return false
        }
    }
}

/// 左ペイン・ツリー型ファイルブラウザのノード（写真・動画・フォルダ統一管理）
public final class WorkspaceBrowserNode: Identifiable, Hashable {
    public let id: String
    public let url: URL
    public let displayName: String
    public let isDirectory: Bool
    public let isOutputFolder: Bool
    public let isInsideOutputFolder: Bool
    public let item: TwoDToStereoMediaItem?
    public let children: [WorkspaceBrowserNode]

    public var isVideo: Bool { item?.kind == .video }
    public var isPhoto: Bool { item?.kind == .photo }

    public init(
        url: URL,
        displayName: String,
        isDirectory: Bool,
        isOutputFolder: Bool = false,
        isInsideOutputFolder: Bool = false,
        item: TwoDToStereoMediaItem? = nil,
        children: [WorkspaceBrowserNode] = []
    ) {
        let std = url.standardizedFileURL
        self.id = std.path
        self.url = std
        self.displayName = displayName
        self.isDirectory = isDirectory
        self.isOutputFolder = isOutputFolder
        self.isInsideOutputFolder = isInsideOutputFolder
        self.item = item
        self.children = children
    }

    public static func == (lhs: WorkspaceBrowserNode, rhs: WorkspaceBrowserNode) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// フォルダスキャン＆出力フォルダ自動除外エンジン
public enum WorkspaceScanner {
    public static let defaultOutputFolderName = "2DtoStereo_Output"

    public static func isOutputDirectory(_ url: URL, customOutputFolder: URL?) -> Bool {
        let name = url.lastPathComponent
        if name == defaultOutputFolderName || name == "ViewStereo_Output" {
            return true
        }
        if let custom = customOutputFolder?.standardizedFileURL,
           url.standardizedFileURL.path == custom.path {
            return true
        }
        return false
    }

    /// フォルダを再帰スキャンして写真・動画ツリーを構築する（出力フォルダ配下は自動マーク＆バッチ対象外）
    public static func scanDirectory(
        _ rootURL: URL,
        customOutputFolder: URL? = nil,
        maxDepth: Int = 6
    ) -> [WorkspaceBrowserNode] {
        return scanLevel(
            dir: rootURL.standardizedFileURL,
            root: rootURL.standardizedFileURL,
            customOutputFolder: customOutputFolder,
            insideOutput: false,
            depth: 0,
            maxDepth: maxDepth
        )
    }

    private static func scanLevel(
        dir: URL,
        root: URL,
        customOutputFolder: URL?,
        insideOutput: Bool,
        depth: Int,
        maxDepth: Int
    ) -> [WorkspaceBrowserNode] {
        guard depth <= maxDepth else { return [] }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let sorted = entries.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        var dirNodes: [WorkspaceBrowserNode] = []
        var fileNodes: [WorkspaceBrowserNode] = []

        for url in sorted {
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isHiddenKey])
            if vals?.isHidden == true { continue }
            let ext = url.pathExtension.lowercased()
            if ext == "2dslib" || ext == "vslib" || ext == "app" || ext == "mlmodelc" { continue }

            if vals?.isDirectory == true {
                let isOut = isOutputDirectory(url, customOutputFolder: customOutputFolder)
                let childInside = insideOutput || isOut
                let children = scanLevel(
                    dir: url,
                    root: root,
                    customOutputFolder: customOutputFolder,
                    insideOutput: childInside,
                    depth: depth + 1,
                    maxDepth: maxDepth
                )
                if !children.isEmpty || isOut {
                    dirNodes.append(WorkspaceBrowserNode(
                        url: url,
                        displayName: url.lastPathComponent,
                        isDirectory: true,
                        isOutputFolder: isOut,
                        isInsideOutputFolder: childInside,
                        item: nil,
                        children: children
                    ))
                }
            } else if let kind = SupportedMediaExtensions.mediaKind(for: url) {
                let relDir = dir.standardizedFileURL.path
                    .replacingOccurrences(of: root.path, with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let item = TwoDToStereoMediaItem(url: url, kind: kind, relativeSubpath: relDir)
                fileNodes.append(WorkspaceBrowserNode(
                    url: url,
                    displayName: url.lastPathComponent,
                    isDirectory: false,
                    isOutputFolder: false,
                    isInsideOutputFolder: insideOutput,
                    item: item,
                    children: []
                ))
            }
        }
        return dirNodes + fileNodes
    }

    /// ツリーから出力フォルダ外の処理可能メディアをフラット抽出する
    public static func flattenMediaNodes(
        _ nodes: [WorkspaceBrowserNode],
        excludeOutputFolders: Bool = true
    ) -> [WorkspaceBrowserNode] {
        var result: [WorkspaceBrowserNode] = []
        for n in nodes {
            if excludeOutputFolders && (n.isOutputFolder || n.isInsideOutputFolder) {
                continue
            }
            if n.isDirectory {
                result.append(contentsOf: flattenMediaNodes(n.children, excludeOutputFolders: excludeOutputFolders))
            } else if n.item != nil {
                result.append(n)
            }
        }
        return result
    }

    /// 写真または動画の高速サムネイル（NSImage）を生成する
    public static func generateThumbnail(for item: TwoDToStereoMediaItem, maxPixelSize: Int = 220) async -> NSImage? {
        await Task.detached(priority: .utility) {
            if item.kind == .video {
                let asset = AVURLAsset(url: item.url)
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
                let t = CMTime(seconds: 0.2, preferredTimescale: 600)
                if let cg = try? gen.copyCGImage(at: t, actualTime: nil) {
                    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
                if let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) {
                    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
                return nil
            } else {
                guard let src = CGImageSourceCreateWithURL(item.url as CFURL, nil) else { return nil }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
                ]
                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }.value
    }
}
