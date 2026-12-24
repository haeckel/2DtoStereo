import AppKit
import Foundation
import IOKit.pwr_mgt
import StereoCore
import StereoStudioCore
import SwiftUI

/// フルスクリーン＆外部3Dディスプレイ対応 ステレオスライドショー管理
@MainActor
final class SlideshowManager: ObservableObject {
    @Published var isActive: Bool = false
    @Published var isPlaying: Bool = true
    @Published var currentIndex: Int = 0
    @Published var totalCount: Int = 0
    @Published var currentTitle: String = ""
    @Published var currentImage: NSImage? = nil
    @Published var displayMode: StereoDisplayMode = .sbs
    @Published var intervalSeconds: Double = 5.0
    @Published var isShuffled: Bool = false
    @Published var isLoadingSlide: Bool = false

    private var items: [TwoDToStereoMediaItem] = []
    private var defaultRecipe = MediaItemRecipe()
    private var perItemRecipes: [String: MediaItemRecipe] = [:]
    private var preferredEngine: StudioDepthEngine = .depthPro2Base
    private var cache: [String: NSImage] = [:]
    private var timer: Timer? = nil
    private var window: NSWindow? = nil
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion: Bool = false
    private var renderTask: Task<Void, Never>? = nil

    func start(
        items: [TwoDToStereoMediaItem],
        startIndex: Int,
        displayMode: StereoDisplayMode,
        defaultRecipe: MediaItemRecipe,
        perItemRecipes: [String: MediaItemRecipe],
        preferredEngine: StudioDepthEngine
    ) {
        guard !items.isEmpty else { return }
        stop()
        self.items = items
        self.totalCount = items.count
        self.currentIndex = max(0, min(items.count - 1, startIndex))
        self.displayMode = displayMode
        self.defaultRecipe = defaultRecipe
        self.perItemRecipes = perItemRecipes
        self.preferredEngine = preferredEngine
        self.cache.removeAll()
        self.isActive = true
        self.isPlaying = true

        acquireSleepAssertion()
        openFullscreenWindow()
        loadSlide(at: currentIndex)
        restartTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        renderTask?.cancel()
        renderTask = nil
        window?.close()
        window = nil
        releaseSleepAssertion()
        isActive = false
        cache.removeAll()
    }

    func togglePlayPause() {
        isPlaying.toggle()
        if isPlaying {
            restartTimer()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    func nextSlide() {
        guard !items.isEmpty else { return }
        if isShuffled && items.count > 1 {
            var r = Int.random(in: 0..<items.count)
            if r == currentIndex { r = (currentIndex + 1) % items.count }
            currentIndex = r
        } else {
            currentIndex = (currentIndex + 1) % items.count
        }
        loadSlide(at: currentIndex)
        if isPlaying { restartTimer() }
    }

    func previousSlide() {
        guard !items.isEmpty else { return }
        currentIndex = (currentIndex - 1 + items.count) % items.count
        loadSlide(at: currentIndex)
        if isPlaying { restartTimer() }
    }

    func setDisplayMode(_ mode: StereoDisplayMode) {
        displayMode = mode
        cache.removeAll()
        loadSlide(at: currentIndex)
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(1.5, intervalSeconds), repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.nextSlide()
            }
        }
    }

    private func loadSlide(at index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        currentTitle = item.displayName
        if let cached = cache[item.id] {
            currentImage = cached
            isLoadingSlide = false
            return
        }
        isLoadingSlide = true
        let recipe = perItemRecipes[item.id] ?? defaultRecipe
        let mode = displayMode
        let engine = preferredEngine
        renderTask?.cancel()
        renderTask = Task { [weak self] in
            let rendered: NSImage? = await Task.detached(priority: .userInitiated) {
                guard let (rawRGB, w, h) = StereoImageIO.loadNormalizedRGB(url: item.url) else { return nil }
                // Stage 0: 入力正規化
                var stage0RGB = rawRGB
                if recipe.isNegativeInverted { StereoImageComposer.invertNegativeRGB(&stage0RGB) }
                // Stage 1: 単眼深度推定
                guard let est = TwoDToStereoDepthSynthesizer.shared.estimateDisparity(
                    rgb: stage0RGB, width: w, height: h, preferredEngine: engine, releaseAfterInference: false
                ) else { return nil }
                let setup = StereoWindowOptimizer.computeDepthWindowSetup(
                    disparityMap: est.disparity, depthW: est.width, depthH: est.height,
                    imageWidth: w, imageHeight: h,
                    targetDisparityPercent: recipe.virtualDepthBasePercent, depthGamma: recipe.depthGamma
                )
                // Stage 2: 単眼ファースト復元・彩色（1 回のみ）
                let tone = recipe.toneOptions
                let detail = recipe.detailOptions
                let color = recipe.colorOptions
                let stage2RGB: [UInt8]
                if !tone.isIdentity || !detail.isIdentity || !color.isIdentity {
                    stage2RGB = StereoVintageRestorationEngine.applyMonoPipeline(
                        rgb: stage0RGB, width: w, height: h,
                        toneOptions: tone, detailOptions: detail, colorOptions: color
                    )
                } else {
                    stage2RGB = stage0RGB
                }
                // Stage 3: DIBR ＆ LaMa クリーンプレート合成
                let (sL, sR) = TwoDToStereoDepthSynthesizer.shared.synthesizeStereoPair(
                    baseRGB: stage2RGB, width: w, height: h,
                    disparityMap: est.disparity, depthW: est.width, depthH: est.height,
                    targetDisparityPercent: recipe.virtualDepthBasePercent, depthGamma: recipe.depthGamma,
                    focusRatio: setup.focusRatio,
                    useLaMaCleanPlate: recipe.useLaMaCleanPlate,
                    autoCropBorders: recipe.autoCropBorders
                )
                return StereoImageComposer.renderPreviewNSImage(
                    left: sL, right: sR, width: w, height: h,
                    mode: mode, isSwapped: recipe.isSwapped,
                    transparentCorners: false
                )
            }.value
            if Task.isCancelled { return }
            guard let self else { return }
            self.isLoadingSlide = false
            if let img = rendered {
                self.cache[item.id] = img
                if self.currentIndex == index {
                    self.currentImage = img
                }
            }
        }
    }

    private func openFullscreenWindow() {
        let targetScreen = NSScreen.screens.count > 1 ? NSScreen.screens[1] : (NSScreen.main ?? NSScreen.screens.first)
        let frame = targetScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false,
            screen: targetScreen
        )
        win.level = .floating
        win.backgroundColor = .black
        win.isOpaque = true
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.contentView = NSHostingView(rootView: SlideshowOverlayView(manager: self))
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }

    private func acquireSleepAssertion() {
        guard !hasSleepAssertion else { return }
        let res = IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "2DtoStereo Fullscreen Slideshow" as CFString,
            &sleepAssertionID
        )
        hasSleepAssertion = (res == kIOReturnSuccess)
    }

    private func releaseSleepAssertion() {
        guard hasSleepAssertion else { return }
        IOPMAssertionRelease(sleepAssertionID)
        hasSleepAssertion = false
    }
}

struct SlideshowOverlayView: View {
    @ObservedObject var manager: SlideshowManager
    @State private var showHUD: Bool = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let img = manager.currentImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if manager.isLoadingSlide {
                ProgressView("2D → 3D レンダリング中...")
                    .tint(.cyan)
                    .foregroundColor(.white)
            }

            if showHUD {
                VStack {
                    HStack {
                        Text("\(manager.currentTitle)  (\(manager.currentIndex + 1) / \(manager.totalCount))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Picker("Mode", selection: Binding(
                            get: { manager.displayMode },
                            set: { manager.setDisplayMode($0) }
                        )) {
                            ForEach([StereoDisplayMode.sbs, .lrrl, .dubois, .colorAnaglyph, .grayAnaglyph, .polarized, .twoD]) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .frame(width: 150)
                        Button("終了 (Esc)") { manager.stop() }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                    }
                    .padding(14)
                    .background(Color.black.opacity(0.68))

                    Spacer()

                    HStack(spacing: 18) {
                        Button { manager.previousSlide() } label: {
                            Image(systemName: "backward.fill")
                        }
                        Button { manager.togglePlayPause() } label: {
                            Image(systemName: manager.isPlaying ? "pause.fill" : "play.fill")
                        }
                        Button { manager.nextSlide() } label: {
                            Image(systemName: "forward.fill")
                        }
                        Toggle("シャッフル", isOn: $manager.isShuffled)
                            .toggleStyle(.checkbox)
                    }
                    .buttonStyle(.bordered)
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.68), in: Capsule())
                    .padding(.bottom, 22)
                }
            }
        }
        .onTapGesture { withAnimation { showHUD.toggle() } }
        .onKeyPress(.escape) { manager.stop(); return .handled }
        .onKeyPress(.space) { manager.togglePlayPause(); return .handled }
        .onKeyPress(.rightArrow) { manager.nextSlide(); return .handled }
        .onKeyPress(.leftArrow) { manager.previousSlide(); return .handled }
    }
}
