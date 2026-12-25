import AppKit
import StereoCore
import StereoStudioCore
import SwiftUI

/// 右ペイン：2DtoStereo 専用 Anti-Jitter 3タブ・スタジオインスペクター（400px / 大文字 450px）
struct TwoDToStereoInspectorView: View {
    @ObservedObject var vm: TwoDToStereoViewModel
    let inspectorWidth: CGFloat
    @ObservedObject private var settings = TwoDToStereoSettings.shared
    @Environment(\.openSettings) private var openSettings
    @State private var isShowingBatchSettingsPopover = false

    private var appIconImage: NSImage {
        if let url = Bundle.twoDToStereoResourceURL(forResource: "WelcomeIcon", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    var body: some View {
        let sidePadding: CGFloat = 12
        let contentWidth = inspectorWidth - (sidePadding * 2)

        VStack(alignment: .leading, spacing: 0) {
            // 上端固定ヘッダー（ViewStereo 完全準拠）
            inspectorHeader
                .padding(.top, 8)
                .padding(.horizontal, sidePadding)
                .padding(.bottom, 8)
                .frame(width: inspectorWidth, alignment: .leading)

            Divider().opacity(0.15)

            // 3-Tab Studio Navigation Bar（StereoStudioCore.InspectorTabButton 使用）
            inspectorTabBar(contentWidth: contentWidth)
                .padding(.horizontal, sidePadding)
                .padding(.vertical, 7)
                .frame(width: inspectorWidth, alignment: .leading)

            Divider().opacity(0.15)

            // 中央スクロール領域（下端フッター廃止により縦スペース最大化）
            ScrollViewReader { proxy in
                ScrollView([.vertical], showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        switch vm.selectedInspectorTab {
                        case .convert2D3D:
                            VStack(alignment: .leading, spacing: 14) {
                                statusSummarySection
                                depth2D3DConversionSection
                            }
                            .id("tab_top_0")
                        case .restoreColor:
                            restoreAndColorizeSection
                                .id("tab_top_1")
                        case .exportBatch:
                            exportTabSection
                                .id("tab_top_2")
                        }
                    }
                    .frame(width: contentWidth, alignment: .topLeading)
                    .padding(.horizontal, sidePadding)
                    .padding(.vertical, 12)
                    .background(ScrollViewAntiJitterConfigurator())
                }
                .scrollIndicators(.never)
                .frame(width: inspectorWidth, alignment: .topLeading)
                .onChange(of: vm.selectedInspectorTab) { _, newTab in
                    withAnimation(.easeInOut(duration: 0.16)) {
                        proxy.scrollTo("tab_top_\(newTab.rawValue)", anchor: .top)
                    }
                }
            }
        }
        .frame(width: inspectorWidth, alignment: .topLeading)
        .clipped()
    }

    // MARK: - Branding Header (ViewStereo 完全準拠)

    private var inspectorHeader: some View {
        HStack(spacing: 12) {
            Image(nsImage: appIconImage)
                .resizable()
                .frame(width: 48, height: 48)
                .cornerRadius(12)
                .shadow(color: .black.opacity(0.35), radius: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(vm.hasLoadedMedia ? (vm.isVideoLoaded ? "2DtoStereo Video" : "2DtoStereo") : "2DtoStereo")
                    .appSystemFont(size: vm.hasLoadedMedia ? 18 : 24, weight: .black, design: .rounded)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.blue, Color(red: 0.4, green: 0.78, blue: 1.0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                if vm.hasLoadedMedia {
                    Text(vm.currentSourceName)
                        .appSystemFont(size: 13, design: .monospaced)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - 3-Tab Bar (Cobalt Blue / Pink-Magenta / Teal-Green, Native Tooltip)

    private func inspectorTabBar(contentWidth: CGFloat) -> some View {
        HStack(spacing: 6) {
            TwoDToStereoTabButton(
                titleKey: "tab_2d3d_short",
                icon: "cube.transparent.fill",
                darkColor: .darkBlue,
                brightColor: .brightBlue,
                shortcut: "⌥⌘1",
                isSelected: vm.selectedInspectorTab == .convert2D3D
            ) {
                withAnimation(.easeInOut(duration: 0.16)) { vm.selectedInspectorTab = .convert2D3D }
            }

            TwoDToStereoTabButton(
                titleKey: "tab_restore_color_short",
                icon: "sparkles",
                darkColor: .motionPink,
                brightColor: .brightPink,
                shortcut: "⌥⌘2",
                isSelected: vm.selectedInspectorTab == .restoreColor
            ) {
                withAnimation(.easeInOut(duration: 0.16)) { vm.selectedInspectorTab = .restoreColor }
            }

            TwoDToStereoTabButton(
                titleKey: "tab_export_short",
                icon: "square.and.arrow.up.fill",
                darkColor: .videoTeal,
                brightColor: .brightTeal,
                shortcut: "⌥⌘3",
                isSelected: vm.selectedInspectorTab == .exportBatch
            ) {
                withAnimation(.easeInOut(duration: 0.16)) { vm.selectedInspectorTab = .exportBatch }
            }
        }
        .frame(width: contentWidth, alignment: .leading)
    }

    // MARK: - Section 1: 2D → 3D Status Telemetry (ViewStereo 準拠)

    private var statusBadgeColor: Color {
        if vm.isBatchRunning || vm.isProcessing { return .brightBlue }
        if !vm.hasLoadedMedia { return .secondary }
        if vm.hasWindowViolationRisk { return .brightAmber }
        return .brightTeal
    }

    private var statusBadgeText: String {
        if vm.isBatchRunning { return "Batch Running" }
        if vm.isProcessing { return "Processing..." }
        if !vm.hasLoadedMedia { return "Ready to Drop" }
        return vm.isVideoLoaded ? "Frame Ready" : "3D Converted"
    }

    private var statusSummarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                StudioSectionHeader(title: "2D → 3D STATUS", color: .brightBlue)
                Circle()
                    .fill(statusBadgeColor)
                    .frame(width: 6, height: 6)
                Text(LocalizedStringKey(statusBadgeText))
                    .appSystemFont(size: 10, weight: .medium)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                StudioTelemetryRow(
                    label: "Output Size",
                    value: (vm.hasLoadedMedia && vm.lastImageWidth > 0) ? "\(vm.lastImageWidth) × \(vm.lastImageHeight)" : "—",
                    highlight: (vm.hasLoadedMedia && vm.lastImageWidth > 0) ? .primary : .secondary
                )

                if vm.isVideoLoaded && vm.hasLoadedMedia {
                    if let meta = vm.videoMetadata {
                        StudioTelemetryRow(
                            label: "Video Info",
                            value: String(format: "%.1fs · %.1f fps · %@", meta.durationSeconds, meta.nominalFPS, meta.hasAudio ? "Audio" : "No Audio"),
                            highlight: .brightBlue
                        )
                    }
                    StudioTelemetryRow(
                        label: "AI Depth Engine",
                        value: vm.videoActiveEngineLabel.isEmpty ? settings.preferredDepthEngine.shortLabel : vm.videoActiveEngineLabel,
                        highlight: .brightBlue
                    )
                    StudioTelemetryRow(
                        label: "Stereo Base",
                        value: String(format: "%.1f %%", vm.virtualDepthBasePercent),
                        highlight: .brightAmber
                    )
                } else {
                    StudioTelemetryRow(
                        label: "AI Depth Engine",
                        value: vm.hasLoadedMedia
                            ? (vm.activeDepthEngineLabel.isEmpty ? settings.preferredDepthEngine.shortLabel : vm.activeDepthEngineLabel)
                            : "—",
                        highlight: vm.hasLoadedMedia ? .brightBlue : .secondary
                    )
                    StudioTelemetryRow(
                        label: "Inference Time",
                        value: (vm.hasLoadedMedia && vm.lastDepthInferenceMs > 0) ? String(format: "%.0f ms", vm.lastDepthInferenceMs) : "—",
                        highlight: (vm.hasLoadedMedia && vm.lastDepthInferenceMs > 0) ? .brightTeal : .secondary
                    )
                    StudioTelemetryRow(
                        label: "Stereo Base",
                        value: vm.hasLoadedMedia ? String(format: "%.1f %%", vm.virtualDepthBasePercent) : "—",
                        highlight: vm.hasLoadedMedia ? .brightAmber : .secondary
                    )
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    // MARK: - Tab 0: Dedicated 2D → 3D Conversion Controls (ViewStereo 完全準拠)

    private var depth2D3DConversionSection: some View {
        InspectorAccordionSection(
            title: "2D → 3D CONVERSION",
            accentColor: .brightBlue,
            shortcutHint: "⌥⌘1",
            summary: nil,
            borderColor: Color.brightBlue.opacity(0.35),
            isExpanded: .constant(true)
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if vm.shouldShowMissingDepthModelBanner {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.brightAmber)
                        Text(LocalizedStringKey("Missing CoreML Depth Model Banner"))
                            .appSystemFont(size: 10.5, weight: .medium)
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            settings.selectedSettingsTab = .aiModels
                            openSettings()
                        } label: {
                            Text(LocalizedStringKey("AI Models Settings Button"))
                                .appSystemFont(size: 10, weight: .semibold)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.brightAmber)
                        .fixedSize()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.brightAmber.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.brightAmber.opacity(0.45), lineWidth: 0.8))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("AI Depth Engine")
                            .appSystemFont(size: 11, weight: .semibold)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button {
                            settings.selectedSettingsTab = .aiModels
                            openSettings()
                        } label: {
                            Label(String(localized: "Model Settings…"), systemImage: "gearshape")
                                .appSystemFont(size: 10, weight: .medium)
                        }
                        .buttonStyle(.borderless)
                        .foregroundColor(.brightBlue)
                    }

                    Picker("Preferred Engine", selection: $settings.depthModelEngineRaw) {
                        ForEach(StudioDepthEngine.allCases) { engine in
                            Text(engine.shortLabel).tag(engine.rawValue)
                        }
                    }
                    .labelsHidden()
                    .disabled(vm.isProcessing || vm.isBatchRunning)
                }

                Divider().opacity(0.3)

                // 3点セット: Stereo Base (%)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Stereo Base (%)")
                            .appSystemFont(size: 11.5, weight: .semibold)
                        Spacer()
                        ResetButton(isModified: abs(vm.virtualDepthBasePercent - 3.0) > 0.05) {
                            vm.virtualDepthBasePercent = 3.0
                        }
                        .disabled(vm.isProcessing)
                        NumericInput(value: $vm.virtualDepthBasePercent, range: 0.5...6.0, format: "%.1f")
                            .disabled(vm.isProcessing)
                    }
                    Slider(value: $vm.virtualDepthBasePercent, in: 0.5...6.0) { editing in
                        if editing { vm.beginRecipeSliderUndo(actionName: String(localized: "Virtual Depth")) } else { vm.endRecipeSliderUndo() }
                    }
                    .tint(.brightBlue)
                    .disabled(vm.isProcessing)
                }

                // 3点セット + ±ボタン: Depth Offset / Pop-out (px)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Depth Offset / Pop-out (px)")
                            .appSystemFont(size: 11.5, weight: .semibold)
                        Spacer()
                        ResetButton(isModified: abs(vm.windowShiftX) > 0.05) {
                            vm.windowShiftX = 0.0
                            vm.updateRealtimeDragPreview()
                        }
                        .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isVideoLoaded)
                        Button {
                            vm.windowShiftX = max(-300.0, vm.windowShiftX - 1.0)
                            vm.updateRealtimeDragPreview()
                        } label: {
                            Image(systemName: "minus").frame(width: 14, height: 14)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isVideoLoaded)

                        NumericInput(value: $vm.windowShiftX, range: -300.0...300.0, format: "%.1f") {
                            vm.updateRealtimeDragPreview()
                        }
                        .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isVideoLoaded)

                        Button {
                            vm.windowShiftX = min(300.0, vm.windowShiftX + 1.0)
                            vm.updateRealtimeDragPreview()
                        } label: {
                            Image(systemName: "plus").frame(width: 14, height: 14)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isVideoLoaded)
                    }
                    Slider(value: $vm.windowShiftX, in: -300.0...300.0) { editing in
                        if editing { vm.beginRecipeSliderUndo(actionName: String(localized: "Window Shift")) } else { vm.endRecipeSliderUndo() }
                    }
                    .tint(.brightAmber)
                    .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isVideoLoaded)
                    .onChange(of: vm.windowShiftX) { _, _ in
                        guard !vm.isVideoLoaded else { return }
                        vm.updateRealtimeDragPreview()
                    }
                    if vm.isVideoLoaded {
                        Text(LocalizedStringKey("Depth Offset Video Auto Window Note"))
                            .appSystemFont(size: 9.5)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .opacity(vm.isVideoLoaded ? 0.5 : 1.0)

                // 3点セット: Depth Gamma
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Depth Gamma")
                            .appSystemFont(size: 11.5, weight: .semibold)
                        Spacer()
                        ResetButton(isModified: abs(vm.depthGamma - 1.0) > 0.05) {
                            vm.depthGamma = 1.0
                        }
                        .disabled(vm.isProcessing)
                        NumericInput(value: $vm.depthGamma, range: 0.4...2.2, format: "%.2f")
                            .disabled(vm.isProcessing)
                    }
                    Slider(value: $vm.depthGamma, in: 0.4...2.2) { editing in
                        if editing { vm.beginRecipeSliderUndo(actionName: String(localized: "Depth Gamma")) } else { vm.endRecipeSliderUndo() }
                    }
                    .tint(.brightTeal)
                    .disabled(vm.isProcessing)
                }

                Toggle(String(localized: "LaMa Clean-Plate DIBR"), isOn: $vm.useLaMaCleanPlate)
                    .appSystemFont(size: 11)
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle(String(localized: "Auto-Crop Occlusion Borders"), isOn: $vm.autoCropBorders)
                    .appSystemFont(size: 11)
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                StereoDepthBudgetMeterView(
                    nearPercent: vm.nearParallaxPercent,
                    farPercent: vm.farParallaxPercent,
                    hasWindowViolation: vm.hasWindowViolationRisk,
                    isAvailable: vm.hasLoadedMedia,
                    compact: false
                )
                .padding(.top, 2)

                if vm.isVideoLoaded {
                    Divider().opacity(0.3)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(String(localized: "Video Source"))
                            .appSystemFont(size: 11, weight: .semibold)
                            .foregroundColor(.secondary)
                        Picker("Video Source", selection: $vm.videoInputStereoSource) {
                            ForEach(VideoInputStereoSource.allCases) { src in
                                Text(src.localizedLabel).tag(src)
                            }
                        }
                        .labelsHidden()
                        .disabled(vm.isExportingVideo)
                        .onChange(of: vm.videoInputStereoSource) { _, _ in
                            vm.seekVideoAndRender(to: vm.videoCurrentTimeSeconds, resetSession: true, progressiveWarmup: true)
                        }

                        if let meta = vm.videoMetadata, meta.isLikelySBS && vm.videoInputStereoSource == .full2D {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(localized: "Likely SBS 3D video detected. You can extract one eye to reconstruct comfortable 3D:"))
                                    .font(.system(size: 9.5))
                                    .foregroundColor(.brightAmber)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    Button(String(localized: "SBS → Left Eye")) { vm.videoInputStereoSource = .sbsLeft }
                                        .buttonStyle(.bordered).controlSize(.mini).tint(.brightAmber)
                                    Button(String(localized: "SBS → Right Eye")) { vm.videoInputStereoSource = .sbsRight }
                                        .buttonStyle(.bordered).controlSize(.mini).tint(.brightAmber)
                                }
                            }
                            .padding(6)
                            .background(Color.brightAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Temporal Smoothing")
                                .appSystemFont(size: 11.5, weight: .semibold)
                            Spacer()
                            ResetButton(isModified: abs(vm.videoTemporalSmoothing - 0.85) > 0.02) {
                                vm.videoTemporalSmoothing = 0.85
                            }
                            Text(String(format: "%.0f%%", vm.videoTemporalSmoothing * 100))
                                .appSystemFont(size: 11, design: .monospaced)
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $vm.videoTemporalSmoothing, in: 0.0...1.0)
                            .tint(.brightBlue)
                            .disabled(vm.videoLockDepthRange)
                    }

                    Toggle(String(localized: "Lock Depth Range"), isOn: $vm.videoLockDepthRange)
                        .appSystemFont(size: 11).toggleStyle(.switch).controlSize(.mini)

                    if let meta = vm.videoMetadata, meta.isHDR {
                        Toggle(String(localized: "Preserve HDR (10-bit HLG)"), isOn: $vm.videoPreserveHDR)
                            .appSystemFont(size: 11).tint(.brightAmber).toggleStyle(.switch).controlSize(.mini)
                    }

                    Toggle(String(localized: "Auto Cut Detection"), isOn: $vm.videoAutoCutDetection)
                        .appSystemFont(size: 11).toggleStyle(.switch).controlSize(.mini)
                }

                Button {
                    vm.rerunCurrentConversion()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "cube.transparent.fill")
                        Text(LocalizedStringKey(vm.isVideoLoaded ? "Re-run Video Frame" : "Re-run 2D → 3D Conversion"))
                    }
                }
                .buttonStyle(InspectorActionButtonStyle(accentColor: .brightBlue))
                .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isExportingVideo)
            }
        }
    }

    // MARK: - Tab 1: Restoration, Deblur & AI Colorization (2D専用・1タブ集約)

    private var restoreAndColorizeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            InspectorAccordionSection(
                title: "RESTORATION & TONE",
                accentColor: .brightPink,
                shortcutHint: "⌥⌘2",
                summary: nil,
                borderColor: Color.brightPink.opacity(0.35),
                isExpanded: .constant(true)
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    if vm.isVideoLoaded {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "film")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.brightAmber)
                                .padding(.top, 1)
                            Text(LocalizedStringKey("Video Restoration Guardrail Note"))
                                .appSystemFont(size: 10.5)
                                .foregroundColor(.white.opacity(0.88))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .background(Color.brightAmber.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.brightAmber.opacity(0.38), lineWidth: 0.8))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Print Tone").appSystemFont(size: 11, weight: .semibold).foregroundColor(.secondary)
                        Picker("Print Tone", selection: $vm.printTone) {
                            ForEach(VintagePrintTone.allCases, id: \.self) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        sliderRow("Auto-Level (B/W Point)", value: $vm.autoLevelStrength, range: 0...1, defaultValue: 0, tint: .brightAmber)
                        sliderRow("Local Contrast (CLAHE)", value: $vm.localContrastStrength, range: 0...1, defaultValue: 0, tint: .brightPink)
                    }
                    .disabled(vm.isVideoLoaded)
                    .opacity(vm.isVideoLoaded ? 0.45 : 1.0)
                    .help(vm.isVideoLoaded ? String(localized: "Video AutoLevel CLAHE Still Only Tooltip") : "")

                    Divider().opacity(0.3)

                    Toggle(isOn: $vm.isNegativeInverted) {
                        HStack(spacing: 6) {
                            Image(systemName: vm.isNegativeInverted ? "circle.lefthalf.filled.inverse" : "circle.lefthalf.filled")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(vm.isNegativeInverted ? .brightPink : .secondary)
                            Text(LocalizedStringKey("Invert Negative / Positive"))
                                .appSystemFont(size: 11.5, weight: .semibold)
                            Spacer()
                            Text("I")
                                .appSystemFont(size: 10, weight: .semibold, design: .monospaced)
                                .foregroundColor(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(.brightPink)
                    .disabled(vm.isProcessing || vm.isExportingVideo)
                    .help(String(localized: "Invert Negative / Positive") + " (I)")

                    Divider().opacity(0.3)

                    Text("NAFNET-GOPRO OPTICAL DEBLUR")
                        .appSystemFont(size: 10.5, weight: .bold)
                        .foregroundColor(.brightPink)

                    sliderRow("Optical Deblur Strength", value: $vm.deblurStrength, range: 0...1, defaultValue: 0, tint: .brightPink)
                    sliderRow("Texture / Foliage Protection", value: $vm.textureProtection, range: 0...1, defaultValue: 0.60, tint: .brightBlue)

                    if vm.isVideoLoaded {
                        Text(LocalizedStringKey("Video Deblur Playback Note"))
                            .appSystemFont(size: 9.5)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            InspectorAccordionSection(
                title: "AI COLORIZATION (DDCOLOR)",
                accentColor: .brightPink,
                shortcutHint: "",
                summary: nil,
                borderColor: Color.brightPink.opacity(0.30),
                isExpanded: .constant(true)
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    if let resolvedColorizer = StereoVintageRestorationEngine.resolveColorizerModel(preferred: settings.preferredColorizerModel) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.brightTeal)
                                .frame(width: 6, height: 6)
                            Text(resolvedColorizer.model?.shortLabel ?? "StereoColorizer")
                                .appSystemFont(size: 10.5, weight: .semibold)
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer()
                            Button("設定…") {
                                settings.selectedSettingsTab = .aiModels
                                openSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.brightAmber)
                                    .padding(.top, 1)
                                Text("DDColor AI 彩色モデル未導入（手彩色フォールバック動作中）")
                                    .appSystemFont(size: 10.5, weight: .medium)
                                    .foregroundColor(.white.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button {
                                settings.selectedSettingsTab = .aiModels
                                openSettings()
                            } label: {
                                Label("AI 彩色モデルを導入...", systemImage: "square.and.arrow.down")
                                    .appSystemFont(size: 10.5, weight: .semibold)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.brightPink)
                            .controlSize(.small)
                        }
                        .padding(8)
                        .background(Color.brightAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.brightAmber.opacity(0.35), lineWidth: 0.8))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Colorization Mode").appSystemFont(size: 11, weight: .semibold).foregroundColor(.secondary)
                        Picker("Colorization Mode", selection: Binding(
                            get: { vm.colorMode.sanitizedFor2DToStereo },
                            set: { vm.colorMode = $0.sanitizedFor2DToStereo }
                        )) {
                            ForEach(StereoColorizationMode.supportedIn2DToStereo, id: \.self) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .labelsHidden()
                    }

                    sliderRow("Color Strength", value: $vm.colorStrength, range: 0...1, defaultValue: 0.70, tint: .brightPink)
                        .disabled(vm.colorMode == .off)
                        .opacity(vm.colorMode == .off ? 0.45 : 1.0)

                    sliderRow("Paper & Dye Warmth", value: $vm.paperWarmth, range: 0...1, defaultValue: 0.30, tint: .brightAmber)
                        .disabled(vm.colorMode != .handTinted1890s)
                        .opacity(vm.colorMode != .handTinted1890s ? 0.40 : 1.0)
                        .help(vm.colorMode == .handTinted1890s
                              ? "1890s 手彩色の鶏卵紙・染料の温かみを調整します"
                              : "1890s Hand-Tinted (Watercolor) モード専用の紙地・染料トーン設定です")

                    Text(LocalizedStringKey(vm.isVideoLoaded ? "Video Colorization Temporal Hint" : "Colorization 2D Hint"))
                        .appSystemFont(size: 10.5)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Tab 2: Export & Batch Output (写真10形式・動画9形式・一括バッチ・空間配信)

    private var exportTabSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            InspectorAccordionSection(
                title: "EXPORT & BATCH OUTPUT",
                accentColor: .brightTeal,
                shortcutHint: "⌥⌘3",
                summary: nil,
                borderColor: Color.brightTeal.opacity(0.35),
                isExpanded: .constant(true)
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    if vm.isVideoLoaded {
                        HStack(spacing: 8) {
                            Text("Video Format").appSystemFont(size: 11.5, weight: .semibold).foregroundColor(.secondary)
                            Spacer()
                            Picker("Video Format", selection: $vm.videoExportFormat) {
                                ForEach(StereoVideoExportFormat.allCases) { fmt in
                                    Text(LocalizedStringKey(fmt.rawValue)).tag(fmt)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(maxWidth: 230)
                            .disabled(vm.isExportingVideo)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text("Stereo Layout").appSystemFont(size: 11.5, weight: .semibold).foregroundColor(.secondary)
                            Spacer()
                            Picker("Stereo Layout", selection: $vm.exportLayout) {
                                ForEach(StereoExportLayout.allCases) { layout in
                                    Text(LocalizedStringKey(layout.rawValue)).tag(layout)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(maxWidth: 230)
                            .disabled(vm.isBatchRunning)
                        }

                        HStack(spacing: 8) {
                            Text("Image Format").appSystemFont(size: 11.5, weight: .semibold).foregroundColor(.secondary)
                            Spacer()
                            if vm.exportLayout.supportsCustomImageFormat {
                                Picker("Image Format", selection: $vm.exportImageFormat) {
                                    ForEach(StereoExportImageFormat.allCases) { fmt in
                                        Text(fmt.rawValue).tag(fmt)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 150)
                                .disabled(vm.isBatchRunning)
                            } else {
                                Text(vm.exportLayout.fixedFormatLabel)
                                    .appSystemFont(size: 11, weight: .semibold, design: .monospaced)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .frame(height: 24)
                    }

                    // 共通出力先 + バッチ設定ポップオーバー（ViewStereo 準拠）
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.system(size: 10.5))
                            .foregroundColor(.brightTeal)
                        Text(vm.batchCustomOutputFolder?.lastPathComponent ?? WorkspaceScanner.defaultOutputFolderName)
                            .appSystemFont(size: 10.5, design: .monospaced)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Button("Output...") { vm.chooseBatchOutputFolder() }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(vm.isBatchRunning || vm.isExportingVideo)

                        Button {
                            isShowingBatchSettingsPopover.toggle()
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.brightTeal)
                        .popover(isPresented: $isShowingBatchSettingsPopover, arrowEdge: .leading) {
                            batchSettingsPopover
                        }
                    }

                    if vm.isExportingVideo {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(vm.videoExportStatusText.isEmpty ? "Exporting 3D Video..." : vm.videoExportStatusText)
                                    .appSystemFont(size: 10.5, weight: .medium, design: .monospaced)
                                    .foregroundColor(.white)
                                Spacer()
                                Text("\(Int(vm.videoExportProgress * 100))%")
                                    .appSystemFont(size: 10.5, weight: .bold, design: .monospaced)
                                    .foregroundColor(.brightTeal)
                            }
                            ProgressView(value: vm.videoExportProgress).tint(.brightTeal)
                        }

                        Button {
                            vm.cancelVideoExport()
                        } label: {
                            Label("Cancel Export", systemImage: "xmark.circle.fill")
                                .appSystemFont(size: 11.5, weight: .bold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(StereoTintedButtonStyle(accent: .palestineRed, fullWidth: true))
                    } else {
                        VStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Button {
                                    vm.quickExportToWorkspaceOutput()
                                } label: {
                                    Label(vm.isVideoLoaded ? "Export 3D Video" : "Quick Export", systemImage: vm.isVideoLoaded ? "film.stack.fill" : "bolt.fill")
                                        .appSystemFont(size: 11.5, weight: .bold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(StereoTintedButtonStyle(accent: .palestineGreen, fullWidth: true))
                                .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isBatchRunning)

                                if vm.isBatchRunning {
                                    Button {
                                        vm.cancelBatchExport()
                                    } label: {
                                        Label("Cancel", systemImage: "xmark.circle.fill")
                                            .appSystemFont(size: 11.5, weight: .bold)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                    }
                                    .buttonStyle(StereoTintedButtonStyle(accent: .palestineRed, fullWidth: true))
                                } else {
                                    let count = vm.resolvedBatchTargetItems.count
                                    let hasSelection = !vm.selectedNodeIDs.isEmpty
                                    let batchLabel = hasSelection
                                        ? String(format: String(localized: "Batch Selected (%lld)"), count)
                                        : String(format: String(localized: "Batch Folder (%lld)"), count)
                                    Button {
                                        vm.startUnifiedBatchExport()
                                    } label: {
                                        Label(batchLabel, systemImage: "cube.transparent.fill")
                                            .appSystemFont(size: 11.5, weight: .bold)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                    }
                                    .buttonStyle(StereoTintedButtonStyle(accent: .brightBlue, fullWidth: true))
                                    .disabled(count == 0 || vm.isProcessing)
                                }
                            }

                            HStack(spacing: 6) {
                                Button {
                                    vm.exportCurrentMedia()
                                } label: {
                                    Label("Save As...", systemImage: "square.and.arrow.down")
                                        .appSystemFont(size: 11, weight: .semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                }
                                .buttonStyle(.bordered)
                                .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isBatchRunning)

                                SpatialDeliveryMenuButton(
                                    isEnabled: vm.hasLoadedMedia && !vm.isProcessing && !vm.isBatchRunning && !vm.isExportingVideo,
                                    prepareItems: {
                                        try await vm.prepareCurrentMediaForDelivery()
                                    },
                                    onStatusUpdate: { msg in
                                        vm.statusMessage = msg
                                    }
                                )
                            }

                            // 16-bit 深度 & RGB+D 書き出し（写真・動画現在フレーム両対応）
                            HStack(spacing: 6) {
                                Button {
                                    vm.exportDepth16PNG()
                                } label: {
                                    Label("16-bit Depth", systemImage: "square.3.layers.3d")
                                        .appSystemFont(size: 11, weight: .semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3)
                                }
                                .buttonStyle(.bordered)
                                .disabled(!vm.hasReadyDepthForExport)
                                .help(vm.isVideoLoaded
                                      ? String(localized: "Export Current Video Frame 16-bit Depth Tooltip")
                                      : String(localized: "Export 16-bit Depth Map"))

                                Button {
                                    vm.exportRGBDPNG()
                                } label: {
                                    Label("16-bit RGB+D", systemImage: "rectangle.split.2x1")
                                        .appSystemFont(size: 11, weight: .semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3)
                                }
                                .buttonStyle(.bordered)
                                .disabled(!vm.hasReadyDepthForExport)
                                .help(vm.isVideoLoaded
                                      ? String(localized: "Export Current Video Frame 16-bit RGB+D Tooltip")
                                      : String(localized: "Export 16-bit RGB+D PNG"))
                            }
                        }
                    }
                }
            }

            // Send to Studio セクション（写真・動画現在フレーム両対応）
            InspectorAccordionSection(
                title: "SEND TO STUDIO (RGB+D)",
                accentColor: .brightBlue,
                shortcutHint: "",
                summary: nil,
                borderColor: Color.brightBlue.opacity(0.32),
                isExpanded: .constant(true)
            ) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(StudioAppTarget.otherApps(excluding: .twoDToStereo), id: \.self) { target in
                        Button {
                            vm.sendToStudioApp(target)
                        } label: {
                            Label(target.displayName, systemImage: "arrow.up.forward.app")
                                .appSystemFont(size: 11, weight: .semibold)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(StereoTintedButtonStyle(accent: .brightBlue, compact: true, fullWidth: true))
                        .disabled(!vm.hasReadyDepthForExport)
                        .help(vm.isVideoLoaded
                              ? String(format: String(localized: "Send Current Video Frame to %@ (RGB+D)"), target.displayName)
                              : String(format: String(localized: "Send to %@ (RGB+D)"), target.displayName))
                    }
                }
            }
        }
    }

    private var batchSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(LocalizedStringKey("Batch & Output Settings"))
                .appSystemFont(size: 12.5, weight: .bold)
                .foregroundColor(.white)
            Divider().opacity(0.3)

            Toggle("動画も一括バッチキューに含める（写真 \(vm.batchTargetPhotoCount) / 動画 \(vm.batchTargetVideoCount)）", isOn: $vm.batchIncludeVideos)
                .appSystemFont(size: 11.5)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.brightBlue)
                .disabled(vm.isBatchRunning)

            Toggle("Include Subfolders (Recursive)", isOn: $vm.batchPreserveSubfolders)
                .appSystemFont(size: 11.5)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.brightTeal)
                .disabled(vm.isBatchRunning)

            if !vm.isVideoLoaded {
                VStack(alignment: .leading, spacing: 4) {
                    Text("バッチ時の動画出力形式")
                        .appSystemFont(size: 11, weight: .semibold)
                        .foregroundColor(.secondary)
                    Picker("Video Format", selection: $vm.videoExportFormat) {
                        ForEach(StereoVideoExportFormat.allCases) { fmt in
                            Text(LocalizedStringKey(fmt.rawValue)).tag(fmt)
                        }
                    }
                    .labelsHidden()
                }
            }
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
        .background(Color(red: 0.12, green: 0.12, blue: 0.15))
    }

    // MARK: - Helpers

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, defaultValue: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(LocalizedStringKey(title))
                    .appSystemFont(size: 11.5, weight: .semibold)
                Spacer()
                ResetButton(isModified: abs(value.wrappedValue - defaultValue) > 0.02) {
                    value.wrappedValue = defaultValue
                }
                Text(String(format: "%.0f%%", value.wrappedValue * 100))
                    .appSystemFont(size: 11, design: .monospaced)
                    .foregroundColor(.secondary)
            }
            Slider(value: value, in: range) { editing in
                if editing { vm.beginRecipeSliderUndo(actionName: title) } else { vm.endRecipeSliderUndo() }
            }
            .tint(tint)
        }
    }
}

/// 2DtoStereo 専用インスペクタータブボタン（標準 macOS ツールチップ `.help` を使用し枠下端との重なりを解消）
private struct TwoDToStereoTabButton: View {
    let titleKey: String
    let icon: String
    let darkColor: Color
    let brightColor: Color
    let shortcut: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var tooltipText: String {
        let localized = NSLocalizedString(titleKey, bundle: Bundle.safeTwoDToStereoModule ?? .main, comment: "")
        return "\(localized) (\(shortcut))"
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .appSystemFont(size: 16, weight: .bold)
                    .foregroundColor(isSelected ? .white : brightColor.opacity(0.9))
                    .frame(height: 18)

                Text(LocalizedStringKey(titleKey))
                    .appSystemFont(size: 11.5, weight: .bold)
                    .foregroundColor(isSelected ? .white : .primary.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.vertical, 4)
            .padding(.horizontal, 3)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(
                            LinearGradient(
                                colors: [darkColor, brightColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: brightColor.opacity(0.45), radius: 5, x: 0, y: 2)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(isHovered ? 0.11 : 0.05))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isSelected ? brightColor : Color.white.opacity(isHovered ? 0.25 : 0.12),
                        lineWidth: isSelected ? 1.5 : 1.0
                    )
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered ? 1.02 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isHovered)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isSelected)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltipText)
    }
}
