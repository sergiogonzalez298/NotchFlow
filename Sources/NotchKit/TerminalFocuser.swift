import AppKit
import Foundation
import NotchFlowCore
import os

/// Jumps back to the terminal a session lives in. iTerm2 and Terminal.app
/// support exact tab/pane selection by tty; other terminals are activated
/// by application. Requires the one-time Automation consent from macOS.
enum TerminalFocuser {
    private static let logger = Logger(subsystem: "app.notchflow", category: "focus")

    /// Both call sites are on `AppModel`, which is already main-actor; being
    /// explicit lets the permission prompt run where AppKit needs it.
    @MainActor
    static func focus(session: AgentSession) {
        let program = TerminalCatalog.program(fromTerminalIdentity: session.terminal)
        let ttyPath = session.tty.map { "/dev/\($0)" }

        switch program {
        case "iTerm.app":
            runScript(itermScript, arguments: [ttyPath ?? ""])
        case "Apple_Terminal":
            runScript(terminalScript, arguments: [ttyPath ?? ""])
        case "vscode":
            // VS Code-family windows cannot be addressed by tty; the window
            // title carries the workspace name, so match it against the
            // session's project folder. Raising windows through System
            // Events needs the Accessibility grant — activate first so a
            // denied script still lands the user on the editor.
            activateApplication(program: program)
            // This is the first moment the app has any use for Accessibility
            // or Automation, so it is the first moment worth asking. The
            // click that triggers the dialogs is the one that loses its
            // window-exactness; every later one has the grant.
            PermissionPrimer.requestIfNeeded()
            // Extension-hosted sessions live in a chat tab, not a terminal:
            // the extension's URI handler reveals the exact conversation.
            // VS Code routes that URI to the focused window, and in any
            // other window the extension would clone the chat instead of
            // revealing it — so it fires only once the raise script has
            // confirmed the project's own window is front.
            let deepLink = claudeExtensionDeepLink(for: session, program: program)
            if let project = session.cwd.map({ URL(fileURLWithPath: $0).lastPathComponent }),
               let bundleId = runningBundleIdentifier(program: program) {
                runScript(vscodeScript, arguments: [project, bundleId]) { outcome in
                    guard outcome == "matched", let deepLink else { return }
                    DispatchQueue.main.async { NSWorkspace.shared.open(deepLink) }
                }
            }
        case "WarpTerminal":
            if let uuid = sessionToken(of: session),
               let url = URL(string: "warp://session/\(uuid)") {
                NSWorkspace.shared.open(url)
            }
            // If the tab was closed the URL silently does nothing, so the
            // click always at least surfaces Warp.
            activateApplication(program: program)
        case "tmux":
            focusTmux(paneTTY: ttyPath)
        case "Codex Desktop":
            // The session id from the rollout filename IS the conversation
            // id the desktop app deep-links by.
            if let url = URL(string: "codex://threads/\(session.id)") {
                NSWorkspace.shared.open(url)
            }
            activateApplication(program: program)
        default:
            activateApplication(program: program)
        }
    }

    private static func sessionToken(of session: AgentSession) -> String? {
        let parts = session.terminal?.components(separatedBy: " · ") ?? []
        guard parts.count > 1 else { return nil }
        return parts.last
    }

    /// The Claude Code extension registers a URI handler whose /open path
    /// reveals the conversation's tab when it is already open in the
    /// receiving window (and reopens it otherwise). Only extension-hosted
    /// sessions qualify — a CLI session in the integrated terminal must not
    /// be duplicated into a chat panel.
    private static func claudeExtensionDeepLink(for session: AgentSession, program: String?) -> URL? {
        guard session.agent == .claude, sessionToken(of: session) == "claude-vscode" else { return nil }
        let scheme: String
        switch runningBundleIdentifier(program: program) {
        case "com.microsoft.VSCodeInsiders": scheme = "vscode-insiders"
        case "com.todesktop.230313mzl4w4u92": scheme = "cursor"
        case "com.vscodium": scheme = "vscodium"
        default: scheme = "vscode"
        }
        return URL(string: "\(scheme)://anthropic.claude-code/open?session=\(session.id)")
    }

    /// Inside tmux the agent's tty belongs to a pane, not a window: resolve
    /// the pane, switch the attached client to it, then surface whichever
    /// GUI terminal hosts that client.
    private static func focusTmux(paneTTY: String?) {
        guard let paneTTY else { return }
        Task.detached(priority: .userInitiated) {
            guard let tmux = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }

            guard let panes = runCommand(tmux, ["list-panes", "-a", "-F", "#{pane_tty}|#{session_name}|#{window_index}|#{pane_id}"]) else { return }
            guard let match = panes
                .split(separator: "\n")
                .map(String.init)
                .first(where: { $0.hasPrefix(paneTTY + "|") })?
                .split(separator: "|", omittingEmptySubsequences: false)
                .map(String.init),
                match.count >= 4 else { return }
            let (sessionName, windowIndex, paneId) = (match[1], match[2], match[3])

            let client = runCommand(tmux, ["list-clients", "-F", "#{client_tty}"])?
                .split(separator: "\n")
                .first
                .map(String.init)
            if let client {
                _ = runCommand(tmux, ["switch-client", "-c", client, "-t", sessionName])
            }
            _ = runCommand(tmux, ["select-window", "-t", "\(sessionName):\(windowIndex)"])
            _ = runCommand(tmux, ["select-pane", "-t", paneId])

            if let client {
                // Quiet variants: probing both apps must not launch or
                // surface the one that does not host the tmux client.
                runScript(Self.withoutFallbackActivate(itermScript), arguments: [client])
                runScript(Self.withoutFallbackActivate(terminalScript), arguments: [client])
            }
        }
    }

    private static func withoutFallbackActivate(_ script: String) -> String {
        script.replacingOccurrences(
            of: "end repeat\n        activate\n    end tell",
            with: "end repeat\n    end tell"
        )
    }

    private static func runCommand(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func runningApplication(program: String?) -> NSRunningApplication? {
        let candidates = program.map(TerminalCatalog.bundleIdentifiers(forProgram:)) ?? []
        return NSWorkspace.shared.runningApplications.first { application in
            guard let bundleId = application.bundleIdentifier else { return false }
            return candidates.contains(bundleId)
        }
    }

    private static func runningBundleIdentifier(program: String?) -> String? {
        runningApplication(program: program)?.bundleIdentifier
    }

    private static func activateApplication(program: String?) {
        guard let app = runningApplication(program: program) else { return }
        // Cooperative activation is routinely ignored on modern macOS and
        // reads as a dead click; force the switch.
        app.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
    }

    /// Runs the script detached; the completion receives the script's
    /// trimmed stdout ("" on any failure) so callers can gate follow-ups
    /// on what the script actually achieved.
    private static func runScript(
        _ script: String,
        arguments: [String],
        then completion: (@Sendable (String) -> Void)? = nil
    ) {
        Task.detached(priority: .userInitiated) {
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script] + arguments
            process.standardOutput = output
            process.standardError = Pipe()
            do {
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    logger.info("osascript exited with \(process.terminationStatus)")
                }
                completion?(
                    String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                )
            } catch {
                logger.error("failed to run osascript: \(error.localizedDescription)")
                completion?("")
            }
        }
    }

    private static let itermScript = """
    on run argv
        set target to item 1 of argv
        tell application "iTerm2"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if tty of s is target then
                            select s
                            select t
                            select w
                            activate
                            return
                        end if
                    end repeat
                end repeat
            end repeat
            activate
        end tell
    end run
    """

    private static let terminalScript = """
    on run argv
        set target to item 1 of argv
        tell application "Terminal"
            repeat with w in windows
                repeat with t in tabs of w
                    if tty of t is target then
                        set selected tab of w to t
                        set index of w to 1
                        activate
                        return
                    end if
                end repeat
            end repeat
            activate
        end tell
    end run
    """

    /// VS Code titles its windows "editor — root", so a window that ends
    /// with the project name is the exact match; "contains" is the second
    /// pass for custom title formats and .code-workspace roots. Windows on
    /// other Spaces (and native tabs) are invisible to the accessibility
    /// window list, but the app's Window menu names all of them and
    /// clicking the item switches natively — that is the second attempt.
    /// Prints "matched" only when the project's window is verifiably front,
    /// which is what gates the tab deep link.
    private static let vscodeScript = """
    on run argv
        set projectName to item 1 of argv
        set targetBundle to item 2 of argv
        tell application "System Events"
            set proc to first application process whose bundle identifier is targetBundle
            set exactMatch to missing value
            set looseMatch to missing value
            repeat with w in windows of proc
                try
                    set t to name of w
                    if t ends with projectName then
                        set exactMatch to w
                        exit repeat
                    else if looseMatch is missing value and t contains projectName then
                        set looseMatch to w
                    end if
                end try
            end repeat
            if exactMatch is missing value then set exactMatch to looseMatch
            if exactMatch is not missing value then
                perform action "AXRaise" of exactMatch
                set frontmost of proc to true
                delay 0.4
                return "matched"
            end if
            set frontmost of proc to true
            set windowMenuNames to {"Window", "Ventana", "Fenêtre", "Fenster", "Finestra", "Janela"}
            set windowMenuNames to windowMenuNames & {"Venster", "Okno", "Pencere", "ウィンドウ", "窗口", "視窗", "창"}
            repeat with mbi in menu bar items of menu bar 1 of proc
                try
                    set menuName to name of mbi
                    if windowMenuNames contains menuName then
                        repeat with mi in menu items of menu 1 of mbi
                            try
                                if name of mi contains projectName then
                                    click mi
                                    delay 1.0
                                    return "matched"
                                end if
                            end try
                        end repeat
                    end if
                end try
            end repeat
            return "none"
        end tell
    end run
    """
}
