import AppKit
import StereoStudioCore
import SwiftUI

/// 2DtoStereo 設定ウィンドウ（一般 / AI 深度モデル管理 / 集中ライブラリ管理）
struct TwoDToStereoSettingsView: View {
    @ObservedObject var vm: TwoDToStereoViewModel
    @ObservedObject private var settings = TwoDToStereoSettings.shared
    @StateObject private var downloader = StudioDepthModelDownloader(appFolder: TwoDToStereoDepthSynthesizer.appFolderName)
    @State private var modelStatusTick: Int = 0

    private let accentBlue = Color(red: 0.22, green: 0.74, blue: 0.97)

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
        .frame(width: 620, height: 470)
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

    // MARK: - AI Models Tab (9 Engines + Cross-App Sharing)

    private var aiModelsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Core ML 深度推定モデル（全9種・シリーズ自動共有）")
                        .font(.headline)
                    Text("ViewStereo / DepthStereo / PanorStereo / SplatStereo と共通のモデルを自動検出し再利用します。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("モデルフォルダを開く") {
                    let dir = StudioModelLocator.preferredStorageDirectory(appFolder: TwoDToStereoDepthSynthesizer.appFolderName)
                    NSWorkspace.shared.open(dir)
                }
                .controlSize(.small)
            }

            if downloader.isDownloading {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(downloader.statusMessage.isEmpty ? "ダウンロード中..." : downloader.statusMessage)
                            .font(.caption)
                        Spacer()
                        Button("キャンセル") {
                            downloader.cancelDownload()
                        }
                        .controlSize(.mini)
                    }
                    ProgressView(value: downloader.progress)
                        .tint(accentBlue)
                }
                .padding(8)
                .background(accentBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            if let err = downloader.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            List {
                ForEach(StudioDepthEngine.allCases) { engine in
                    let installed = engine.isInstalled(preferredAppFolder: TwoDToStereoDepthSynthesizer.appFolderName)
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
                            .disabled(downloader.isDownloading)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .id(modelStatusTick)
        }
        .padding(14)
    }

    // MARK: - Library Tab

    private var libraryTab: some View {
        let lib = TwoDToStereoLibraryManager.shared
        let bytes = lib.libraryTotalBytes()
        let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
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

            Section("同梱 AI 復元・彩色モデル") {
                LabeledContent("NAFNet-GoPro 光学デブラー") {
                    Text(StereoVintageRestorationEngine.isCoreMLDeblurAvailable ? "利用可能（同梱済）" : "未検出")
                        .foregroundColor(StereoVintageRestorationEngine.isCoreMLDeblurAvailable ? .green : .orange)
                }
                LabeledContent("DDColor AI 彩色 (StereoColorizer)") {
                    Text(StereoVintageRestorationEngine.isCoreMLColorizerAvailable ? "利用可能（同梱済）" : "未検出")
                        .foregroundColor(StereoVintageRestorationEngine.isCoreMLColorizerAvailable ? .green : .orange)
                }
            }
        }
        .formStyle(.grouped)
    }
}
