import Foundation

/// The claude-mem plugin compresses conversations into its memory store by
/// running headless "observer" Claude sessions in the background. They write
/// real transcripts under ~/.claude/projects and fire real hooks, so every
/// feed would surface them — but they are the memory system's plumbing, not
/// the user's work, and each one lights up the notch as a phantom agent that
/// wakes whenever a real session does. Observers all run from
/// ~/.claude-mem/observer-sessions, which stamps both the event's cwd and
/// the munged project directory its transcript lands in.
public enum MemoryObserverSessions {
    public static func matches(cwd: String?, transcriptPath: String?) -> Bool {
        if let cwd, cwd.contains("/.claude-mem/") { return true }
        if let transcriptPath, transcriptPath.contains("-claude-mem-observer-sessions/") {
            return true
        }
        return false
    }

    /// Claude Code munges the observer cwd into one project directory name
    /// (`…--claude-mem-observer-sessions`), so the transcript scan can skip
    /// the whole directory instead of parsing files it would only discard.
    public static func matchesProjectDirectory(named name: String) -> Bool {
        name.hasSuffix("-claude-mem-observer-sessions")
    }
}

public extension AgentEvent {
    var isMemoryObserver: Bool {
        MemoryObserverSessions.matches(cwd: cwd, transcriptPath: transcriptPath)
    }
}

public extension AgentSession {
    var isMemoryObserver: Bool {
        MemoryObserverSessions.matches(cwd: cwd, transcriptPath: transcriptPath)
    }
}
