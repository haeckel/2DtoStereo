import AppKit
import StereoStudioCore
import SwiftUI

/// 左ペイン：ViewStereo 完全準拠のファイルブラウザ（最近使ったフォルダメニュー・全選択/解除・下部一括バッチアクションバー）
struct WorkspaceFileBrowserView: View {
    @ObservedObject var vm: TwoDToStereoViewModel
    let width: CGFloat
    @ObservedObject private var settings = TwoDToStereoSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            browserHeaderView
                .frame(width: width, alignment: .leading)
                .background(Color.black.opacity(0.24))

            Divider().opacity(0.35)

            if vm.workspaceRootFolder == nil {
                emptyWorkspaceView
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
            } else {
                mediaListContent
                    .frame(width: width)
                    .frame(maxHeight: .infinity)

                Divider().opacity(0.35)

                browserBottomActionBar
                    .frame(width: width, alignment: .leading)
                    .background(Color.black.opacity(0.28))
            }
        }
        .frame(width: width, alignment: .topLeading)
        .clipped()
    }

    // MARK: - Header (ViewStereo 準拠)

    private var browserHeaderView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.brightBlue)

                if vm.workspaceRootFolder != nil && !settings.recentWorkspaceFolderPaths.isEmpty {
                    Menu {
                        Section(String(localized: "RECENT FOLDERS")) {
                            ForEach(settings.recentWorkspaceFolderPaths.prefix(TwoDToStereoSettings.maxRecentWorkspaceFolderCount), id: \.self) { path in
                                let url = URL(fileURLWithPath: path, isDirectory: true)
                                let isCurrent = vm.workspaceRootFolder?.standardizedFileURL.path == url.standardizedFileURL.path
                                Button {
                                    if FileManager.default.fileExists(atPath: path) {
                                        vm.setWorkspaceRootFolder(url)
                                    }
                                } label: {
                                    Label(url.lastPathComponent, systemImage: isCurrent ? "checkmark" : "cube.transparent")
                                }
                                .disabled(vm.isBatchRunning || isCurrent)
                            }
                        }
                        Divider()
                        Button {
                            vm.openWorkspaceFolderPanel()
                        } label: {
                            Label(String(localized: "Open Workspace Folder..."), systemImage: "folder.badge.plus")
                        }
                        .disabled(vm.isBatchRunning)
                    } label: {
                        HStack(spacing: 3) {
                            Text(vm.workspaceRootFolder?.lastPathComponent ?? String(localized: "No Folder Open"))
                                .appSystemFont(size: 12.5, weight: .bold)
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .disabled(vm.isBatchRunning)
                } else {
                    Text(vm.workspaceRootFolder?.lastPathComponent ?? String(localized: "No Folder Open"))
                        .appSystemFont(size: 12.5, weight: .bold)
                        .foregroundColor(vm.workspaceRootFolder == nil ? .secondary : .white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                if vm.workspaceRootFolder != nil {
                    Button {
                        vm.openWorkspaceFolderPanel()
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(.brightBlue)
                    .disabled(vm.isBatchRunning)
                    .help(String(localized: "Open Workspace Folder...") + " (⇧⌘O)")

                    Button {
                        vm.refreshWorkspaceTree()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(.secondary)
                    .disabled(vm.isBatchRunning)
                    .help(String(localized: "Refresh Folder"))

                    Menu {
                        Button {
                            vm.saveWorkspaceFolderSettings(silent: false)
                        } label: {
                            Label(String(localized: "Save Adjustments") + " (⌘S)", systemImage: "square.and.arrow.down")
                        }
                        .disabled(vm.isBatchRunning)

                        Button {
                            if let root = vm.workspaceRootFolder {
                                NSWorkspace.shared.open(root)
                            }
                        } label: {
                            Label("Finder でフォルダを開く", systemImage: "folder")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }

            if vm.workspaceRootFolder != nil {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        TextField(LocalizedStringKey("Filter files..."), text: $vm.browserSearchText)
                            .textFieldStyle(.plain)
                            .appSystemFont(size: 11)
                        if !vm.browserSearchText.isEmpty {
                            Button { vm.browserSearchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

                    Button {
                        vm.browserViewMode = (vm.browserViewMode == .compactList) ? .largeThumbnail : .compactList
                    } label: {
                        Image(systemName: vm.browserViewMode == .compactList ? "square.grid.2x2" : "list.bullet")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .padding(5)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help(vm.browserViewMode == .compactList ? String(localized: "Switch to Large Thumbnails") : String(localized: "Switch to Compact List"))
                }

                // 写真 / 動画フィルタ ＋ 全選択 / 解除（ViewStereo 準拠）
                HStack(spacing: 4) {
                    filterPill(title: "すべて", kind: nil)
                    filterPill(title: "写真", kind: .photo)
                    filterPill(title: "動画", kind: .video)
                    Spacer()
                }

                HStack(spacing: 6) {
                    Button {
                        vm.selectedNodeIDs = Set(vm.filteredMediaNodes.compactMap(\.item).map(\.id))
                    } label: {
                        Label("Select All", systemImage: "checkmark.square")
                            .appSystemFont(size: 10.5, weight: .medium)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button {
                        vm.selectedNodeIDs.removeAll()
                    } label: {
                        Label("Deselect", systemImage: "square")
                            .appSystemFont(size: 10.5, weight: .medium)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(vm.selectedNodeIDs.isEmpty)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func filterPill(title: String, kind: MediaItemKind?) -> some View {
        let active = (vm.browserFilterKind == kind)
        return Button {
            vm.browserFilterKind = kind
        } label: {
            Text(title)
                .appSystemFont(size: 10, weight: active ? .bold : .medium)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(active ? Color.brightBlue.opacity(0.24) : Color.white.opacity(0.05), in: Capsule())
                .foregroundColor(active ? .brightBlue : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty Workspace (ViewStereo 準拠・RECENT FOLDERS 表示)

    private var emptyWorkspaceView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 16).frame(maxHeight: 40)

            VStack(spacing: 10) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 30))
                    .foregroundColor(.brightBlue.opacity(0.85))
                Text("2D 写真や動画が入った作業フォルダを開くと、一覧管理と一括 3D 変換ができます。")
                    .appSystemFont(size: 11.5)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    vm.openWorkspaceFolderPanel()
                } label: {
                    Label("Open 2D → 3D Folder...", systemImage: "cube.transparent")
                        .appSystemFont(size: 11.5, weight: .semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(StereoTintedButtonStyle(accent: .brightBlue, compact: true, fullWidth: true))
            }
            .padding(.horizontal, 16)

            if !settings.recentWorkspaceFolderPaths.isEmpty {
                Divider().opacity(0.25).padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey("RECENT FOLDERS"))
                        .appSystemFont(size: 10, weight: .bold)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 14)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(settings.recentWorkspaceFolderPaths.prefix(TwoDToStereoSettings.maxRecentWorkspaceFolderCount), id: \.self) { path in
                                let url = URL(fileURLWithPath: path, isDirectory: true)
                                Button {
                                    if FileManager.default.fileExists(atPath: path) {
                                        vm.setWorkspaceRootFolder(url)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "cube.transparent.fill")
                                            .font(.system(size: 10))
                                            .foregroundColor(.brightBlue.opacity(0.9))
                                        Text(url.lastPathComponent)
                                            .appSystemFont(size: 11.5, weight: .medium)
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 3.5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(path)
                            }
                        }
                    }
                }
            }
            Spacer()
        }
    }

    // MARK: - Media List / Grid

    private var mediaListContent: some View {
        ScrollView {
            if vm.filteredMediaNodes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary)
                    Text("一致するメディアがありません")
                        .appSystemFont(size: 11.5)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 48)
                .frame(maxWidth: .infinity)
            } else if vm.browserViewMode == .compactList {
                LazyVStack(spacing: 2) {
                    ForEach(vm.filteredMediaNodes) { node in
                        if let item = node.item {
                            compactRow(item: item)
                        }
                    }
                }
                .padding(6)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(vm.filteredMediaNodes) { node in
                        if let item = node.item {
                            thumbnailCard(item: item)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private func compactRow(item: TwoDToStereoMediaItem) -> some View {
        let isSelected = vm.selectedNodeIDs.contains(item.id)
        let isActive = vm.activeItemID == item.id
        return HStack(spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                if let thumb = vm.thumbnails[item.id] {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(0.07))
                        .frame(width: 40, height: 30)
                        .overlay(
                            Image(systemName: item.kind == .video ? "film" : "photo")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        )
                }
                if item.kind == .video {
                    Image(systemName: "video.fill")
                        .font(.system(size: 8))
                        .foregroundColor(.white)
                        .padding(2)
                        .background(Color.brightBlue.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
                        .padding(1)
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayName)
                    .appSystemFont(size: 11.5, weight: isActive ? .semibold : .regular)
                    .foregroundColor(isActive ? .white : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !item.relativeSubpath.isEmpty {
                    Text(item.relativeSubpath)
                        .appSystemFont(size: 9.5)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            statusBadge(for: item.id)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? Color.brightBlue.opacity(0.24) : (isSelected ? Color.white.opacity(0.10) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isActive ? Color.brightBlue.opacity(0.75) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { handleSelectionTap(item: item) }
        .contextMenu {
            Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("すべて選択") { vm.selectedNodeIDs = Set(vm.filteredMediaNodes.compactMap(\.item).map(\.id)) }
            Button("選択解除") { vm.selectedNodeIDs.removeAll() }
        }
    }

    private func thumbnailCard(item: TwoDToStereoMediaItem) -> some View {
        let isActive = vm.activeItemID == item.id
        let isSelected = vm.selectedNodeIDs.contains(item.id)
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                if let thumb = vm.thumbnails[item.id] {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 70)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(0.07))
                        .frame(height: 70)
                        .overlay(Image(systemName: item.kind == .video ? "film" : "photo").foregroundColor(.secondary))
                }
                HStack(spacing: 3) {
                    if item.kind == .video {
                        Text("MOV")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Color.brightBlue, in: Capsule())
                            .foregroundColor(.black)
                    }
                    statusBadge(for: item.id)
                }
                .padding(4)
            }
            Text(item.displayName)
                .appSystemFont(size: 10, weight: isActive ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isActive ? Color.brightBlue.opacity(0.22) : (isSelected ? Color.white.opacity(0.09) : Color.white.opacity(0.03)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isActive ? Color.brightBlue : Color.white.opacity(0.06), lineWidth: isActive ? 1.2 : 0.6)
        )
        .onTapGesture { handleSelectionTap(item: item) }
    }

    private func handleSelectionTap(item: TwoDToStereoMediaItem) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if vm.selectedNodeIDs.contains(item.id) {
                vm.selectedNodeIDs.remove(item.id)
            } else {
                vm.selectedNodeIDs.insert(item.id)
            }
            vm.openMediaURL(item.url)
        } else {
            vm.selectedNodeIDs = [item.id]
            vm.selectAndOpenItem(item)
        }
    }

    @ViewBuilder
    private func statusBadge(for id: String) -> some View {
        switch vm.itemStatuses[id] ?? .idle {
        case .idle: EmptyView()
        case .processing:
            ProgressView().scaleEffect(0.45).frame(width: 14, height: 14)
        case .completed:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundColor(.brightTeal)
        case .warning:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundColor(.brightAmber)
        case .failed:
            Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundColor(.palestineRed)
        }
    }

    // MARK: - Bottom Action Bar (ViewStereo 準拠)

    private var browserBottomActionBar: some View {
        let photos = vm.filteredMediaNodes.filter(\.isPhoto).count
        let videos = vm.filteredMediaNodes.filter(\.isVideo).count
        let batchCount = vm.resolvedBatchTargetItems.count
        let hasSelection = !vm.selectedNodeIDs.isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("写真 \(photos) · 動画 \(videos)")
                    .appSystemFont(size: 10.5, design: .monospaced)
                    .foregroundColor(.secondary)
                Spacer()
                if hasSelection {
                    Text("選択 \(vm.selectedNodeIDs.count)")
                        .appSystemFont(size: 10.5, weight: .bold)
                        .foregroundColor(.brightBlue)
                }
            }

            if vm.isBatchRunning {
                Button {
                    vm.cancelBatchExport()
                } label: {
                    Label("一括変換を中止", systemImage: "xmark.circle.fill")
                        .appSystemFont(size: 11.5, weight: .bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(StereoTintedButtonStyle(accent: .palestineRed, compact: true, fullWidth: true))
            } else {
                Button {
                    vm.startUnifiedBatchExport()
                } label: {
                    Label(
                        hasSelection
                            ? "選択を一括 2D→3D (\(batchCount))"
                            : "フォルダ一括 2D→3D (\(batchCount))",
                        systemImage: "cube.transparent.fill"
                    )
                    .appSystemFont(size: 11.5, weight: .bold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(StereoTintedButtonStyle(accent: .brightBlue, compact: true, fullWidth: true))
                .disabled(batchCount == 0 || vm.isProcessing)
                .help("写真・動画を一括 2D→3D 変換 (⇧⌘B)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
