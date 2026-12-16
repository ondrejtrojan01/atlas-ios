import AppIntents

/// "Poslouchej v Atlasu" – pro tlačítko Akce, dvojí ťuknutí na záda, widget nebo automatizaci CarPlay.
struct ListenIntent: AppIntent {
    static var title: LocalizedStringResource = "Poslouchej (Atlas)"
    static var description = IntentDescription("Otevře Atlase a začne poslouchat. Pak stačí říct „Atlasi“.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AtlasEngine.shared.startContinuous()
        return .result()
    }
}

struct StopListeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Přestaň poslouchat (Atlas)"

    @MainActor
    func perform() async throws -> some IntentResult {
        AtlasEngine.shared.stopContinuous()
        return .result()
    }
}

struct AtlasShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListenIntent(),
                    phrases: ["Poslouchej v \(.applicationName)", "Spusť \(.applicationName)"],
                    shortTitle: "Poslouchej",
                    systemImageName: "ear")
        AppShortcut(intent: StopListeningIntent(),
                    phrases: ["Přestaň poslouchat v \(.applicationName)"],
                    shortTitle: "Přestaň poslouchat",
                    systemImageName: "stop.circle")
    }
}
