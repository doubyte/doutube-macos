import AppKit
import Foundation
import FrameCore

@main
struct AppModelChecks {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let suite = "app.doutube.mac.tests.preferences.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(defaults: defaults)
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            precondition(condition(), label)
            count += 1
        }
        // Exercise the actual @Published observer that previously overflowed
        // the stack on every native settings or density change. No page loads.
        for _ in 0..<5 {
            model.preferences.density = "compact"
            check(model.preferences.density == "compact", "compact update")
            model.preferences.density = "comfortable"
            check(model.preferences.density == "comfortable", "comfortable update")
        }
        model.preferences.theme = "light"
        check(model.preferences.theme == "light", "theme update")
        model.preferences.focusByDefault = true
        check(model.preferences.focusByDefault, "default focus update")
        model.preferences.enhancedLayout = false
        check(!model.preferences.enhancedLayout, "enhancement update")
        model.preferences.density = "invalid"
        check(model.preferences.density == "comfortable", "invalid density normalized")
        model.preferences.theme = "invalid"
        check(model.preferences.theme == "system", "invalid theme normalized")
        model.preferences.quality = "invalid"
        check(model.preferences.quality == "auto", "invalid quality normalized")
        let saved = try JSONDecoder().decode(ShellPreferences.self, from: defaults.data(forKey: "shell-preferences-v4")!)
        check(saved == model.preferences, "normalized values persisted")
        let restored = AppModel(defaults: defaults)
        check(restored.preferences == model.preferences, "settings restored without migration reset")
        print("PASS: \(count) AppModel preference checks")
    }
}
