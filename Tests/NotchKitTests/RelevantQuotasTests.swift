import XCTest
import NotchFlowCore
@testable import NotchKit

/// Guards the quota-visibility rule — the class of bug where the "now" strip
/// silently shows only one provider (or none), which reads as "plenty of credit
/// left" when it isn't: this app's worst failure mode.
final class RelevantQuotasTests: XCTestCase {
    private func quota(_ provider: AgentKind, _ used: Double) -> QuotaState {
        QuotaState(provider: provider, usedFraction: used)
    }

    func testPillNeverShowsAStaleProviderQuota() {
        let stale = QuotaState(
            provider: .claude,
            usedFraction: 0.36,
            updatedAt: Date().addingTimeInterval(-1_200)
        )
        // hottest is already freshness-filtered upstream and comes in nil:
        // the pill must yield nothing, not resurrect the stale reading —
        // content in ears the island no longer widens for gets clipped.
        XCTAssertNil(
            QuotaVisibility.pill(all: [stale], provider: .claude, hottest: nil)
        )

        let fresh = quota(.claude, 0.36)
        XCTAssertEqual(
            QuotaVisibility.pill(all: [fresh], provider: .claude, hottest: nil),
            fresh
        )
        XCTAssertEqual(
            QuotaVisibility.pill(all: [stale], provider: .claude, hottest: fresh),
            fresh,
            "with the provider quota stale, the fresh hottest still shows"
        )
    }

    func testPeekFractionTracksTheSessionWindowNotTheMax() {
        let justReset = QuotaState(
            provider: .claude,
            primary: QuotaWindow(usedFraction: 0, durationMinutes: 300),
            secondary: QuotaWindow(usedFraction: 0.21, durationMinutes: 10_080)
        )
        XCTAssertEqual(
            quotaPeekFraction(justReset), 0,
            "after a session reset the weekly figure must not bleed into the peek"
        )
        XCTAssertEqual(quotaPeekFraction(quota(.codex, 0.4)), 0.4)
    }

    func testResetCountdownLabelFormats() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(quotaResetLabel(until: now.addingTimeInterval(118 * 60), now: now), "1h58")
        XCTAssertEqual(quotaResetLabel(until: now.addingTimeInterval(42 * 60), now: now), "42m")
        XCTAssertEqual(quotaResetLabel(until: now.addingTimeInterval(30), now: now), "1m")
        XCTAssertNil(quotaResetLabel(until: now, now: now), "a passed reset shows nothing")
        XCTAssertNil(quotaResetLabel(until: now.addingTimeInterval(-60), now: now))
    }

    func testLiveProviderShownEvenAtLowUsage() {
        let claude = quota(.claude, 0.1)
        XCTAssertEqual(
            QuotaVisibility.relevant(all: [claude], liveProviders: [.claude], hottest: nil),
            [claude]
        )
    }

    func testIdleProviderHiddenBelowThreshold() {
        let codex = quota(.codex, 0.5)
        XCTAssertTrue(
            QuotaVisibility.relevant(all: [codex], liveProviders: [], hottest: nil).isEmpty
        )
    }

    func testIdleProviderShownAtEightyPercentBoundaryInclusive() {
        let codex = quota(.codex, 0.8)
        XCTAssertEqual(
            QuotaVisibility.relevant(all: [codex], liveProviders: [], hottest: nil),
            [codex]
        )
    }

    func testHottestFallbackWhenNothingQualifies() {
        let idle = quota(.claude, 0.3)
        XCTAssertEqual(
            QuotaVisibility.relevant(all: [idle], liveProviders: [], hottest: idle),
            [idle]
        )
    }

    func testEmptyWhenNothingQualifiesAndNoHottest() {
        XCTAssertTrue(
            QuotaVisibility.relevant(all: [], liveProviders: [], hottest: nil).isEmpty
        )
    }

    func testBothLiveProvidersAppearTogether() {
        let claude = quota(.claude, 0.2)
        let codex = quota(.codex, 0.1)
        let shown = QuotaVisibility.relevant(
            all: [claude, codex],
            liveProviders: [.claude, .codex],
            hottest: nil
        )
        XCTAssertEqual(Set(shown.map(\.provider)), [.claude, .codex])
    }
}
