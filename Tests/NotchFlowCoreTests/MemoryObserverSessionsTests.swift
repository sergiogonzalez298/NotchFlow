import XCTest
@testable import NotchFlowCore

final class MemoryObserverSessionsTests: XCTestCase {
    func testObserverCwdMatches() {
        XCTAssertTrue(MemoryObserverSessions.matches(
            cwd: "/Users/sergio/.claude-mem/observer-sessions",
            transcriptPath: nil
        ))
    }

    func testObserverTranscriptPathMatches() {
        XCTAssertTrue(MemoryObserverSessions.matches(
            cwd: nil,
            transcriptPath: "/Users/sergio/.claude/projects/"
                + "-Users-sergio--claude-mem-observer-sessions/abc123.jsonl"
        ))
    }

    func testRegularProjectDoesNotMatch() {
        XCTAssertFalse(MemoryObserverSessions.matches(
            cwd: "/Users/sergio/PycharmProjects/NotchFlow",
            transcriptPath: "/Users/sergio/.claude/projects/"
                + "-Users-sergio-PycharmProjects-NotchFlow/abc123.jsonl"
        ))
    }

    /// Hacking on the plugin itself is real work: a checkout named after
    /// claude-mem must not be swallowed by the filter.
    func testClaudeMemCheckoutDoesNotMatch() {
        XCTAssertFalse(MemoryObserverSessions.matches(
            cwd: "/Users/sergio/PycharmProjects/claude-mem",
            transcriptPath: "/Users/sergio/.claude/projects/"
                + "-Users-sergio-PycharmProjects-claude-mem/abc123.jsonl"
        ))
    }

    func testProjectDirectoryNameMatchesOnlyObserverSessions() {
        XCTAssertTrue(MemoryObserverSessions.matchesProjectDirectory(
            named: "-Users-sergio--claude-mem-observer-sessions"
        ))
        XCTAssertFalse(MemoryObserverSessions.matchesProjectDirectory(
            named: "-Users-sergio-PycharmProjects-NotchFlow"
        ))
        XCTAssertFalse(MemoryObserverSessions.matchesProjectDirectory(
            named: "-Users-sergio-PycharmProjects-claude-mem"
        ))
    }

    func testEventPredicateReadsBothFields() {
        let byCwd = AgentEvent(
            type: .toolStarted,
            agent: .claude,
            sessionId: "s1",
            cwd: "/Users/sergio/.claude-mem/observer-sessions"
        )
        XCTAssertTrue(byCwd.isMemoryObserver)

        let byTranscript = AgentEvent(
            type: .turnCompleted,
            agent: .claude,
            sessionId: "s2",
            transcriptPath: "/Users/sergio/.claude/projects/"
                + "-Users-sergio--claude-mem-observer-sessions/s2.jsonl"
        )
        XCTAssertTrue(byTranscript.isMemoryObserver)

        let regular = AgentEvent(
            type: .toolStarted,
            agent: .claude,
            sessionId: "s3",
            cwd: "/Users/sergio/PycharmProjects/NotchFlow"
        )
        XCTAssertFalse(regular.isMemoryObserver)
    }
}
