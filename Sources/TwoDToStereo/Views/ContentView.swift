import AppKit
import StereoCore
import StereoStudioCore
import SwiftUI
import UniformTypeIdentifiers

/// 2DtoStereo メイン画面（ViewStereo 完全準拠の 3ペイン・ネイティブツールバー・Anti-Jitter レイアウト）
struct ContentView: View {
    @ObservedObject var vm: TwoDToStereoViewModel
    @ObservedObject private var settings = TwoDToStereoSettings.shared
    @ObservedObject private var updateManager = StudioUpdateManager.shared
    @State private var isDropTargeted = false
    @State private var isHoveringWelcomeIcon = false
    @State private var isShowingUpdateSheet = false

    private var inspectorWidth: CGFloat {
        settings.useLargeTextMode ? 450 : 400
    }

    private var effectiveBrowserWidth: CGFloat {
        let base = settings.useLargeTextMode ? max(vm.fileBrowserWidth, 290) : vm.fileBrowserWidth
        return min(360, max(220, base))
    }

    private var canAcceptFileDrop: Bool {
        !vm.isBatchRunning && !vm.isProcessing && !vm.isExportingVideo && !isShowingUpdateSheet
    }

    var body: some View {
        HStack(spacing: 0) {
            if vm.isShowingFileBrowser {
                WorkspaceFileBrowserView(vm: vm, width: effectiveBrowserWidth)
                    .frame(width: effectiveBrowserWidth, alignment: .topLeading)
                    .layoutPriority(2)
                    .clipped()
                    .background(Color(red: 0.09, green: 0.09, blue: 0.11))
                    .zIndex(2)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                // ドラッグリサイズ可能な境界線（ViewStereo 準拠）
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 4)
                    .contentShape(Rectangle())
                    .zIndex(2)
                    .onHover { hovering in
                        if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                let next = vm.fileBrowserWidth + value.translation.width
                                vm.fileBrowserWidth = min(360, max(220, next))
                            }
                    )
            }

            // 中央メインキャンバス
            mainCanvasView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .layoutPriority(1)
                .background(Color(red: 0.06, green: 0.06, blue: 0.07))
                .zIndex(0)

            if vm.isShowingInspector {
                Divider().zIndex(2)

                TwoDToStereoInspectorView(vm: vm, inspectorWidth: inspectorWidth)
                    .frame(width: inspectorWidth, alignment: .topLeading)
                    .layoutPriority(2)
                    .clipped()
                    .background(Color(red: 0.11, green: 0.11, blue: 0.13))
                    .zIndex(2)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay {
            if vm.isBatchRunning, let p = vm.batchProgress {
                ZStack {
                    Color.black.opacity(0.68).ignoresSafeArea()
                    StudioProgressCardView(
                        title: String(localized: "Photo & Video Batch"),
                        subtitle: String(localized: "全てのファイルの変換が終了するまで、他の操作はできません。"),
                        progressValue: p.overallProgress,
                        detailLeft: "\(p.currentItemName) · \(p.statusDetail)",
                        detailRight: "\(p.currentIndex) / \(p.totalCount)",
                        accent: .brightBlue,
                        isCompact: false,
                        onCancel: { vm.cancelBatchExport() }
                    )
                }
                .contentShape(Rectangle())
                .zIndex(999)
            } else if isDropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.brightBlue, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.darkBlue.opacity(0.15))
                    .padding(16)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { items, _ in
            guard canAcceptFileDrop, !items.isEmpty else { return false }
            vm.handleDroppedURLs(items)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted && canAcceptFileDrop
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 1180, minHeight: 680)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        vm.isShowingFileBrowser.toggle()
                    }
                } label: {
                    Label("File Browser", systemImage: "sidebar.left")
                }
                .help(String(localized: "Toggle File Browser") + " (⌥⌘L)")
            }

            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    // Zone 1: フォルダ・新規セッション
                    ControlGroup {
                        Button {
                            vm.openWorkspaceFolderPanel()
                        } label: {
                            Label("Toolbar Open Folder", systemImage: "folder.badge.plus")
                        }
                        .help(String(localized: "Open Workspace Folder...") + " (⇧⌘O)")
                        .disabled(vm.isBatchRunning)

                        Button {
                            vm.resetToInitialState()
                        } label: {
                            Label("Toolbar New", systemImage: "plus.square.dashed")
                        }
                        .help(String(localized: "New Session") + " (⌘N)")
                        .disabled(!vm.hasLoadedMedia && vm.workspaceRootFolder == nil)
                    } label: {
                        Text("Toolbar Open Folder")
                    }
                    .controlGroupStyle(.automatic)
                    .labelStyle(.titleAndIcon)

                    toolbarDivider

                    // Zone 2: 2D→3D 再推論
                    ControlGroup {
                        Button {
                            vm.rerunCurrentConversion()
                        } label: {
                            Label("Toolbar Re-Depth", systemImage: "cube.transparent")
                        }
                        .help(vm.isVideoLoaded ? String(localized: "Re-run Video Frame") : String(localized: "Re-run 2D → 3D Conversion"))
                        .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isExportingVideo)
                    } label: {
                        Text("Toolbar Re-Depth")
                    }
                    .controlGroupStyle(.automatic)
                    .labelStyle(.titleAndIcon)

                    toolbarDivider

                    // Zone 3: 出力
                    Button {
                        vm.exportCurrentMedia()
                    } label: {
                        Label("Toolbar Export", systemImage: "square.and.arrow.up.fill")
                    }
                    .foregroundStyle(Color.brightTeal)
                    .help(String(localized: "Export...") + " (⌘E)")
                    .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isBatchRunning || vm.isExportingVideo)

                    toolbarDivider

                    // Zone 4: スライドショー（通常時は隣接ボタンと同じ標準スタイル、再生中のみ赤強調）
                    Button {
                        if vm.slideshowManager.isActive {
                            vm.slideshowManager.stop()
                        } else {
                            vm.startSlideshow()
                        }
                    } label: {
                        Label(
                            vm.slideshowManager.isActive ? String(localized: "Stop") : String(localized: "Slideshow"),
                            systemImage: vm.slideshowManager.isActive ? "stop.fill" : "play.rectangle.fill"
                        )
                    }
                    .foregroundStyle(vm.slideshowManager.isActive ? Color.palestineRed : Color.primary)
                    .disabled(!vm.slideshowManager.isActive && vm.filteredMediaNodes.filter(\.isPhoto).isEmpty)
                    .help(String(localized: "Start Stereo Slideshow") + " (⌥⌘S)")
                }
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        vm.isShowingInspector.toggle()
                    }
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help(String(localized: "Toggle Inspector") + " (⌥⌘0)")
            }
        }
        .labelStyle(.titleAndIcon)
        .sheet(isPresented: $isShowingUpdateSheet) {
            StudioUpdateNotificationSheet(manager: updateManager)
        }
        .onAppear {
            if updateManager.updateAvailable {
                isShowingUpdateSheet = true
            }
            updateManager.checkForUpdates()
        }
        .onChange(of: updateManager.updateAvailable) { _, available in
            if available { isShowingUpdateSheet = true }
        }
        .alert(String(localized: "Update Check Error"), isPresented: Binding(
            get: { updateManager.errorMessage != nil },
            set: { if !$0 { updateManager.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let err = updateManager.errorMessage { Text(err) }
        }
        .alert(String(localized: "2DtoStereo is Up to Date"), isPresented: Binding(
            get: { updateManager.isUpToDateAlert },
            set: { updateManager.isUpToDateAlert = $0 }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Version \(updateManager.currentVersion)")
        }
    }

    // MARK: - Main Canvas & Top Strip (ViewStereo 準拠)

    private var mainCanvasView: some View {
        ZStack {
            VStack(spacing: 0) {
                if vm.hasLoadedMedia {
                    topToolbarStrip
                }

                ZStack(alignment: .topTrailing) {
                    if let img = vm.previewImage {
                        GeometryReader { _ in
                            Image(nsImage: img)
                                .interpolation(.high)
                                .antialiased(true)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(12)
                        }

                        if vm.isSwapped && vm.displayMode != .twoD && vm.displayMode != .depthMap {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.left.and.right.square.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text(LocalizedStringKey("Swapped (R⇄L)"))
                                    .appSystemFont(size: 11, weight: .bold)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.brightAmber.opacity(0.92)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
                            .shadow(color: Color.black.opacity(0.4), radius: 6, x: 0, y: 2)
                            .padding(20)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        }
                    } else if vm.currentMediaURL != nil {
                        ProgressView()
                            .controlSize(.regular)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        landingView
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: vm.isSwapped)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if vm.isVideoLoaded {
                    videoTimelineBar
                }
            }

            // 下部フローティング進捗カード / エラー / バッチ完了通知（ViewStereo 準拠）
            if !vm.isBatchRunning {
                if vm.isProcessing {
                    VStack {
                        Spacer()
                        StudioProgressCardView(
                            title: vm.processingMessage.isEmpty ? String(localized: "Processing...") : vm.processingMessage,
                            subtitle: nil,
                            progressValue: nil,
                            detailLeft: vm.currentSourceName.isEmpty ? nil : vm.currentSourceName,
                            detailRight: nil,
                            accent: .brightBlue,
                            isCompact: true,
                            onCancel: nil
                        )
                        .padding(.horizontal, 24)
                        .padding(.bottom, 22)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let sum = vm.lastBatchSummary {
                    VStack {
                        Spacer()
                        batchCompletionCard(summary: sum)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 22)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    private var topToolbarStrip: some View {
        HStack(spacing: 12) {
            if vm.workspaceRootFolder != nil {
                HStack(spacing: 4) {
                    Button {
                        vm.selectPreviousItem()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(vm.isProcessing || vm.isBatchRunning)
                    .help(String(localized: "Previous Image") + " (←)")

                    Button {
                        vm.selectNextItem()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(vm.isProcessing || vm.isBatchRunning)
                    .help(String(localized: "Next Image") + " (→)")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(StereoDisplayMode.allCases) { mode in
                        displayModeButton(for: mode)
                    }

                    Divider()
                        .frame(height: 16)
                        .padding(.horizontal, 4)

                    topSwapButton
                    topBeforeAfterButton
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 0)

            if let err = vm.errorMessage {
                Text(err)
                    .appSystemFont(size: 11, weight: .semibold)
                    .foregroundColor(.palestineRed)
                    .lineLimit(1)
                    .frame(maxWidth: 260, alignment: .trailing)
            } else if !vm.statusMessage.isEmpty {
                Text(vm.statusMessage)
                    .appSystemFont(size: 11, weight: .medium, design: .monospaced)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 260, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.35))
    }

    private func displayModeButton(for mode: StereoDisplayMode) -> some View {
        let isSelected = vm.displayMode == mode
        return Button {
            vm.displayMode = mode
        } label: {
            HStack(spacing: 4) {
                if mode.iconName == "eyeglasses" {
                    AnaglyphGlassesView(isSelected: isSelected)
                        .scaleEffect(0.72)
                        .frame(width: 26, height: 14)
                } else if mode == .polarized {
                    PolarizedGlassesView(isSelected: isSelected)
                        .scaleEffect(0.72)
                        .frame(width: 26, height: 14)
                } else {
                    Image(systemName: mode.iconName)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(LocalizedStringKey(mode.label))
                    .appSystemFont(size: 11, weight: .semibold)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.darkBlue : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isSelected ? Color.brightBlue : Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help("\(mode.label) (⌘\(mode.rawValue + 1))")
    }

    private var topSwapButton: some View {
        Button {
            vm.isSwapped.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: vm.isSwapped ? "arrow.left.and.right.square.fill" : "arrow.left.and.right.square")
                    .font(.system(size: 11, weight: .semibold))
                Text(vm.isSwapped ? LocalizedStringKey("Swapped (R⇄L)") : LocalizedStringKey("Swap L/R"))
                    .appSystemFont(size: 11, weight: .semibold)
            }
            .foregroundColor(vm.isSwapped ? .white : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(vm.isSwapped ? Color.brightAmber.opacity(0.85) : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(vm.isSwapped ? Color.brightAmber : Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(vm.displayMode == .twoD || vm.displayMode == .depthMap)
        .opacity((vm.displayMode == .twoD || vm.displayMode == .depthMap) ? 0.45 : 1.0)
        .help(String(localized: "Swap Left / Right") + " (X)")
    }

    private var topBeforeAfterButton: some View {
        let isBefore = vm.isComparingBefore && vm.hasLoadedMedia
        return Button {
            vm.isComparingBefore.toggle()
            vm.rerenderCurrentDisplay()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isBefore ? "eye.slash" : "rectangle.lefthalf.inset.filled")
                    .font(.system(size: 11, weight: .semibold))
                Text(isBefore ? LocalizedStringKey("Before (Original)") : LocalizedStringKey("Compare Before"))
                    .appSystemFont(size: 11, weight: .semibold)
            }
            .foregroundColor(isBefore ? .white : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isBefore ? Color.brightPink.opacity(0.85) : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isBefore ? Color.brightPink : Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!vm.hasLoadedMedia)
        .opacity(vm.hasLoadedMedia ? 1.0 : 0.40)
    }

    // MARK: - Video Timeline Bar (ViewStereo 準拠)

    private var videoTimelineBar: some View {
        let totalSec = max(0.01, vm.videoMetadata?.durationSeconds ?? 0.01)
        return HStack(spacing: 10) {
            Button {
                vm.toggleVideoPlayback()
            } label: {
                Image(systemName: vm.isVideoPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(StereoTintedButtonStyle(accent: .brightBlue, compact: true))
            .keyboardShortcut(.space, modifiers: [])
            .disabled(vm.isExportingVideo)

            HStack(spacing: 2) {
                Button {
                    vm.stepVideoFrame(deltaFrames: -1)
                } label: {
                    Image(systemName: "backward.frame.fill")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(vm.isExportingVideo)

                Button {
                    vm.stepVideoFrame(deltaFrames: 1)
                } label: {
                    Image(systemName: "forward.frame.fill")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(vm.isExportingVideo)
            }

            Text(Self.formatVideoTime(vm.videoCurrentTimeSeconds))
                .appSystemFont(size: 10.5, weight: .semibold, design: .monospaced)
                .foregroundColor(.white)
                .frame(width: 52, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { vm.videoCurrentTimeSeconds },
                    set: { vm.videoCurrentTimeSeconds = $0 }
                ),
                in: 0.0...totalSec,
                onEditingChanged: { editing in
                    if !editing {
                        vm.seekVideoAndRender(to: vm.videoCurrentTimeSeconds, resetSession: true, progressiveWarmup: true)
                    } else if vm.isVideoPlaying {
                        vm.stopVideoPlayback()
                    }
                }
            )
            .tint(.brightBlue)
            .disabled(vm.isExportingVideo)

            Text(Self.formatVideoTime(totalSec))
                .appSystemFont(size: 10.5, design: .monospaced)
                .foregroundColor(.secondary)
                .frame(width: 52, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.45))
        .overlay(Divider().opacity(0.3), alignment: .top)
    }

    private static func formatVideoTime(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let frac = max(0, Int((seconds - Double(s)) * 10.0))
        return String(format: "%02d:%02d.%d", s / 60, s % 60, frac)
    }

    // MARK: - Landing View (ViewStereo 兄弟統一・Cobalt Blue 光学レチクル＆深度グリッド＋4ステップカード)

    private var welcomeIconImage: NSImage? {
        guard let url = Bundle.twoDToStereoResourceURL(forResource: "WelcomeIcon", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    private var landingView: some View {
        VStack(spacing: 34) {
            ZStack {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.brightBlue.opacity(0.36), Color.darkBlue.opacity(0.24), Color.brightTeal.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 380, height: 380)
                        .blur(radius: 70)

                    Circle()
                        .fill(Color.brightBlue.opacity(0.22))
                        .frame(width: 250, height: 250)
                        .blur(radius: 35)
                }
                .padding(100)
                .drawingGroup()
                .padding(-100)
                .allowsHitTesting(false)

                Button {
                    vm.openSingleMediaPanel()
                } label: {
                    Group {
                        if let icon = welcomeIconImage {
                            Image(nsImage: icon)
                                .resizable()
                                .interpolation(.high)
                                .antialiased(true)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 270, height: 270)
                                .clipShape(RoundedRectangle(cornerRadius: 62))
                        } else {
                            RoundedRectangle(cornerRadius: 62)
                                .fill(LinearGradient(colors: [.darkBlue, .brightBlue], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 270, height: 270)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 62)
                            .stroke(Color.brightBlue.opacity(isHoveringWelcomeIcon ? 0.80 : 0.22), lineWidth: isHoveringWelcomeIcon ? 2.5 : 1)
                    )
                    .shadow(
                        color: isHoveringWelcomeIcon ? Color.brightBlue.opacity(0.40) : .black.opacity(0.45),
                        radius: isHoveringWelcomeIcon ? 32 : 28,
                        x: 0,
                        y: 16
                    )
                    .scaleEffect(isHoveringWelcomeIcon ? 1.025 : 1.0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isHoveringWelcomeIcon)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHoveringWelcomeIcon = hovering
                    if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
                .help(String(localized: "Open 2D Photo / Video...") + " (⌘O)")
            }
            .padding(.top, 16)

            VStack(spacing: 30) {
                Text(LocalizedStringKey("AI 2D-to-3D Photo & Video Spatial Conversion Studio"))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(colors: [.white, .white.opacity(0.86)], startPoint: .top, endPoint: .bottom)
                    )
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.82), radius: 10, x: 0, y: 2)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.black.opacity(0.28),
                                        Color.black.opacity(0.54),
                                        Color.black.opacity(0.28)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .overlay(Capsule().stroke(Color.brightBlue.opacity(0.28), lineWidth: 0.8))
                    )
                    .padding(.horizontal, 40)

                HStack(alignment: .top, spacing: 0) {
                    welcomeStepItem(icon: "folder.badge.plus", title: "Open Media / Folder", desc: "2D Photos & 2D Videos", color: .brightBlue)
                    chevronSpacer
                    welcomeStepItem(icon: "cube.transparent.fill", title: "AI Depth & DIBR", desc: "9 Engines & LaMa Clean-Plate", color: Color(red: 0.30, green: 0.72, blue: 1.0))
                    chevronSpacer
                    welcomeStepItem(icon: "sparkles", title: "Restore & Colorize", desc: "Tone, Deblur & AI Color", color: .brightPink)
                    chevronSpacer
                    welcomeStepItem(icon: "square.and.arrow.up.fill", title: "Spatial & Batch", desc: "MV-HEVC, SBS & Batch Queue", color: .brightTeal)
                }
                .padding(.vertical, 26)
                .padding(.horizontal, 24)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 24).fill(.ultraThinMaterial).opacity(0.86)
                        RoundedRectangle(cornerRadius: 24).fill(Color.black.opacity(0.28))
                        RoundedRectangle(cornerRadius: 24).stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.32), Color.brightBlue.opacity(0.36), .white.opacity(0.10), Color.brightBlue.opacity(0.42)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                    }
                )
                .shadow(color: .black.opacity(0.36), radius: 30, x: 0, y: 20)
            }
            .padding(.horizontal, 40)

            VStack(spacing: 6) {
                Text(LocalizedStringKey("Drop 2D photos, videos, or a folder to convert into stereoscopic 3D & Spatial Media"))
                    .appSystemFont(size: 12, weight: .medium)
                    .foregroundColor(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.80), radius: 6, x: 0, y: 1)

                VStack(spacing: 2) {
                    Text(verbatim: "Input: JPG, PNG, HEIC, TIFF, WebP, AVIF, JXL, MP4, MOV, M4V")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.68))
                        .shadow(color: .black.opacity(0.80), radius: 6, x: 0, y: 1)
                    Text(verbatim: "Output: Spatial Photo (HEIC), Spatial Video (MV-HEVC), SBS & Anaglyph")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.brightBlue.opacity(0.82))
                        .shadow(color: .black.opacity(0.80), radius: 6, x: 0, y: 1)
                }

                HStack(spacing: 8) {
                    Circle().fill(Color.palestineGreen).frame(width: 6, height: 6)
                    Text(verbatim: "READY FOR 2D → STEREO")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.68))
                        .kerning(1.0)
                        .shadow(color: .black.opacity(0.80), radius: 6, x: 0, y: 1)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(opticalReticleBackground.ignoresSafeArea())
        .clipped()
    }

    /// ViewStereo の HeroBackground と世界観を統一した Cobalt Blue 光学レチクル＆深度パースグリッド背景
    private var opticalReticleBackground: some View {
        ZStack {
            // 漆黒〜ディープコバルトの空間ベース
            RadialGradient(
                colors: [
                    Color(red: 0.06, green: 0.11, blue: 0.19),
                    Color(red: 0.035, green: 0.045, blue: 0.075),
                    Color(red: 0.02, green: 0.024, blue: 0.035)
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 30,
                endRadius: 760
            )

            Canvas { context, size in
                let w = size.width
                let h = size.height
                let cx = w * 0.5
                let horizonY = h * 0.52

                let cobalt = Color(red: 0.28, green: 0.62, blue: 1.0)
                let cyan = Color(red: 0.20, green: 0.85, blue: 0.96)

                // 1. 深度パース床面グリッド（下部領域・消失点へ収束）
                let floorTop = h * 0.66
                let floorBottom = h + 20
                let vanishY = h * 0.34
                let rayCount = 16
                for i in -rayCount...rayCount {
                    let t = Double(i) / Double(rayCount)
                    let bottomX = cx + t * w * 1.15
                    let topRatio = (floorTop - vanishY) / max(1, floorBottom - vanishY)
                    let topX = cx + (bottomX - cx) * topRatio
                    var ray = Path()
                    ray.move(to: CGPoint(x: topX, y: floorTop))
                    ray.addLine(to: CGPoint(x: bottomX, y: floorBottom))
                    let distFade = max(0.0, 1.0 - abs(t) * 0.72)
                    context.stroke(ray, with: .color(cobalt.opacity(0.11 * distFade)), lineWidth: 0.8)
                }

                let depthRows = 8
                for r in 0...depthRows {
                    let frac = pow(Double(r) / Double(depthRows), 1.65)
                    let y = floorTop + (floorBottom - floorTop) * frac
                    var row = Path()
                    row.move(to: CGPoint(x: 0, y: y))
                    row.addLine(to: CGPoint(x: w, y: y))
                    context.stroke(row, with: .color(cobalt.opacity(0.05 + 0.09 * frac)), lineWidth: 0.75)
                }

                // 2. 光学レチクル・外周ステレオフレーム＆四隅コーナーブラケット
                let frameW = min(w * 0.74, 980.0)
                let frameH = min(h * 0.68, 560.0)
                let fx = cx - frameW * 0.5
                let fy = horizonY - frameH * 0.5
                let frameRect = CGRect(x: fx, y: fy, width: frameW, height: frameH)

                // 2D→3D デュアル視差オフセット輪郭（左＝シアン系・右＝コバルト系）
                let parallaxShift: CGFloat = 10.0
                let leftFrame = Path(roundedRect: frameRect.offsetBy(dx: -parallaxShift, dy: 0), cornerRadius: 12)
                let rightFrame = Path(roundedRect: frameRect.offsetBy(dx: parallaxShift, dy: 0), cornerRadius: 12)
                context.stroke(leftFrame, with: .color(cyan.opacity(0.08)), lineWidth: 0.9)
                context.stroke(rightFrame, with: .color(cobalt.opacity(0.10)), lineWidth: 0.9)

                // 水平・垂直ヘアライン照準線
                var hLine = Path()
                hLine.move(to: CGPoint(x: fx - 38, y: horizonY))
                hLine.addLine(to: CGPoint(x: fx + frameW + 38, y: horizonY))
                context.stroke(hLine, with: .color(cobalt.opacity(0.16)), lineWidth: 0.8)

                for vOffset in [-frameW * 0.25, 0.0, frameW * 0.25] {
                    var vLine = Path()
                    vLine.move(to: CGPoint(x: cx + vOffset, y: fy - 24))
                    vLine.addLine(to: CGPoint(x: cx + vOffset, y: fy + frameH + 24))
                    let alpha = vOffset == 0 ? 0.14 : 0.10
                    context.stroke(vLine, with: .color(cobalt.opacity(alpha)), lineWidth: 0.75)
                }

                // 四隅の精密光学コーナーブラケット（HeroBackground 準拠のクロス型）
                let bracketLen: CGFloat = 24
                let bracketPad: CGFloat = 18
                let corners: [(CGPoint, CGFloat, CGFloat)] = [
                    (CGPoint(x: fx - bracketPad, y: fy - bracketPad), 1, 1),
                    (CGPoint(x: fx + frameW + bracketPad, y: fy - bracketPad), -1, 1),
                    (CGPoint(x: fx - bracketPad, y: fy + frameH + bracketPad), 1, -1),
                    (CGPoint(x: fx + frameW + bracketPad, y: fy + frameH + bracketPad), -1, -1)
                ]
                for (pt, dx, dy) in corners {
                    var b = Path()
                    b.move(to: CGPoint(x: pt.x - dx * 6, y: pt.y))
                    b.addLine(to: CGPoint(x: pt.x + dx * bracketLen, y: pt.y))
                    b.move(to: CGPoint(x: pt.x, y: pt.y - dy * 6))
                    b.addLine(to: CGPoint(x: pt.x, y: pt.y + dy * bracketLen))
                    context.stroke(b, with: .color(cyan.opacity(0.36)), lineWidth: 1.15)
                }

                // 水平光学スケール目盛り（左右マージン）
                for tick in stride(from: -6, through: 6, by: 1) {
                    let tx = cx + CGFloat(tick) * (frameW / 14.0)
                    let tickH: CGFloat = (tick % 3 == 0) ? 7 : 3.5
                    var tPath = Path()
                    tPath.move(to: CGPoint(x: tx, y: horizonY - tickH))
                    tPath.addLine(to: CGPoint(x: tx, y: horizonY + tickH))
                    context.stroke(tPath, with: .color(cyan.opacity(tick % 3 == 0 ? 0.22 : 0.12)), lineWidth: 0.8)
                }
            }

            // 前景コントラスト保護用の暗部ビネット
            LinearGradient(
                colors: [
                    Color.black.opacity(0.28),
                    Color.black.opacity(0.18),
                    Color.black.opacity(0.46)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }

    private func welcomeStepItem(icon: String, title: String, desc: String, color: Color) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.16))
                    .frame(width: 52, height: 52)
                    .overlay(
                        Circle()
                            .stroke(color.opacity(0.38), lineWidth: 1)
                    )

                Image(systemName: icon)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundColor(color)
                    .shadow(color: color.opacity(0.32), radius: 8, x: 0, y: 4)
            }

            VStack(spacing: 6) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)

                Text(LocalizedStringKey(desc))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                    .frame(height: 20)
            }
        }
        .frame(width: 162)
    }

    private var chevronSpacer: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(.white.opacity(0.28))
            .padding(.top, 20)
            .padding(.horizontal, 6)
    }

    private func batchCompletionCard(summary: TwoDToStereoBatchProcessor.BatchRunSummary) -> some View {
        HStack(spacing: 12) {
            Image(systemName: summary.wasCancelled ? "xmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundColor(summary.wasCancelled ? .brightAmber : .brightTeal)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.wasCancelled ? "一括変換を中断しました" : "一括 2D → 3D 変換が完了しました")
                    .appSystemFont(size: 12.5, weight: .bold)
                    .foregroundColor(.white)
                Text("写真 \(summary.succeededPhotos) 件 · 動画 \(summary.succeededVideos) 件 · 失敗 \(summary.failedCount) 件")
                    .appSystemFont(size: 11, design: .monospaced)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Finder で開く") {
                NSWorkspace.shared.open(summary.outputDirectoryURL)
            }
            .buttonStyle(StereoTintedButtonStyle(accent: .brightTeal, compact: true))

            Button {
                vm.lastBatchSummary = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(.borderless)
            .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brightTeal.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.35))
            .frame(width: 1, height: 22)
    }
}
