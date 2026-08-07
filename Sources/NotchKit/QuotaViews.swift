import SwiftUI
import NotchFlowCore

/// Which provider quotas the expanded "now" strip shows. Pure, so the rule can
/// be tested without a running view: a quota appears when its provider is
/// currently live, or when any window is ≥80% spent even if idle (so a
/// nearly-exhausted window never hides); with nothing qualifying it falls back
/// to the single hottest quota. Mirrors `NotchIslandView.relevantQuotas`.
enum QuotaVisibility {
    static func relevant(
        all: [QuotaState],
        liveProviders: Set<AgentKind>,
        hottest: QuotaState?
    ) -> [QuotaState] {
        let rows = all.filter { liveProviders.contains($0.provider) || $0.usedFraction >= 0.8 }
        if rows.isEmpty, let hottest { return [hottest] }
        return rows
    }

    /// The quota the collapsed pill/peek shows: the working provider's when
    /// fresh and authenticated, else the hottest one (already filtered the
    /// same way). Staleness matters twice here: an outdated percentage next
    /// to a live countdown reads as current truth, and the island only
    /// widens while `hottestQuota` exists — stale content in freshly
    /// narrowed ears would overflow and clip at the island's edges.
    static func pill(
        all: [QuotaState],
        provider: AgentKind?,
        hottest: QuotaState?,
        now: Date = Date()
    ) -> QuotaState? {
        if let provider,
           let quota = all.first(where: { $0.provider == provider }),
           !quota.isStale(now: now), quota.authProblem != true {
            return quota
        }
        return hottest
    }
}

/// The fraction the collapsed peek shows. It sits next to the session
/// window's countdown, so it must be that window's fraction too — the
/// overall max would flip to the weekly figure right after a session
/// reset and read as a phantom refill.
func quotaPeekFraction(_ quota: QuotaState) -> Double {
    quota.primary?.usedFraction ?? quota.usedFraction
}

/// "1h58" / "42m" until a window resets, nil once it has passed. Pure, so
/// the collapsed peek's countdown can be tested without a clock.
func quotaResetLabel(until resetsAt: Date, now: Date) -> String? {
    let minutes = Int((resetsAt.timeIntervalSince(now) / 60).rounded(.up))
    guard minutes > 0 else { return nil }
    guard minutes >= 60 else { return "\(minutes)m" }
    return "\(minutes / 60)h\(String(format: "%02d", minutes % 60))"
}

/// The countdown half of the collapsed quota peek. Ticks on a timeline so
/// the label never goes stale while the island sits collapsed for hours.
struct QuotaResetCountdown: View {
    let resetsAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            if let label = quotaResetLabel(until: resetsAt, now: timeline.date) {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }
}

/// One dense, readable line per provider: bold window names, percentage in
/// the health color, reset time dimmed. Modeled on what actually reads well
/// at a glance instead of a boxed table.
struct QuotaStripView: View {
    let quotas: [QuotaState]

    var body: some View {
        // One compact line: each provider labeled by name in its own color, so
        // Claude vs Codex is obvious without stacking onto two rows.
        HStack(spacing: 14) {
            ForEach(quotas, id: \.provider) { quota in
                HStack(spacing: 6) {
                    if let logo = providerLogo(quota.provider) {
                        logo.resizable().scaledToFit().frame(height: 13)
                    } else {
                        Text(quota.provider.displayName)
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(agentColor(quota.provider))
                    }
                    if quota.authProblem == true {
                        Text("signed out")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.28))
                    } else {
                        windowsView(for: quota)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func windowsView(for quota: QuotaState) -> some View {
        let windows: [(String, QuotaWindow)] = [
            quota.primary.map { (label(minutes: $0.durationMinutes, fallback: "5h"), $0) },
            quota.secondary.map { (label(minutes: $0.durationMinutes, fallback: "7d"), $0) }
        ].compactMap { $0 }
        HStack(spacing: 8) {
            ForEach(Array(windows.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 3) {
                    Text(entry.0)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.42))
                    Text("\(Int((entry.1.usedFraction * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(usageColor(entry.1.usedFraction))
                }
            }
        }
    }

    private func label(minutes: Int?, fallback: String) -> String {
        guard let minutes else { return fallback }
        if minutes % 1_440 == 0 { return "\(minutes / 1_440)d" }
        if minutes % 60 == 0 { return "\(minutes / 60)h" }
        return fallback
    }
}
