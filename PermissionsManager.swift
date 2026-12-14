import AppKit
import ApplicationServices

/// Tracks Accessibility permission state and provides helpers to
/// open the relevant System Settings pane.
@MainActor
final class PermissionsManager: ObservableObject {

    @Published private(set) var isTrusted = false

    /// Re-checks the permission. When `prompt` is true, the system shows
    /// the "allow access" dialog if the user has never been asked.
    func refresh(prompt: Bool = false) {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue(): true] as CFDictionary
            isTrusted = AXIsProcessTrustedWithOptions(options)
        } else {
            isTrusted = AXIsProcessTrusted()
        }
    }

    /// Opens System Settings → Privacy & Security → Accessibility.
    func openAccessibilitySettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
