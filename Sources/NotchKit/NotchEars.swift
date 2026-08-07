import SwiftUI
import NotchFlowCore

/// The collapsed island's two ears, flanking the physical notch: the eyes on
/// the left, the running-agent count on the right, and — when there is a
/// quota to report — the session percentage and its reset countdown.
///
/// The quota peek lives in the width the island *gains*, not in the width the
/// ears already had. That is the whole point of the layout below: the island
/// widens symmetrically to stay centred on the hardware, so anything laid out
/// across the widened ear would drag the eyes off to one side and back again
/// every time a quota appeared or went stale. Pinning the original ear slot
/// and hanging the new content outside it leaves the eyes and the count
/// exactly where they were.
struct NotchEarsBar: View {
    @ObservedObject var model: AppModel
    let expression: EyeExpression
    let color: Color
    let quota: QuotaState?
    let sessionCount: Int

    /// The ear as it is without any peek: what the eyes and the count are
    /// centred in, and what they stay centred in once the peek arrives.
    private var baseEarWidth: CGFloat {
        max((model.geometry.collapsedSize.width - (model.geometry.notchWidth ?? 0)) / 2, 34)
    }

    /// The extra width each side gained for the peek — zero when the island
    /// has not widened, which is also when the peek must not draw at all.
    private var peekWidth: CGFloat {
        (model.displayCollapsedSize.width - model.geometry.collapsedSize.width) / 2
    }

    var body: some View {
        HStack(spacing: 0) {
            if peekWidth > 0, let fraction = quota.map(quotaPeekFraction) {
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(usageColor(fraction))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(width: peekWidth)
            }
            MoriEyesView(
                expression: expression,
                color: color,
                pointerBias: model.pointerBias,
                celebrateAt: model.celebrationAt,
                winkAt: model.winkAt
            )
            .frame(width: 24, height: 14)
            .frame(width: baseEarWidth)
            Spacer(minLength: 0)
            Text("\(sessionCount)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: baseEarWidth)
            if peekWidth > 0, let resetsAt = quota?.primary?.resetsAt {
                QuotaResetCountdown(resetsAt: resetsAt)
                    .frame(width: peekWidth)
            }
        }
        .frame(height: model.geometry.collapsedSize.height)
    }
}
