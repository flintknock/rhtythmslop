import SwiftUI
#if os(macOS)
import AppKit

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
#endif

enum ActiveScreen: Equatable {
    case menu
    case gameplay(songID: UUID, difficulty: Difficulty, startAtSeconds: Double?)
    case editor(songID: UUID, difficulty: Difficulty)
}

@main
struct FretPulseApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var macAppDelegate
    #endif
    @StateObject private var store = SongLibraryStore()
    @StateObject private var controllerManager = GameControllerManager()
    @State private var screen: ActiveScreen = .menu

    var body: some Scene {
        WindowGroup {
            Group {
                switch screen {
                case .menu:
                    MainMenuView(
                        store: store,
                        controllerManager: controllerManager,
                        onPlay: { song, difficulty in
                            screen = .gameplay(songID: song.id, difficulty: difficulty, startAtSeconds: nil)
                        },
                        onEditChart: { song, difficulty in
                            screen = .editor(songID: song.id, difficulty: difficulty)
                        }
                    )

                case .gameplay(let songID, let difficulty, let startAtSeconds):
                    if let song = store.songs.first(where: { $0.id == songID }) {
                        GameplayView(
                            song: song,
                            difficulty: difficulty,
                            store: store,
                            controllerManager: controllerManager,
                            startAtSeconds: startAtSeconds,
                            onExit: {
                                screen = .menu
                            },
                            onOpenEditor: {
                                screen = .editor(songID: song.id, difficulty: difficulty)
                            }
                        )
                        .id("\(songID.uuidString)-\(difficulty.rawValue)-\(startAtSeconds ?? -2.0)")
                    } else {
                        Color.black.onAppear { screen = .menu }
                    }

                case .editor(let songID, let difficulty):
                    ChartEditorView(
                        songID: songID,
                        difficulty: difficulty,
                        store: store,
                        controllerManager: controllerManager,
                        onClose: {
                            screen = .menu
                        },
                        onPlaytest: { song, diff, startSec in
                            screen = .gameplay(songID: song.id, difficulty: diff, startAtSeconds: startSec)
                        }
                    )
                    .id("editor-\(songID.uuidString)-\(difficulty.rawValue)")
                }
            }
            #if os(macOS)
            .frame(minWidth: 920, minHeight: 620)
            #endif
            .preferredColorScheme(.dark)
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 800)
        #endif
    }
}
