import SwiftUI
import NotchFlowCore

// MARK: - Attention ping halo

/// A single soft ring that blooms and fades in 0.6s the moment the model asks
/// for attention. It lives behind the pill and outside the clip so it can
/// spill past the edge like a pulse rather than a contained outline.
struct HaloView: View {
    let pingAt: Date?
    let status: SessionStatus?
    let shape: NotchShape

    /// How long the ring takes to bloom and vanish.
    private static let bloomDuration: TimeInterval = 0.6
    /// The ring is a 0.6s blur fade; 60Hz is already more than the eye can
    /// read, so there is nothing to gain from the display's native rate.
    private static let frameInterval: TimeInterval = 1.0 / 60.0

    var body: some View {
        // An *explicit* schedule stops firing once its dates run out, so the
        // ring costs nothing for the 99% of the time it is invisible — unlike
        // `.animation`, which would keep redrawing an opacity-0 view forever.
        // `pingAt` is a plain `let`, so a new ping re-renders this view and
        // arms a fresh schedule on its own.
        if let pingAt {
            TimelineView(.explicit(Self.frames(from: pingAt))) { timeline in
                ring(at: timeline.date, pingAt: pingAt)
            }
            .allowsHitTesting(false)
        } else {
            Color.clear
                .allowsHitTesting(false)
        }
    }

    private func ring(at date: Date, pingAt: Date) -> some View {
        let elapsed = date.timeIntervalSince(pingAt)
        let alive = elapsed >= 0 && elapsed < Self.bloomDuration
        let decay = max(0, 1 - elapsed / Self.bloomDuration)
        return shape
            .stroke(statusColor(for: status), lineWidth: 3)
            .blur(radius: 4)
            .scaleEffect(CGFloat(1 + 0.6 * decay))
            .opacity(alive ? decay : 0)
    }

    /// The finite set of instants the ring needs, from the ping through the end
    /// of the bloom. The trailing date leaves the view parked at opacity 0.
    private static func frames(from pingAt: Date) -> [Date] {
        Array(stride(from: pingAt, through: pingAt.addingTimeInterval(bloomDuration), by: frameInterval))
    }
}
