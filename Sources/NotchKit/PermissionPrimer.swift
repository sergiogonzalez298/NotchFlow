import AppKit
import ApplicationServices
import os

/// Surfaces the consents click-to-jump needs at launch, so the first click
/// never dies silently: Accessibility (raising a specific window through
/// System Events) and Automation over System Events (scripting it at all).
/// Both prompts are one-time system dialogs; once granted the calls are
/// silent no-ops.
public enum PermissionPrimer {
    private static let logger = Logger(subsystem: "app.notchflow", category: "permissions")

    public static func requestIfNeeded() {
        if !AXIsProcessTrusted() {
            let options = [
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        requestAutomationConsent()
    }

    /// A no-op script against System Events launches it if needed and pins
    /// the Automation consent to NotchFlow in one step. If consent was
    /// already granted this returns quietly; if it was denied, TCC remembers
    /// and no dialog reappears.
    private static func requestAutomationConsent() {
        Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "tell application \"System Events\" to count processes"]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    logger.info("automation consent for System Events not granted")
                }
            } catch {
                logger.error("failed to probe automation consent: \(error.localizedDescription)")
            }
        }
    }
}
