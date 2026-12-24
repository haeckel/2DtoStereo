import AppKit
import StereoStudioCore
import SwiftUI

extension AboutBrandInfo {
    static let twoDToStereo = AboutBrandInfo(
        prefixTitle: "2Dto",
        suffixTitle: "Stereo",
        badgeLetter: "2",
        subtitleKey: nil,
        engineTagline: "2D Photo & Video to Stereoscopic 3D / Spatial Media Studio",
        fallbackVersion: "0.1.1",
        fallbackBuild: "1",
        websiteURL: URL(string: "https://2dtostereo.p-media.jp/"),
        websiteLabel: "2dtostereo.p-media.jp",
        copyrightText: "© 2026 StereoStudio Labs / P-Media. All rights reserved.",
        windowWidth: 540,
        windowHeight: 390
    )
}

extension StudioUpdateBrandConfig {
    static let twoDToStereo = StudioUpdateBrandConfig(
        appName: "2DtoStereo",
        bundleIdentifier: "jp.p-media.2DtoStereo",
        updateJsonURL: URL(string: "https://2dtostereo.p-media.jp/update.json")!,
        websiteURL: URL(string: "https://2dtostereo.p-media.jp")!,
        fallbackVersion: "0.1.1",
        skippedVersionDefaultsKey: "2DtoStereo_SkippedVersion",
        defaultDMGFileName: "2DtoStereo.dmg"
    )
}

final class TwoDToStereoAppDelegate: NSObject, NSApplicationDelegate {
    weak var vm: TwoDToStereoViewModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSWindow.allowsAutomaticWindowTabbing = false
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            vm?.saveWorkspaceFolderSettings(silent: true)
        }
    }
}

@main
struct TwoDToStereoApp: App {
    @NSApplicationDelegateAdaptor(TwoDToStereoAppDelegate.self) var appDelegate
    @StateObject private var vm = TwoDToStereoViewModel()
    @ObservedObject private var settings = TwoDToStereoSettings.shared
    @Environment(\.openWindow) private var openWindow

    init() {
        StudioUpdateManager.shared.configure(brand: .twoDToStereo)
    }

    private var isJapanese: Bool {
        Locale.preferredLanguages.first?.hasPrefix("ja") ?? true
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView(vm: vm)
                .onAppear {
                    appDelegate.vm = vm
                    vm.handleStartupAction()
                }
                .onOpenURL { url in
                    if url.scheme?.lowercased() == "twodtostereo",
                       let id = StudioHandoffManager.parseHandoffID(from: url),
                       let pkg = try? StudioHandoffManager.readPackage(id: id) {
                        vm.openMediaURL(pkg.colorImageURL)
                    } else if url.pathExtension.lowercased() == "2dslib" {
                        TwoDToStereoLibraryManager.shared.libraryRootURL = url
                        vm.statusMessage = "ライブラリを切り替えました: \(url.lastPathComponent)"
                    } else {
                        vm.handleDroppedURLs([url])
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 860)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(String(localized: "About 2DtoStereo")) {
                    openWindow(id: "about")
                }
                Button(String(localized: "Check for Updates...")) {
                    StudioUpdateManager.shared.checkForUpdates(isUserInitiated: true)
                }
            }

            CommandGroup(replacing: .newItem) {
                Button(String(localized: "New Session")) {
                    vm.resetToInitialState()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(String(localized: "Open 2D Photo / Video...")) {
                    vm.openSingleMediaPanel()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(vm.isBatchRunning)

                Button(String(localized: "Open Workspace Folder...")) {
                    vm.openWorkspaceFolderPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(vm.isBatchRunning)

                Menu(String(localized: "Open Recent Folder")) {
                    let recent = Array(settings.recentWorkspaceFolderPaths.prefix(TwoDToStereoSettings.maxRecentWorkspaceFolderCount))
                    if recent.isEmpty {
                        Text(String(localized: "No Recent Folders"))
                    } else {
                        ForEach(recent, id: \.self) { path in
                            Button(URL(fileURLWithPath: path).lastPathComponent) {
                                let url = URL(fileURLWithPath: path, isDirectory: true)
                                if FileManager.default.fileExists(atPath: path) {
                                    vm.setWorkspaceRootFolder(url)
                                    vm.isShowingFileBrowser = true
                                }
                            }
                        }
                        Divider()
                        Button(String(localized: "Clear Recent Folders")) {
                            settings.clearRecentWorkspaceFolders()
                        }
                    }
                }

                Divider()

                Button(String(localized: "Save Settings (.tstereo)")) {
                    vm.saveWorkspaceFolderSettings(silent: false)
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!vm.hasLoadedMedia)

                Button(String(localized: "Export...")) {
                    vm.exportCurrentMedia()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!vm.hasLoadedMedia || vm.isProcessing || vm.isBatchRunning)

                Button(String(localized: "Photo & Video Batch")) {
                    vm.selectedInspectorTab = .exportBatch
                    vm.startUnifiedBatchExport()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(vm.isBatchRunning || vm.resolvedBatchTargetItems.isEmpty)

                Divider()

                Menu(String(localized: "Send to Studio")) {
                    ForEach(StudioAppTarget.allCases, id: \.self) { target in
                        Button(target.displayName) {
                            vm.sendToStudioApp(target)
                        }
                    }
                }
                .disabled(!vm.hasLoadedMedia)
            }

            CommandGroup(replacing: .undoRedo) {
                Button(vm.undoState.undoActionName.map { "Undo \($0)" } ?? "Undo") {
                    vm.performUndo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!vm.undoState.canUndo)

                Button(vm.undoState.redoActionName.map { "Redo \($0)" } ?? "Redo") {
                    vm.performRedo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!vm.undoState.canRedo)
            }

            CommandMenu(String(localized: "Stereo Display")) {
                ForEach(Array(StereoDisplayMode.allCases.enumerated()), id: \.element.id) { idx, mode in
                    Button(mode.label) {
                        vm.displayMode = mode
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
                }

                Divider()

                Button(String(localized: "Swap Left / Right")) {
                    vm.isSwapped.toggle()
                }
                .keyboardShortcut("x", modifiers: [])

                Button(String(localized: "Invert Negative / Positive")) {
                    vm.isNegativeInverted.toggle()
                }
                .keyboardShortcut("i", modifiers: [])

                Button(String(localized: "Start Stereo Slideshow")) {
                    vm.startSlideshow()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(vm.filteredMediaNodes.filter { $0.isPhoto }.isEmpty)
            }

            CommandMenu(String(localized: "Panels")) {
                Button(String(localized: "Toggle File Browser")) {
                    withAnimation { vm.isShowingFileBrowser.toggle() }
                }
                .keyboardShortcut("l", modifiers: [.command, .option])

                Button(String(localized: "Toggle Inspector")) {
                    withAnimation { vm.isShowingInspector.toggle() }
                }
                .keyboardShortcut("0", modifiers: [.command, .option])

                Divider()

                ForEach(TwoDToStereoInspectorTab.allCases) { tab in
                    Button(tab.titleKey) {
                        vm.isShowingInspector = true
                        vm.selectedInspectorTab = tab
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(tab.rawValue + 1)")), modifiers: [.command, .option])
                }
            }

            CommandGroup(replacing: .help) {
                Button(String(localized: "2DtoStereo Help")) {
                    openWindow(id: "help")
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }

        Settings {
            TwoDToStereoSettingsView(vm: vm)
        }

        Window("About 2DtoStereo", id: "about") {
            AboutView(brand: .twoDToStereo)
        }
        .windowResizability(.contentSize)

        Window(String(localized: "2DtoStereo Help"), id: "help") {
            HelpView(isJapanese: isJapanese, fallbackAppName: "2DtoStereo")
                .frame(minWidth: 780, minHeight: 620)
        }
    }
}
