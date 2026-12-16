import SwiftUI

@main
struct AtlasApp: App {
    @StateObject private var settings = Settings.shared
    @StateObject private var engine = AtlasEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(engine)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onChange(of: scenePhase) { _, phase in
                    // Otevřeš appku -> rovnou poslouchá, stačí říct "Atlasi…"
                    if phase == .active {
                        Reminders.requestPermission()
                        Task { await Reminders.sync() }
                    }
                    if phase == .active, settings.autoListen, settings.configured, !engine.continuous,
                       engine.cameraQuestion == nil {
                        engine.startContinuous()
                    }
                }
        }
    }
}

enum Theme {
    static let bg = Color(red: 0.043, green: 0.051, blue: 0.071)
    static let card = Color(red: 0.082, green: 0.098, blue: 0.133)
    static let line = Color(red: 0.145, green: 0.169, blue: 0.22)
    static let muted = Color(red: 0.545, green: 0.576, blue: 0.655)
    static let accent = Color(red: 0.6, green: 0.42, blue: 1.0)
    static let accent2 = Color(red: 0.36, green: 0.55, blue: 1.0)
}
