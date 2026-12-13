import SwiftUI
import UserNotifications

/// Rest timer shown between sets during an active workout.
/// Uses TimelineView for periodic updates, which survives parent view re-renders
/// (unlike Timer.publish, which gets recreated and cancelled on each re-render).
///
/// Three dismissal paths:
/// - Natural expiry: parent's `onExpired` runs and should NOT cancel the pending notification
///   (system delivers it normally; cancelling races against system delivery, especially when
///   the debugger keeps the app alive in background).
/// - X button: parent's `onCancelTapped` runs and SHOULD cancel the pending notification.
/// - Done button: parent's `finishWorkout()` calls its dismiss helper which cancels the notification.
struct BreakTimerView: View {

    static let notificationIdentifier = "workoutRestTimerNotification"

    /// Ring + Up Next stacked (the compact panel, the iPhone Duo's side
    /// pane) or side by side (the band above the list, Duo open and tall).
    enum Axis { case vertical, horizontal }

    /// Total rest, for the ring's progress.
    let durationSeconds: Int
    /// When the rest ends. The countdown is derived from it rather than from
    /// the view's own start time, so the view can be rebuilt mid-rest (the
    /// iPhone Duo opening or closing moves the timer between the top panel
    /// and the side pane) without restarting the countdown.
    let endDate: Date
    @Binding var timerVisible: Bool
    let nextExerciseName: String?
    let nextSetDescription: String?
    let onExpired: () -> Void
    let onCancelTapped: () -> Void
    /// Chosen by the parent from the space it gives the timer (never from
    /// UIScreen.main: on iPhone Duo the screen is not the window).
    let ringDiameter: CGFloat
    /// False where the cancel moves elsewhere: the small-screen top bar, or
    /// the iPhone Duo's side column (Skip Rest).
    let showsCancelButton: Bool
    var axis: Axis = .vertical
    /// Centre the stacked layout in a tall space (the iPhone Duo's side
    /// pane) instead of hanging it from the top (the compact panel).
    var centersVertically: Bool = false
    /// The compact panel collapsed to header height, so the list can be
    /// browsed mid-rest: a small ring beside a one-line Up Next. `axis` is
    /// ignored.
    var isCollapsed: Bool = false
    /// Collapses (or, collapsed, expands) the compact panel. Nil where the
    /// timer has a place of its own (the iPhone Duo's pane and band).
    var onToggleCollapsed: (() -> Void)? = nil

    @State private var hasExpired = false

    @EnvironmentObject var settings: GlobalSettings
    @EnvironmentObject var sessionClient: SessionClient

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = remainingSeconds(at: context.date)
            let total = durationSeconds
            let progress = total > 0 ? CGFloat(remaining) / CGFloat(total) : 0

            Group {
                if isCollapsed {
                    HStack(spacing: 14) {
                        miniRing(remaining: remaining, progress: progress)
                        upNext(alignment: .leading, isCompact: true)
                        Spacer(minLength: 0)
                        if showsCancelButton {
                            cancelButton
                        }
                        if let onToggleCollapsed {
                            collapseToggle(expands: true, action: onToggleCollapsed)
                        }
                    }
                } else if axis == .vertical {
                    VStack(spacing: 0) {
                        if centersVertically {
                            Spacer(minLength: 10)
                        } else {
                            Spacer().frame(maxHeight: 10)
                        }
                        peerStrip(at: context.date, bottomPadding: 30)
                        ring(remaining: remaining, progress: progress)
                            .padding(.bottom, 30)
                        upNext(alignment: .center)
                            .padding(.bottom, 30)
                        // Skip and collapse share one row: the compact
                        // panel has no height to spare for a second.
                        if showsCancelButton || onToggleCollapsed != nil {
                            HStack(spacing: 24) {
                                if showsCancelButton {
                                    cancelButton
                                }
                                if let onToggleCollapsed {
                                    collapseToggle(expands: false, action: onToggleCollapsed)
                                }
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                } else {
                    HStack(spacing: 28) {
                        ring(remaining: remaining, progress: progress)
                        VStack(alignment: .leading, spacing: 14) {
                            peerStrip(at: context.date, bottomPadding: 0)
                            upNext(alignment: .leading)
                        }
                        Spacer(minLength: 0)
                        if showsCancelButton {
                            cancelButton
                        }
                    }
                }
            }
            .opacity(timerVisible ? 1 : 0)
            .onChange(of: remaining) { _, newValue in
                if newValue == 0 && !hasExpired {
                    hasExpired = true
                    triggerHapticFeedback()
                    onExpired()
                }
            }
        }
        .onAppear {
            hasExpired = false
            // Rebuilt after the deadline already passed (e.g. the Duo was
            // folded while the rest ran out): the countdown starts at 0 and
            // never changes, so expire now instead of hanging on "0s".
            if remainingSeconds(at: Date()) == 0 {
                hasExpired = true
                onExpired()
            }
        }
    }

    // MARK: Pieces

    /// Peer's parallel countdown — renders only when the peer is also on a
    /// break. Small muted strip so it doesn't compete with the primary timer.
    /// `bottomPadding` is applied inside, so a solo rest reserves no space
    /// (padding attached from outside an empty strip still takes room).
    @ViewBuilder
    private func peerStrip(at date: Date, bottomPadding: CGFloat) -> some View {
        if let peerId = sessionClient.peerIds.first,
           let peerTimer = sessionClient.peerBreakTimer[peerId] {
            let peerRemaining = max(0, Int(peerTimer.endDate.timeIntervalSince(date)))
            let peerProfile = sessionClient.peerProfiles[peerId]
            HStack(spacing: 8) {
                avatar(
                    data: peerProfile?.photoData,
                    fallbackInitial: initial(from: peerProfile?.name ?? "?"),
                    diameter: 22
                )
                Text("Also resting · \(peerRemaining)s")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(.systemGray))
                    .monospacedDigit()
            }
            .padding(.bottom, bottomPadding)
        }
    }

    private func ring(remaining: Int, progress: CGFloat) -> some View {
        let compact = ringDiameter < 200
        return ZStack {
            Circle()
                .stroke(style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .foregroundColor(Color(.systemGray4))
            Circle()
                .trim(from: 0, to: progress)
                .stroke(style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .foregroundColor(settings.fgColor)
                .rotationEffect(Angle(degrees: -90))
                .animation(.linear(duration: 1), value: remaining)
            VStack(spacing: 2) {
                Text("Rest for")
                    .font(.system(size: compact ? 17 : 20, weight: .bold))
                    .foregroundColor(settings.fgColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("\(remaining)s")
                    .font(.system(size: compact ? 48 : 60, weight: .bold))
                    .foregroundColor(settings.fgColor)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            // Constrain text width so `minimumScaleFactor` actually
            // triggers (without a width bound the text reports its
            // natural size and never shrinks). 160pt fits "100s" at
            // 60pt and stays well inside the ring on SE.
            .frame(maxWidth: min(160, ringDiameter * 0.7))
        }
        // Explicit ring size: without it the ring shrinks under vertical
        // pressure on small screens.
        .frame(width: ringDiameter, height: ringDiameter)
    }

    /// The collapsed panel's ring: the seconds alone, no "Rest for".
    private func miniRing(remaining: Int, progress: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .foregroundColor(Color(.systemGray4))
            Circle()
                .trim(from: 0, to: progress)
                .stroke(style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .foregroundColor(settings.fgColor)
                .rotationEffect(Angle(degrees: -90))
                .animation(.linear(duration: 1), value: remaining)
            Text("\(remaining)s")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(settings.fgColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: ringDiameter - 16)
        }
        .frame(width: ringDiameter, height: ringDiameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest, \(remaining) seconds left")
    }

    @ViewBuilder
    private func upNext(alignment: HorizontalAlignment, isCompact: Bool = false) -> some View {
        if let exerciseName = nextExerciseName, let setDescription = nextSetDescription {
            VStack(alignment: alignment, spacing: isCompact ? 2 : 6) {
                Text("Up Next")
                    .font(.system(size: isCompact ? 13 : 16, weight: .bold))
                    .foregroundColor(Color(.systemGray))
                Text(exerciseName)
                    .font(.system(size: isCompact ? 18 : 26, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(alignment == .center ? .center : .leading)
                    .lineLimit(isCompact ? 1 : nil)
                    .minimumScaleFactor(isCompact ? 0.7 : 1)
                let parts = setDescription.components(separatedBy: "  →  ")
                if parts.count == 2 {
                    (Text(parts[0]).foregroundColor(settings.fgColor) +
                     Text("  →  \(parts[1])").foregroundColor(Color(.systemGray)))
                        .font(.system(size: isCompact ? 15 : 19, weight: .medium))
                        .lineLimit(isCompact ? 1 : nil)
                        // Collapsed beside Skip + Expand on a phone, the
                        // weight and reps should shrink a little, not cut.
                        .minimumScaleFactor(isCompact ? 0.7 : 1)
                } else {
                    Text(setDescription)
                        .font(.system(size: isCompact ? 15 : 19, weight: .medium))
                        .foregroundColor(Color(.systemGray))
                        .lineLimit(isCompact ? 1 : nil)
                        .minimumScaleFactor(isCompact ? 0.7 : 1)
                }
            }
        }
    }

    /// Collapses the compact panel to header height (chevron up), or
    /// expands it again (chevron down). Drawn like the cancel button.
    private func collapseToggle(expands: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .frame(width: 30, height: 30)
                    .foregroundColor(Color(.systemGray4))
                Image(systemName: expands ? "chevron.down" : "chevron.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(settings.fgColor)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .padding(-7)
        }
        .accessibilityLabel(expands ? "Expand Rest Timer" : "Collapse Rest Timer")
    }

    private var cancelButton: some View {
        Button(action: {
            onCancelTapped()
        }) {
            ZStack {
                Circle()
                    .frame(width: 30, height: 30)
                    .foregroundColor(Color(.systemGray4))
                Image(systemName: "xmark")
                    .resizable()
                    .frame(width: 13, height: 13)
                    .fontWeight(.bold)
                    .foregroundColor(settings.fgColor)
            }
            // 44pt to tap, but laid out at its drawn 30pt: the compact
            // panel has only a few points to spare below it.
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .padding(-7)
        }
        .accessibilityLabel("Skip Rest")
    }

    private func remainingSeconds(at date: Date) -> Int {
        max(0, Int(endDate.timeIntervalSince(date).rounded(.up)))
    }

    /// Schedules the "Break Timer Done" local notification for when this
    /// rest ends. Called once per rest by the workout view (not on appear:
    /// the timer view can be rebuilt mid-rest).
    static func scheduleRestNotification(after seconds: Int) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                Log.debug("[Forge] Notifications not authorized (status: \(settings.authorizationStatus.rawValue))")
                return
            }

            let content = UNMutableNotificationContent()
            content.title = "Break Timer Done"
            content.body = "Time to start your next set!"
            content.sound = UNNotificationSound.default
            content.categoryIdentifier = "workoutCategory"

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
            let request = UNNotificationRequest(identifier: Self.notificationIdentifier, content: content, trigger: trigger)

            center.add(request) { error in
                if let error = error {
                    Log.debug("[Forge] Notification schedule error: \(error)")
                } else {
                    Log.debug("[Forge] Scheduled notification for \(seconds)s from now")
                }
            }
        }
    }

    private func triggerHapticFeedback() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }
}
