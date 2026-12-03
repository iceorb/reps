import AppIntents

/// What the Live Activity buttons do. The app fills these in at launch; the widget extension
/// only names the intents, the system runs them in the app's process.
@MainActor
enum TimerActivityActions {
    static var toggle: (() async -> Void)?
    static var finish: (() async -> Void)?
}

struct ToggleTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or resume the practice timer"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await TimerActivityActions.toggle?()
        return .result()
    }
}

struct FinishTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Finish the practice session"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await TimerActivityActions.finish?()
        return .result()
    }
}
