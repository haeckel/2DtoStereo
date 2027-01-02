import AppKit
import StereoStudioCore
import SwiftUI

/// 2DtoStereo 設定ウィンドウ（一般 / AI モデル管理 / 集中ライブラリ管理）
struct TwoDToStereoSettingsView: View {
    @ObservedObject var vm: TwoDToStereoViewModel
    @ObservedObject private var settings = TwoDToStereoSettings.shared
    @StateObject private var downloader = StudioDepthModelDownloader(appFolder: TwoDToStereoDepthSynthesizer.appFolderName)
    @StateObject private var auxDownloader = StudioAuxiliaryModelDownloader(appFolder: TwoDToStereoDepthSynthesizer.appFolderName)
    @State private var modelStatusTick: Int = 0
    @State private var auxActionNotice: String? = nil

    private let accentBlue = Color(red: 0.22, green: 0.74, blue: 0.97)
    private let accentPink = Color(red: 0.95, green: 0.42, blue: 0.68)

    var body: some View {
        TabView(selection: $settings.selectedSettingsTab) {
            generalTab
                .tabItem { Label("一般", systemImage: "gearshape") }
                .tag(TwoDToStereoSettingsTab.general)

            aiModelsTab
                .tabItem { Label("AI モデル", systemImage: "cpu") }
                .tag(TwoDToStereoSettingsTab.aiModels)

            libraryTab
                .tabItem { Label("ライブラリ", systemImage: "books.vertical") }
                .tag(TwoDToStereoSettingsTab.library)
        }
        .frame(width: 650, height: 580)
        .preferredColorScheme(.dark)
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("起動・ワークスペース") {
                Picker("起動時の動作", selection: $settings.startupFolderActionRaw) {
                    ForEach(StartupFolderAction.allCases) { act in
                        Text(LocalizedStringKey(act.rawValue)).tag(act.rawValue)
                    }
                }
                Toggle("画像切替時に変換レシピを維持する", isOn: $settings.keepRecipeAcrossImages)
                Toggle("一括バッチ処理に動画も含める", isOn: $settings.batchIncludeVideos)
            }

            Section("レンダリング・メモリ管理") {
                Toggle("LaMa AI クリーンプレート補完を有効化（オクルージョン軽減）", isOn: $settings.useLaMaCleanPlate)
                Toggle("端の引き伸ばし・オクルージョン帯を自動クロップ", isOn: $settings.autoCropBorders)
                Toggle("推論完了後に AI モデルをメモリから自動解放（省メモリ優先）", isOn: $settings.releaseAIModelsAfterGeneration)

                HStack {
                    Spacer()
                    Button("今すぐ AI モデルキャッシュを解放") {
                        TwoDToStereoDepthSynthesizer.shared.releaseCachedModels()
                    }
                }
            }

            Section("アクセシビリティ") {
                Toggle("大きめの文字サイズ（1.2x）を使用する", isOn: $settings.useLargeTextMode)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - AI Models Tab (9 Depth Engines + 3 Shared Auxiliary Models)

    private var aiModelsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Core ML AI モデル管理（全 5 アプリ共通共有）")
                        .font(.headline)
                    Text("既定保存先: ~/Library/Application Support/StereoStudio/Models/（旧アプリ別フォルダも自動検出）")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("モデルフォルダを開く") {
                    let dir = StudioModelLocator.sharedModelsDirectory(subpath: "Models", createIfMissing: true)
                    NSWorkspace.shared.open(dir)
                }
                .controlSize(.small)
            }

            if downloader.isDownloading {
                downloadBanner(
                    message: downloader.statusMessage.isEmpty ? "深度モデルをダウンロード中..." : downloader.statusMessage,
                    progress: downloader.progress,
                    tint: accentBlue
                ) {
                    downloader.cancelDownload()
                }
            }

            if auxDownloader.isDownloading {
                downloadBanner(
                    message: auxDownloader.statusMessage.isEmpty ? "補助 AI モデルをダウンロード中..." : auxDownloader.statusMessage,
                    progress: auxDownloader.progress,
                    tint: accentPink
                ) {
                    auxDownloader.cancelDownload()
                }
            }

            if let err = downloader.errorMessage {
                Text(err).font(.caption).foregroundColor(.red)
            }
            if let err = auxDownloader.errorMessage {
                Text(err).font(.caption).foregroundColor(.red)
            }
            if let notice = auxActionNotice {
                Text(notice).font(.caption).foregroundColor(.green)
            }

            List {
                Section("補助 AI モデル（AI 彩色・LaMa 背景補完・全アプリ共有）") {
                    ForEach(StudioAuxiliaryModel.allCases) { model in
                        auxiliaryModelRow(model)
                    }
                }

                Section("深度推定 AI モデル（全 10 種・シリーズ自動共有）") {
                    if settings.preferredDepthEngine.isDepthPro2Engine {
                        Toggle(NSLocalizedString("Depth Pro 2 High-Res 720p Still Toggle", bundle: .module, comment: ""), isOn: $settings.depthPro2HighRes720p)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                    }
                    ForEach(StudioDepthEngine.allCases) { engine in
                        depthModelRow(engine)
                    }
                }
            }
            .id(modelStatusTick)
        }
        .padding(14)
    }

    private func downloadBanner(
        message: String,
        progress: Double,
        tint: Color,
        onCancel: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(message).font(.caption)
                Spacer()
                Button("キャンセル", action: onCancel)
                    .controlSize(.mini)
            }
            ProgressView(value: progress)
                .tint(tint)
        }
        .padding(8)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func auxiliaryModelRow(_ model: StudioAuxiliaryModel) -> some View {
        let located = model.locateInstalledModel(preferredAppFolder: TwoDToStereoDepthSynthesizer.appFolderName)
        let installed = (located != nil)
        let isPreferredColorizer = model.isColorizerModel && (settings.preferredColorizerModel == model)

        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(model.shortLabel)
                        .font(.system(size: 12.5, weight: .semibold))
                    if isPreferredColorizer && installed {
                        Text("優先使用")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(accentPink.opacity(0.25), in: Capsule())
                            .foregroundColor(accentPink)
                    }
                    if let owner = located?.ownerFolder {
                        Text("共有: \(owner)")
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.green.opacity(0.18), in: Capsule())
                            .foregroundColor(.green)
                    }
                }
                Text(model.badgeSummary)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if installed {
                HStack(spacing: 6) {
                    if model.isColorizerModel {
                        Button(isPreferredColorizer ? "選択済" : "優先") {
                            settings.preferredColorizerModel = model
                            StereoVintageRestorationEngine.releaseCachedModels()
                            modelStatusTick += 1
                        }
                        .controlSize(.small)
                        .disabled(isPreferredColorizer)
                    } else {
                        Text("利用可能")
                            .font(.caption)
                            .foregroundColor(.green)
                    }

                    Button(role: .destructive) {
                        do {
                            if model.isColorizerModel {
                                StereoVintageRestorationEngine.releaseCachedModels()
                            } else if model == .lamaInpaint {
                                StudioCleanPlateGenerator.releaseCachedModel()
                            }
                            _ = try auxDownloader.deleteModel(model)
                            auxActionNotice = "\(model.shortLabel) を削除しました。"
                            modelStatusTick += 1
                        } catch {
                            auxDownloader.errorMessage = "削除に失敗しました: \(error.localizedDescription)"
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("共有フォルダからこのモデルを削除")
                    .disabled(auxDownloader.isDownloading)
                }
            } else {
                Button("ダウンロード") {
                    auxActionNotice = nil
                    auxDownloader.downloadModel(model) { _ in
                        DispatchQueue.main.async {
                            if model.isColorizerModel {
                                settings.preferredColorizerModel = model
                                StereoVintageRestorationEngine.releaseCachedModels()
                            } else if model == .lamaInpaint {
                                StudioCleanPlateGenerator.releaseCachedModel()
                            }
                            auxActionNotice = "\(model.shortLabel) を導入しました。"
                            modelStatusTick += 1
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isColorizerModel ? accentPink : accentBlue)
                .controlSize(.small)
                .disabled(auxDownloader.isDownloading || downloader.isDownloading)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func depthModelRow(_ engine: StudioDepthEngine) -> some View {
        let located = engine.locateInstalledModel(preferredAppFolder: TwoDToStereoDepthSynthesizer.appFolderName)
        let installed = (located != nil)
        let isSelected = (settings.preferredDepthEngine == engine)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(engine.shortLabel)
                        .font(.system(size: 12.5, weight: .semibold))
                    if isSelected {
                        Text("使用中")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(accentBlue.opacity(0.25), in: Capsule())
                            .foregroundColor(accentBlue)
                    }
                    if engine.isDepthPro2Engine {
                        Text("動画推奨")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.green.opacity(0.22), in: Capsule())
                            .foregroundColor(.green)
                    }
                    if let owner = located?.ownerFolder {
                        Text(owner)
                            .font(.system(size: 9.0, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.0)
                            .background(Color.white.opacity(0.08), in: Capsule())
                            .foregroundColor(.secondary)
                    }
                }
                Text(engine.badgeSummary)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if installed {
                Button(isSelected ? "選択済" : "選択") {
                    settings.preferredDepthEngine = engine
                }
                .controlSize(.small)
                .disabled(isSelected)
            } else {
                Button("ダウンロード") {
                    downloader.downloadModel(for: engine) { _ in
                        DispatchQueue.main.async {
                            modelStatusTick += 1
                            settings.preferredDepthEngine = engine
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(accentBlue)
                .controlSize(.small)
                .disabled(downloader.isDownloading || auxDownloader.isDownloading)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Library Tab

    private var libraryTab: some View {
        let lib = TwoDToStereoLibraryManager.shared
        let bytes = lib.libraryTotalBytes()
        let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let resolvedColorizer = StereoVintageRestorationEngine.resolveColorizerModel()
        let lamaInstalled = StudioAuxiliaryModel.lamaInpaint.isInstalled(preferredAppFolder: TwoDToStereoDepthSynthesizer.appFolderName)

        return Form {
            Section("集中ライブラリ (.2dslib)") {
                Toggle(
                    "集中ライブラリ（~/Pictures/2DtoStereo Library.2dslib）を使用する",
                    isOn: Binding(
                        get: { lib.useCentralLibrary },
                        set: { lib.useCentralLibrary = $0 }
                    )
                )
                LabeledContent("保存先") {
                    Text(lib.libraryRootURL.path)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
                LabeledContent("現在の容量") {
                    Text(formatted)
                        .font(.caption.monospacedDigit())
                }
                HStack {
                    Button("Finder で開く") {
                        try? FileManager.default.createDirectory(at: lib.libraryRootURL, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(lib.libraryRootURL)
                    }
                    Button("別のライブラリを選択...") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let u = panel.url {
                            lib.libraryRootURL = u
                        }
                    }
                }
            }

            Section("復元・彩色・補完 AI モデル状態") {
                LabeledContent("NAFNet-GoPro 光学デブラー") {
                    Text(StereoVintageRestorationEngine.isCoreMLDeblurAvailable ? "利用可能（同梱済）" : "未検出")
                        .foregroundColor(StereoVintageRestorationEngine.isCoreMLDeblurAvailable ? .green : .orange)
                }
                LabeledContent("DDColor AI 彩色") {
                    if let hit = resolvedColorizer {
                        let name = hit.model?.shortLabel ?? "StereoColorizer"
                        Text("\(name)（利用可能）")
                            .foregroundColor(.green)
                    } else {
                        Button("未導入（AI モデルタブで導入）") {
                            settings.selectedSettingsTab = .aiModels
                        }
                        .controlSize(.small)
                    }
                }
                LabeledContent("LaMa 背景クリーンプレート") {
                    if lamaInstalled {
                        Text("利用可能（共有済）")
                            .foregroundColor(.green)
                    } else {
                        Button("未導入（AI モデルタブで導入）") {
                            settings.selectedSettingsTab = .aiModels
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
