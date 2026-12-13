import SwiftUI
import Combine
import UIKit
import ActivityKit

// Anchor-preference plumbing for the joint-mode avatar gutter lives in
// `WorkoutAvatarGutter.swift`: RestingSet, RowID, RowAnchorKey.

struct WorkoutInProgressView: View {
    
    //-/////////////////////////////////////////////////
    @EnvironmentObject var planViewModel: PlanViewModel
    //-/////////////////////////////////////////////////
    @EnvironmentObject var exerciseViewModel: ExerciseViewModel
    //-////////////////////////////////////////////////////////
    @EnvironmentObject var completedWorkoutsViewModel: CompletedWorkoutsViewModel
    //-////////////////////////////////////////////////////////
    @EnvironmentObject var healthManager: WorkoutHealthManager
    //-////////////////////////////////////////////////////////
    @EnvironmentObject var sessionClient: SessionClient


    @Environment(\.dismiss) private var dismiss
    @State private var exerciseEditorIsPresented = false
    @State private var focusNameFieldOnEdit = false
    @State private var showOptionsSheet = false
    @State private var optionsSheetExerciseIndex = 0
    @State private var reorderDeleteViewPresented = false
    @State var percentCompleted: Int = 0

    // Break timer coordination state — BreakTimerView owns its own timer state.
    // The parent retains these to coordinate the scroll-view shrink/grow animation.
    /// True while the rest timer has the top toolbar grown over the list
    /// (compact width only). The panel's height and corner radius derive
    /// from it, so they follow the window when the iPhone Duo opens or
    /// closes mid-rest.
    @State private var isRestPanelExpanded = false
    /// The user shrank the rest panel back to header height to browse the
    /// list mid-rest (compact width; every rest starts expanded). The
    /// timer keeps running in the panel; set checkboxes stay locked.
    @State private var isRestPanelCollapsed = false
    /// Counts taps on a checkbox the rest has locked; each one shakes the
    /// timer (`ShakeEffect`) to say why nothing happened.
    @State private var lockedSetTapCount = 0
    @State private var timerEnabled = false      // gates whether BreakTimerView is rendered
    @State private var timerVisible = false      // controls BreakTimerView's opacity
    /// True from a set's tap until its rest ends: the list's buttons
    /// (checkboxes above all) are locked. Whether the list may still
    /// scroll is `isListScrollLocked`.
    @State private var isScrollViewDisabled = false
    @State private var startDate = Date()
    @State private var elapsedSeconds: Int = 0
    private let stopwatchTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    // Animation + Feedback parameters
    let feedbackGenerator = UIImpactFeedbackGenerator(style: .light)
    @State private var popScaleEffect: CGFloat = 1.0
    private var popUpScaleSize: CGFloat = 1.05
    private var popDownScaleSize: CGFloat = 0.95
    let popAnimationSpeed: Double = 0.05
    let popAnimationDelay: Double = 0.05
    @State private var isDoneCheckMarkVisible: Bool = false
    @State private var scrollViewVisible = true
    // Starting timer transition state — flipped by StartingCountdownView's onCompletion
    @State var shouldShowWorkout: Bool = false
    @State var isWorkoutOpacityFull: Bool = false
    @State var scrollViewScaleEffect: CGFloat = 0.95


    @EnvironmentObject var settings: GlobalSettings
    let bgColor = GlobalSettings.shared.bgColor // background colour
    let darkGray = GlobalSettings.shared.darkGray
    let bottomToolbarHeight = GlobalSettings.shared.bottomToolbarHeight // Bottom Toolbar Height
    let setButtonSize = GlobalSettings.shared.setButtonSize
    let setsFontSize = GlobalSettings.shared.setsFontSize
    let setsSpacing = GlobalSettings.shared.setsSpacing
    /// The window's full size, measured. Never UIScreen.main: on iPhone Duo
    /// the screen is not the window (the outer display is 466pt wide but
    /// Forge gets 382), and opening or closing resizes the window in place.
    @State private var containerSize: CGSize = .zero
    private var screenHeight: CGFloat { containerSize.height }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical
    @State private var reorderDetent: PresentationDetent = .medium
    /// The fold while the iPhone Duo is partly open, in the workout area's
    /// coordinates (nil when flat or closed).
    @State private var fold: FoldDivision?
    /// The hinge on the open Duo, folded or flat: the wide layout splits
    /// there either way, so lying flat looks the same as held like a book.
    @State private var hinge: FoldDivision?
    /// SE-class phones (4.7" / 667pt tall) don't have room for the in-ring
    /// cancel button below the break timer + Up Next + safe-area padding.
    /// On these phones the cancel-timer X moves up to the top toolbar,
    /// replacing the disabled back chevron during the rest period.
    var isSmallScreen: Bool { screenHeight > 0 && screenHeight < 700 }

    // MARK: Layout modes (iPhone Duo)
    //
    // Compact width (every iPhone, and the Duo closed) keeps today's layout:
    // the rest timer grows the top toolbar over the list. Regular width (the
    // Duo open) gives the timer its own place so the list stays in view: a
    // pane beside the list when the window is wide, a band above it when
    // tall. Where iOS puts bars in the side column, and on the Duo's inner
    // display generally, the workout's buttons become system toolbar items
    // and the custom bars give way: system bars go vertical by themselves,
    // and in portrait they keep clear of the status corner, which the custom
    // header did not. A paired (collab) workout keeps its own bars for now;
    // that is Part 2.

    /// End/Done/Invite and Add/Edit are system toolbar items (in the side
    /// column, or in horizontal bars on the open Duo in portrait).
    private var usesSystemToolbar: Bool {
        (barsAreVertical || isRegularWidth) && !sessionClient.isPaired
    }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    /// Regular width, wider than tall: the rest timer sits in a side pane.
    private var usesRestPane: Bool { isRegularWidth && containerSize.width > containerSize.height }
    /// Regular width, taller than wide: the rest timer is a band above the list.
    private var usesRestBand: Bool { isRegularWidth && !usesRestPane }
    private var restBandHeight: CGFloat {
        guard usesRestBand else { return 0 }
        // Propped like a laptop (tabletop): the title and timer take the
        // whole top half, to read from the bench; the list starts below
        // the fold.
        if let fold, fold.isHorizontal {
            return max(236, fold.frame.minY - 16 - headerBlockHeight)
        }
        return 236
    }
    /// The title / elapsed / % block. 163pt fits the row of 44pt buttons it
    /// carries with custom bars; with the system toolbar it holds text only.
    private var headerBlockHeight: CGFloat { usesSystemToolbar ? 104 : 163 }
    /// Beside the side column (the closed Duo, the open Duo in landscape)
    /// the title block is a floating panel lined up with the exercise
    /// cards, not a bar across the top. Open in portrait it stays a bar
    /// (it carries the rest band there), as on every other iPhone.
    private var usesFloatingHeader: Bool { usesSystemToolbar && !usesRestBand }
    /// The floating header's gap from the top of the screen: the safe area,
    /// and never less than the cards' 15pt side margin.
    private var floatingHeaderTop: CGFloat { max(safeAreaTop, 15) }
    /// The rest panel has grown over the list (compact width, not collapsed).
    private var restPanelCoversList: Bool {
        isRestPanelExpanded && !isRestPanelCollapsed && !isRegularWidth
    }
    /// The collapsed rest timer stands in for the title block.
    private var showsCollapsedRest: Bool {
        timerEnabled && isRestPanelCollapsed && !isRegularWidth
    }
    /// Scrolling stops only while the rest panel covers the list (and in
    /// the second before it grows). Collapsed, or beside the timer on the
    /// open Duo, the list scrolls with its buttons locked.
    private var isListScrollLocked: Bool {
        isScrollViewDisabled && !(timerEnabled && (isRegularWidth || isRestPanelCollapsed))
    }
    private var topToolBarHeight: CGFloat {
        if restPanelCoversList {
            // 0.8 is the break-timer expansion factor: the panel reaches 80%
            // of the window's height.
            return screenHeight * 0.8 - (usesFloatingHeader ? floatingHeaderTop : 0)
        }
        if usesFloatingHeader {
            // Exactly its contents: gap + title block.
            return 16 + headerBlockHeight
        }
        if usesSystemToolbar {
            // Exactly its contents: inset + gap + title block + rest band.
            return safeAreaTop + 16 + headerBlockHeight + restBandHeight
        }
        return 163 + restBandHeight
    }
    /// Space above the first exercise card (the ScrollView adds the safe
    /// area itself). 118 is load-bearing for the collab chat panel's height
    /// on the custom-bar layout; don't tune it without re-checking chat-
    /// keyboard avoidance.
    private var listTopSpacing: CGFloat {
        if usesRestBand, let fold, fold.isHorizontal {
            return fold.frame.maxY + 8
        }
        if usesFloatingHeader {
            // 16pt below the panel, like the gap between cards.
            // (The panel's height between rests: it grows over the list
            // while resting, and the list must not move.)
            return floatingHeaderTop - safeAreaTop + 16 + headerBlockHeight + 8
        }
        return usesSystemToolbar
            ? 16 + headerBlockHeight + restBandHeight + 8
            : 118 + restBandHeight
    }
    /// Held like a book, or lying flat: the list ends where the hinge
    /// begins and the rest pane starts where it ends, so nothing sits on
    /// the hinge and the two sides match.
    private var bookFold: FoldDivision? {
        guard usesRestPane, let divide = fold ?? hinge, divide.isVertical else { return nil }
        return divide
    }
    private var topToolBarCornerRadius: CGFloat {
        if usesFloatingHeader { return settings.cornerRadiusLarge }
        if usesRestBand { return 30 }
        return restPanelCoversList ? 30 : 0
    }

    // Joint-mode set / rest row heights. Soft floors so rows stay visually
    // consistent across exercises — actual avatar alignment is now driven
    // by anchor preferences in the per-exercise overlay (no longer requires
    // these to match a parallel gutter VStack).
    let setRowHeight: CGFloat = 38
    let restRowHeight: CGFloat = 62
    // Width reserved on the leading edge of every exercise card's outer
    // HStack for the avatar gutter overlay.
    let gutterWidth: CGFloat = 52

    // Set rows read right to left: the checkbox sits at the card's trailing
    // edge, in reach of the thumb. The ellipsis, the checkboxes and the rest
    // dots share one centre line, `controlCentreInset` in from the card's
    // trailing content edge (the ellipsis's own centre: 25pt, 8pt in).
    let ellipsisSize: CGFloat = 25
    let controlCentreInset: CGFloat = 8 + 25 / 2
    /// Trailing padding that centres a `setButtonSize`-wide checkbox or rest
    /// connector on that line.
    var controlTrailingInset: CGFloat { controlCentreInset - setButtonSize / 2 }
    /// Gap between the set's text (or "Rest") and the first checkbox column.
    let setTextToControlGap: CGFloat = 19
    /// Gap between the friend's checkbox column and yours (joint mode).
    let peerToMyControlGap: CGFloat = 8
    /// Checkboxes and ellipses while a rest locks them (the list can still
    /// be scrolled to browse what's next).
    let lockedControlOpacity: Double = 0.35

    @State private var isWorkoutDone: Bool = false
    @State private var showCancelConfirmation: Bool = false
    @State private var showFinishConfirmation: Bool = false
    @State private var workoutActivity: Activity<WorkoutActivityAttributes>? = nil
    @State private var breakTimerEndDate: Date? = nil

    // NOTE: Stage 6 of the refactor sprint considered extracting myPosition /
    // restingForSet / recomputeMyPosition / rebroadcastJointStateForPeer /
    // handleSetTap into a `JointModeCoordinator: ObservableObject`. Declined
    // on risk/value grounds: the joint-mode state is tightly coupled to the
    // break-timer coordination logic that must stay here (scroll-view
    // shrink/grow, Live Activity, watch haptics). Moving @State to @Published
    // on a coordinator would also reopen the Stage 6d timing gotcha
    // (CLAUDE.md: "Avatar position must be @State, not derived") without a
    // clean fix. Decomposition made instead: anchor-preference types in
    // WorkoutAvatarGutter.swift + the nested set-tap closure hoisted into
    // handleSetTap / scheduleBreakTimerStart.
    //
    // Avatar position in joint mode. First-class @State, recomputed via
    // recomputeMyPosition() at three events (workout start, set-tap toggle,
    // break-timer dismiss). The recompute uses a single rule — "first
    // incomplete set, with a rest-row adjustment when a break timer is
    // active for the immediately-preceding set" — which handles natural
    // progression, out-of-order completion, and out-of-order un-completion
    // uniformly.
    @State private var myPosition: UserPosition = UserPosition(
        exerciseIndex: 0,
        setIndex: 0,
        isResting: false
    )
    // Tracks WHICH set started the currently-running break timer, so the
    // recompute can place the avatar on that set's rest row instead of on
    // the next incomplete set. Set synchronously on the tap that will start
    // a timer (pre-empting the asyncAfter race), cleared on dismiss/start.
    @State private var restingForSet: RestingSet? = nil
    @State private var showTimerSettings = false
    @State private var selectedBreakDuration: Int = GlobalSettings.shared.breakDuration
    @State private var showConfetti = false

    // Mid-workout chat. `isChatOpen` drives the Open/Minimize button
    // label + icon. `chatPanelHeight` animates the expansion (the panel
    // lives INSIDE the bottom toolbar's blur container so the toolbar
    // itself appears to grow upward); `chatPanelVisible` gates the
    // panel's content opacity; `chatPanelCornerRadius` animates the
    // top-edge rounding from 0 (collapsed) to 30 (expanded). All three
    // animate in parallel inside one withAnimation transaction.
    @State private var isChatOpen: Bool = false
    @State private var chatPanelHeight: CGFloat = 0
    @State private var chatPanelVisible: Bool = false
    @State private var chatPanelCornerRadius: CGFloat = 0
    // Counts peer messages received while the chat panel is minimized
    // mid-workout. Surfaced in the Open Chat button label and cleared
    // when the panel re-opens. Local @State (not on SessionClient) since
    // "is chat open" is a workout-view concern; PlanSuggestionView's chat
    // is always visible and doesn't need unread tracking.
    @State private var unreadChatCount: Int = 0
    /// Tracked manually so the chat container's bottom can sit exactly
    /// at the keyboard top (when shown) or just above the 3-button row
    /// (when hidden). SwiftUI's default keyboard avoidance positions
    /// the FOCUSED FIELD above the keyboard, which would leave the
    /// Minimize Chat button (positioned BELOW the input field in the
    /// layout) hidden by the keyboard. We disable the default via
    /// `.ignoresSafeArea(.keyboard)` and drive the position ourselves.
    @State private var keyboardHeight: CGFloat = 0
    // Mirrors `chatRowAdditionalHeight` in WorkoutBottomToolbarView.
    // Used to compute the expanded chat-panel height so its top edge
    // lands at the same vertical position as the first exercise row.
    private let chatRowExtraHeight: CGFloat = 50
    // Read off the layout so the chat panel's top edge can match the
    // first exercise row's top exactly (= safeAreaTop + the 118pt scroll
    // spacer). Updated via GeometryReader in the body.
    @State private var safeAreaTop: CGFloat = 0

    // Solo → joint share flow state. `inviteFriendSheetActive` presents
    // `WorkoutWithFriendView` so the user sees the feature explainer + Copy /
    // Share buttons before broadcasting. The profile-name prompt that gates
    // first-time collab users now lives inside `WorkoutWithFriendView` —
    // it's nested as a sheet over the explainer when the user taps Copy /
    // Share without a saved profile, so they see the feature first and
    // identify themselves second.
    @State private var inviteFriendSheetActive: Bool = false
    
    var body: some View {
        // A NavigationStack only so the toolbar below can live in the iPhone
        // Duo's side column; elsewhere both bars stay hidden and the custom
        // ones draw as before.
        NavigationStack {
            workoutRoot
                .toolbar { columnToolbar }
                .toolbarVisibility(showsSystemToolbar ? .automatic : .hidden, for: .navigationBar)
                .toolbarVisibility(showsSystemToolbar ? .automatic : .hidden, for: .bottomBar)
        }
        // The whole window: the measured size plus its safe-area insets (a
        // background that ignores the safe area still reports the inset size
        // to onGeometryChange).
        .onGeometryChange(for: CGSize.self) { proxy in
            let insets = proxy.safeAreaInsets
            return CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                          height: proxy.size.height + insets.top + insets.bottom)
        } action: { size in
            containerSize = size
        }
    }

    // MARK: Side-column toolbar (iPhone Duo)

    /// Plain title + symbol items only: anything else stays horizontal.
    /// Order follows Apple's column rules: End (or Skip Rest), then the
    /// prominent Done, then Invite at the top; Add and Edit at the bottom.
    /// In horizontal bars Add and Edit keep their words.
    /// Not during the 3-2-1 countdown: the workout's controls appear with
    /// the workout, as the custom bars always did.
    private var showsSystemToolbar: Bool { usesSystemToolbar && shouldShowWorkout }

    @ToolbarContentBuilder
    private var columnToolbar: some ToolbarContent {
        if showsSystemToolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    if timerEnabled {
                        dismissBreakTimerView()
                    } else {
                        showCancelConfirmation = true
                    }
                } label: {
                    Label(timerEnabled ? "Skip Rest" : "End Workout",
                          systemImage: timerEnabled ? "xmark" : "chevron.left")
                }
                .tint(settings.fgColor)
                // The rest of the screen is disabled while the finish
                // confetti plays; toolbar items sit outside that scope.
                .disabled(isWorkoutDone)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    showFinishConfirmation = true
                } label: {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.fgColor)
                .disabled(isWorkoutDone)
            }
            if sessionClient.sessionId == nil || sessionClient.peerExitInfo != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: handleShareTap) {
                        Label("Workout with a Friend", systemImage: "person.2.fill")
                    }
                    .tint(settings.fgColor)
                    .disabled(timerEnabled || isWorkoutDone)
                }
            }
            if barsAreVertical {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(action: presentAddExercise) {
                        Label("Add Exercise", systemImage: "plus")
                    }
                    .tint(settings.fgColor)
                    .disabled(timerEnabled || isWorkoutDone)
                    Button(action: presentReorderDelete) {
                        Label("Edit Exercises", systemImage: "arrow.up.arrow.down")
                    }
                    .tint(settings.fgColor)
                    .disabled(timerEnabled || isWorkoutDone)
                }
            } else {
                // Horizontal bars may hold custom labels; keep the words.
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(action: presentAddExercise) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                            Text("Add")
                        }
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(settings.fgColor)
                    }
                    .disabled(timerEnabled || isWorkoutDone)
                    .opacity(timerEnabled ? 0.35 : 1)
                    Button(action: presentReorderDelete) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.arrow.down.circle.fill")
                            Text("Edit")
                        }
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(settings.fgColor)
                    }
                    .disabled(timerEnabled || isWorkoutDone)
                    .opacity(timerEnabled ? 0.35 : 1)
                }
            }
        }
    }

    private func presentAddExercise() {
        exerciseViewModel.activeExercise = Exercise()
        exerciseViewModel.activeExerciseMode = .add
        focusNameFieldOnEdit = false
        exerciseEditorIsPresented = true
    }

    private func presentReorderDelete() {
        reorderDetent = planViewModel.activePlan.exercises.count > 4 ? .large : .medium
        reorderDeleteViewPresented = true
    }

    private var workoutRoot: some View {
        ZStack {
            // Workout In Progress Content
            if shouldShowWorkout{
                HStack(spacing: 0) {
                ZStack {
                    // EXERCISE LIST CONTAINER
                    VStack {
                        ScrollView {
                            
                            LazyVStack {
                                // Load-bearing for the chat-panel height endpoint:
                                // expanded panel top = safeAreaTop + 118 + first row top.
                                // Don't tune without re-checking chat-keyboard avoidance.
                                Spacer().frame(height: listTopSpacing)
                                
                                // EXERCISE LIST
                                ForEach(planViewModel.activePlan.exercises.indices, id: \.self) { exerciseIndex in

                                    HStack(alignment: .top, spacing: 0) {

                                        // AVATAR GUTTER (joint mode only) — empty placeholder that
                                        // reserves leading space for the overlay below to position
                                        // avatars into. Avatars themselves are drawn by the
                                        // overlayPreferenceValue(RowAnchorKey.self) attached to
                                        // this HStack, anchored to the actual rendered Y of each
                                        // row inside the card. No hardcoded offsets.
                                        if sessionClient.isPaired {
                                            Color.clear.frame(width: gutterWidth)
                                        }

                                    VStack {

                                        // EXERCISE NAME + LOG CHANGE BUTTON
                                        HStack {
                                            // EXERCISE NAME BUTTON — opens the
                                            // editor with the name field
                                            // pre-focused so the user drops
                                            // straight into renaming.
                                            Button(action: {
                                                openExerciseLogEditor(exerciseIndex: exerciseIndex, focusName: true)
                                            }) {
                                                Text(planViewModel.activePlan.exercises[exerciseIndex].name)
                                                    .fontWeight(.bold)
                                                    .foregroundColor(.white)
                                                    .font(.system(size: 30))
                                            }
                                            .buttonStyle(.plain)
                                            .allowsHitTesting(!isScrollViewDisabled)
                                            Spacer()

                                            // ELLIPSIS BUTTON — opens the
                                            // morphing options sheet (View
                                            // History / Log Change) for
                                            // this exercise.
                                            Button(action: {
                                                optionsSheetExerciseIndex = exerciseIndex
                                                // Seed editor's view-model state so the editor
                                                // stage finds the right data when it materialises.
                                                exerciseViewModel.activeExerciseMode = .log
                                                exerciseViewModel.activeExercise = planViewModel.activePlan.exercises[exerciseIndex]
                                                exerciseViewModel.activeExerciseIndex = exerciseIndex
                                                showOptionsSheet = true
                                            }) {
                                                Image(systemName: "ellipsis.circle.fill")
                                                    .resizable()
                                                    .frame(width: ellipsisSize, height: ellipsisSize)
                                                    .foregroundColor(settings.fgColor)
                                                    .padding(.top,5)
                                                    .padding(.trailing, controlCentreInset - ellipsisSize / 2)
                                                    .opacity(isScrollViewDisabled ? lockedControlOpacity : 1)
                                            }
                                            .disabled(isScrollViewDisabled)
                                            .accessibilityLabel("Options for \(planViewModel.activePlan.exercises[exerciseIndex].name)")

                                        }
                                        
                                        // EXERCISE SETS
                                        VStack(spacing: 0){
                                            ForEach(planViewModel.activePlan.exercises[exerciseIndex].sets.indices, id: \.self) { setIndex in
                                                HStack(spacing: 0) {
                                                    // SET ROW BUTTON — tapping the
                                                    // weight x reps + Set # chip
                                                    // area opens the editor. Its
                                                    // contents are right-justified
                                                    // against the checkboxes.
                                                    Button(action: {
                                                        openExerciseLogEditor(exerciseIndex: exerciseIndex, focusName: false)
                                                    }) {
                                                        SetView(
                                                            content: .individual(
                                                                set: planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex],
                                                                index: setIndex
                                                            ),
                                                            appearance: sessionClient.isPaired
                                                                ? .workoutActiveCollab(
                                                                    isCompleted: planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed
                                                                )
                                                                : .workoutActive(
                                                                    isCompleted: planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed
                                                                )
                                                        )
                                                    }
                                                    .buttonStyle(.plain)
                                                    .allowsHitTesting(!isScrollViewDisabled)

                                                    // PEER CHECKBOX (joint mode only) — grey circle
                                                    // filled with a grey checkmark when the peer
                                                    // has completed this set. Non-interactive —
                                                    // just a status mirror. It sits inside yours,
                                                    // which keeps the reachable edge.
                                                    if sessionClient.isPaired {
                                                        peerCompletionCircle(
                                                            exerciseIndex: exerciseIndex,
                                                            setIndex: setIndex
                                                        )
                                                        .padding(.leading, setTextToControlGap)
                                                    }

                                                    // SET BUTTON
                                                    // marks set.completed to TRUE OR FALSE.
                                                    // Its tap area runs from the gap before
                                                    // it to the card's content edge.
                                                    Button(action: {
                                                        if isScrollViewDisabled {
                                                            rejectLockedSetTap()
                                                        } else {
                                                            handleSetTap(exerciseIndex: exerciseIndex, setIndex: setIndex)
                                                        }
                                                    }) {
                                                        Group {
                                                            if planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed {
                                                                ZStack {
                                                                    Image(systemName: "checkmark")
                                                                        .resizable()
                                                                        .frame(width: 13, height: 11)
                                                                        .fontWeight(.bold)
                                                                        .foregroundColor(settings.fgColor)
                                                                        .padding(.top,1)
                                                                    Circle()
                                                                        .stroke(lineWidth: 2)
                                                                        .frame(width: setButtonSize, height: setButtonSize)
                                                                        .foregroundColor(settings.fgColor)
                                                                }
                                                                .opacity(0.5)
                                                            } else {
                                                                Circle()
                                                                    .stroke(lineWidth: 2)
                                                                    .frame(width: setButtonSize, height: setButtonSize)
                                                                    .foregroundColor(settings.fgColor)
                                                            }
                                                        }
                                                        .opacity(isScrollViewDisabled ? lockedControlOpacity : 1)
                                                        .padding(.leading, sessionClient.isPaired ? peerToMyControlGap : setTextToControlGap)
                                                        .padding(.trailing, controlTrailingInset)
                                                        .contentShape(Rectangle())
                                                    }
                                                    // Locked from a set's tap until its rest
                                                    // ends, even while the list is browsed:
                                                    // dimmed, and a tap shakes the timer
                                                    // (not .disabled, which would swallow it).
                                                    .accessibilityHint(isScrollViewDisabled ? "Locked until the rest ends" : "")
                                                    // The circle has no text of its own.
                                                    .accessibilityLabel(
                                                        setCircleAccessibilityLabel(exerciseIndex: exerciseIndex, setIndex: setIndex)
                                                    )
                                                }
                                                .frame(height: setRowHeight)
                                                .anchorPreference(
                                                    key: RowAnchorKey.self,
                                                    value: .bounds
                                                ) { [.setRow(setIndex): $0] }

                                                if setIndex < planViewModel.activePlan.exercises[exerciseIndex].sets.count - 1 {
                                                    restBreakRow(exerciseIndex: exerciseIndex, setIndex: setIndex)
                                                        .anchorPreference(
                                                            key: RowAnchorKey.self,
                                                            value: .bounds
                                                        ) { [.restRow(setIndex): $0] }
                                                }
                                            }
                                        }

                                    }
                                    .padding(17)
                                    .background(bgColor)
                                    .cornerRadius(settings.cornerRadiusLarge)
                                    }
                                    .overlayPreferenceValue(RowAnchorKey.self) { anchors in
                                        if sessionClient.isPaired {
                                            GeometryReader { proxy in
                                                let sets = planViewModel.activePlan.exercises[exerciseIndex].sets
                                                ForEach(sets.indices, id: \.self) { setIndex in
                                                    if let setAnchor = anchors[.setRow(setIndex)] {
                                                        let bounds = proxy[setAnchor]
                                                        avatarColumn(
                                                            for: UserPosition(
                                                                exerciseIndex: exerciseIndex,
                                                                setIndex: setIndex,
                                                                isResting: false
                                                            )
                                                        )
                                                        .position(x: gutterWidth / 2, y: bounds.midY)
                                                    }
                                                    if setIndex < sets.count - 1,
                                                       let restAnchor = anchors[.restRow(setIndex)] {
                                                        let bounds = proxy[restAnchor]
                                                        avatarColumn(
                                                            for: UserPosition(
                                                                exerciseIndex: exerciseIndex,
                                                                setIndex: setIndex,
                                                                isResting: true
                                                            )
                                                        )
                                                        .position(x: gutterWidth / 2, y: bounds.midY)
                                                    }
                                                }
                                            }
                                            .allowsHitTesting(false)
                                        }
                                    }
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 8)
    
                                Spacer().frame(height: sessionClient.isPaired ? 130 : 80)
                            }
                        }
                        // Regular width keeps the list in view beside (or under)
                        // the timer, to browse mid-rest like the collapsed
                        // panel: full strength, checkboxes locked.
                        .opacity(scrollViewVisible || isRegularWidth ? 1 : 0.5)
                        .disabled(isListScrollLocked)
                    }
                    // Regular width never shrinks the list for a rest; this
                    // also undoes a shrink carried over when the iPhone Duo
                    // is opened mid-rest.
                    .scaleEffect(isRegularWidth && isWorkoutOpacityFull ? 1 : scrollViewScaleEffect)
                    
                    // Top Toolbar
                    VStack(spacing:0) {
                        VStack(spacing:0) { //extra vstack required for blur effect

                            // Track the actual top safe-area inset so the
                            // back button / plan title clear the Dynamic
                            // Island OR notch OR status bar with a
                            // consistent 16pt gap. Hardcoded 75pt left a
                            // 55pt empty band above the back button on
                            // iPhone SE (no Dynamic Island, ~20pt status
                            // bar). Pro phones (~59pt safe-area top)
                            // resolve to 75pt — unchanged from before.
                            Spacer().frame(height: usesFloatingHeader ? 16 : safeAreaTop + 16)
                            
                            // Plan name + back button + %complete
                            VStack(spacing:0) {
                                HStack {
                                    // In the side column (iPhone Duo) End/Skip Rest and
                                    // Invite are toolbar items; the title centres alone.
                                    if !usesSystemToolbar {
                                    // On small screens, while the break timer is active the
                                    // back chevron swaps for an X that dismisses the timer
                                    // (the in-ring X is hidden in that mode — vertical room
                                    // doesn't allow it). Otherwise the standard chevron-left
                                    // shows the cancel-workout confirmation.
                                    if isSmallScreen && timerEnabled {
                                        Button(action: { dismissBreakTimerView() }) {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 20, weight: .bold))
                                                .foregroundColor(settings.fgColor)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .accessibilityLabel("Skip Rest")
                                        .padding(.leading, 5)
                                    } else {
                                        Button(action: { showCancelConfirmation = true }) {
                                            Image(systemName: "chevron.left")
                                                .font(.system(size: 20, weight: .bold))
                                                .foregroundColor(settings.fgColor)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .disabled(timerEnabled)
                                        .opacity(timerEnabled ? 0 : 1)
                                        .padding(.leading, 5)
                                    }
                                    }

                                    Spacer()
                                    Text("\(planViewModel.activePlan.name)")
                                        .font(.system(size: 30))
                                        .fontWeight(.bold)
                                        .foregroundColor(settings.fgColor)
                                    Spacer()

                                    if !usesSystemToolbar {
                                    // Share button — mid-workout invite. Visible when truly
                                    // solo (no session exists yet) OR when a friend has
                                    // cleanly exited mid-session (peerExitInfo set) — at
                                    // that point the user is effectively solo again and
                                    // may want to invite someone else. For other live-
                                    // session states (.connecting / .waitingForPeer /
                                    // .paired / .disconnected / .error) the
                                    // CollabStatusBanner's Re-invite path is the single
                                    // share affordance, avoiding two redundant buttons.
                                    //
                                    // On small screens, mid-rest, this slot holds the
                                    // collapse chevron instead (opposite the X): the
                                    // expanded panel has no room for it at the bottom.
                                    if collapseSitsInHeader && timerEnabled {
                                        Button(action: { setRestPanelCollapsed(true) }) {
                                            Image(systemName: "chevron.up")
                                                .font(.system(size: 20, weight: .bold))
                                                .foregroundColor(settings.fgColor)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .accessibilityLabel("Collapse Rest Timer")
                                        .padding(.trailing, 5)
                                    } else if sessionClient.sessionId == nil || sessionClient.peerExitInfo != nil {
                                        Button(action: handleShareTap) {
                                            Image(systemName: "person.2.fill")
                                                .font(.system(size: 20, weight: .semibold))
                                                .foregroundColor(settings.fgColor)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .disabled(timerEnabled)
                                        .opacity(timerEnabled ? 0 : 1)
                                        .padding(.trailing, 5)
                                    } else {
                                        // Invisible placeholder mirrors the back chevron's
                                        // 44pt footprint so the plan-name text stays centered.
                                        Color.clear
                                            .frame(width: 44, height: 44)
                                            .padding(.trailing, 5)
                                    }
                                    }
                                }
                                .padding(.bottom,1)

                                Text(formattedElapsedTime)
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .onReceive(stopwatchTimer) { _ in
                                        if shouldShowWorkout && !isWorkoutDone {
                                            elapsedSeconds = Int(Date().timeIntervalSince(startDate))
                                        }
                                    }

                                HStack(spacing:0) {
                                    Spacer()

                                    Text("\(percentCompleted)% Complete")
                                        .fontWeight(.bold)

                                    Spacer()
                                }
                                .padding(.bottom, 18)
                                .padding(.top,5)
                                .scaleEffect(popScaleEffect)
                            }
                            .frame(height: headerBlockHeight)
                            // Collapsed mid-rest, the small timer takes this
                            // place (overlay below); the block stays laid out
                            // so nothing moves when it comes back.
                            .opacity(showsCollapsedRest ? 0 : 1)
                            .allowsHitTesting(!showsCollapsedRest)
                            .accessibilityHidden(showsCollapsedRest)
                            
                            if usesRestBand {
                                restBand
                                    .frame(height: restBandHeight)
                            }
                            // The floating panel is sized to its contents
                            // exactly; the default minimum would push the
                            // title block up 4pt.
                            Spacer(minLength: usesFloatingHeader ? 0 : nil)
                            if timerEnabled && !isRegularWidth && !isRestPanelCollapsed {
                                breakTimer(
                                    axis: .vertical,
                                    ringDiameter: isSmallScreen ? 200 : min(containerSize.width * 0.60, 260),
                                    showsCancelButton: !isSmallScreen && !usesSystemToolbar,
                                    onToggleCollapsed: collapseSitsInHeader ? nil : { setRestPanelCollapsed(true) }
                                )
                            }
                        }
                        .frame(height: topToolBarHeight)
                        // Collapsed mid-rest: a small ring + Up Next in the
                        // title block's place, below the status bar on the
                        // full-width bar. Its leading edge lines up with the
                        // cards' content and its chevron with their ellipsis.
                        .overlay {
                            if showsCollapsedRest {
                                breakTimer(
                                    axis: .horizontal,
                                    ringDiameter: collapsedRingDiameter,
                                    // Skip sits here unless the side column has it
                                    // (with custom bars the header's own X is hidden).
                                    showsCancelButton: !usesSystemToolbar,
                                    isCollapsed: true,
                                    onToggleCollapsed: { setRestPanelCollapsed(false) }
                                )
                                .modifier(ShakeEffect(animatableData: usesFloatingHeader ? 0 : lockedTapShake))
                                .padding(.leading, cardContentInset)
                                .padding(.trailing, cardContentInset + controlCentreInset - collapseToggleSize / 2)
                                .padding(.top, usesFloatingHeader ? 0 : safeAreaTop)
                                .padding(.horizontal, usesFloatingHeader ? 0 : 15)
                            }
                        }
        //                .padding(.bottom, 15)
                        .background(BlurView(style: .systemChromeMaterial))
                        .cornerRadius(topToolBarCornerRadius)
                        .modifier(ShakeEffect(animatableData: usesFloatingHeader ? lockedTapShake : 0))
                        .padding(.horizontal, usesFloatingHeader ? 15 : 0)
                        .padding(.top, usesFloatingHeader ? floatingHeaderTop : 0)
                        // Cards scrolling up pass under the floating panel
                        // (same width); above it, hide them behind black.
                        .background(alignment: .top) {
                            if usesFloatingHeader {
                                Color.black.frame(height: floatingHeaderTop)
                            }
                        }
                        
                        Spacer()
                    }
                    .edgesIgnoringSafeArea(.top)
                    
                    // 3-button toolbar: anchored at the bottom of the
                    // screen via `.edgesIgnoringSafeArea(.bottom)` and
                    // OPTED OUT of keyboard avoidance via
                    // `.ignoresSafeArea(.keyboard)` so the keyboard
                    // covers it instead of pushing it up.
                    if !usesSystemToolbar {
                        WorkoutBottomToolbarView(
                            isDoneCheckMarkVisible: isDoneCheckMarkVisible,
                            timerEnabled: timerEnabled,
                            onAddTapped: presentAddExercise,
                            onDoneTapped: {
                                showFinishConfirmation = true
                            },
                            onEditTapped: presentReorderDelete
                        )
                        .edgesIgnoringSafeArea(.bottom)
                        .ignoresSafeArea(.keyboard)
                    }

                    // Chat container: rendered as a separate sibling so
                    // its position is decoupled from the 3-button row.
                    // We OPT OUT of SwiftUI's default keyboard avoidance
                    // and drive the bottom padding ourselves: when the
                    // keyboard is up, padding = keyboardHeight (so the
                    // container's bottom sits at the keyboard top); when
                    // hidden, padding = bottomToolbarHeight (sits just
                    // above the 3-button row). The Minimize Chat button
                    // is at the bottom edge of the container, so it
                    // ends up just above the keyboard / 3-button row in
                    // both states. Drawn AFTER the 3-button row in the
                    // ZStack so its blur covers any visual seam.
                    if sessionClient.isPaired {
                        VStack {
                            Spacer()
                            WorkoutChatToolbar(
                                isChatOpen: isChatOpen,
                                onChatToggleTapped: { toggleChatPanel() },
                                // Shrink the chat-bubbles area by the
                                // amount the keyboard pushes the
                                // container's bottom up. Keeps the
                                // container's TOP edge (avatar) fixed
                                // while the keyboard slides up — same
                                // pattern as the PlanSuggestionView
                                // chat. When keyboard hidden, this
                                // collapses to chatPanelHeight as-is.
                                chatPanelHeight: max(
                                    0,
                                    chatPanelHeight - max(0, keyboardHeight - bottomToolbarHeight)
                                ),
                                chatPanelVisible: chatPanelVisible,
                                chatPanelCornerRadius: chatPanelCornerRadius,
                                unreadCount: unreadChatCount
                            )
                            .padding(.bottom, keyboardHeight > 0 ? keyboardHeight : bottomToolbarHeight)
                        }
                        // Ignore the bottom safe area so .padding(.bottom, X)
                        // positions the chat container's bottom edge at
                        // exactly y = screenBottom - X (matching the
                        // 3-button row, which also ignores bottom safe
                        // area). Without this, the chat container's
                        // bottom lands `safeAreaBottom` (~34pt) above the
                        // 3-button row's top, creating a visible gap.
                        .ignoresSafeArea(edges: .bottom)
                        .ignoresSafeArea(.keyboard)
                    }
                }
                .frame(width: bookFold?.frame.minX)
                if let bookFold {
                    Color.clear
                        .frame(width: bookFold.frame.width)
                }
                if usesRestPane {
                    restPane
                        .frame(width: bookFold == nil ? restPaneWidth : nil)
                }
                }
                .readingFold(into: $fold)
                .readingFold(into: $hinge, includingInactive: true)
                .opacity(isWorkoutOpacityFull ? 1 : 0)
                .background(.black)
                .onAppear {
                    calcPercentCompleted()
                    startDate = Date()
                }
                // Recompute % whenever the workout's total set count
                // changes — covers in-workout exercise add/delete (via
                // the bottom-toolbar + button or ExerciseOptionsSheet
                // delete) AND set add/delete inside an existing
                // exercise's editor. Without this, completing a set is
                // the only trigger that refreshes the displayed %, so
                // adding a new exercise mid-workout left the percentage
                // stuck at its pre-add value until the next set tap.
                .onChange(of: totalSetCount) { _, _ in
                    calcPercentCompleted()
                    updateLiveActivity()
                }
            }
            
            if !shouldShowWorkout {
                StartingCountdownView(initialSeconds: 3) {
                    withAnimation(.easeInOut(duration: settings.animationStandard)) {
                        shouldShowWorkout = true
                        withAnimation(.easeInOut(duration: settings.animationSlow)) {
                            isWorkoutOpacityFull = true
                            scrollViewScaleEffect = 1.0
                        }
                    }
                    startLiveActivity()
                    healthManager.startWorkoutSession()
                    PhoneSessionManager.shared.sendWorkoutStarted()
                    restingForSet = nil
                    recomputeMyPosition()
                }
            }

            // Always-mounted ConfettiView with internal trigger via
            // `triggered`. Conditional `if showConfetti { ... }` mounting
            // caused iOS-18 specific lag in onAppear → startDate landing
            // near dismiss time → confetti barely playing before cut-off.
            // See ConfettiView.swift comment for the full story.
            ConfettiView(
                colors: [settings.fgColor, .white, .black],
                triggered: showConfetti
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            // Joint-mode connectivity banner. Sits above the main workout
            // chrome (top toolbar + scroll view). Appears only when state
            // is non-healthy; .padding(.top, 60) clears the status bar.
            CollabStatusBanner()
                .padding(.top, 60)
        }
        // Track the actual top safe-area inset so the header clears the
        // status bar and the chat panel's expanded top edge can match the
        // first exercise row's y position exactly (= safeAreaTop + 118pt
        // scroll spacer). Tracked, not read once on appear: on iPhone Duo the
        // window resizes in place when it opens or closes, and the inset
        // changes with it (and again when the system toolbar shows).
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.top
        } action: { top in
            safeAreaTop = top
        }
        .disabled(isWorkoutDone)
        .alert(
            sessionClient.sessionId != nil ? "Leave Session?" : "Cancel Workout?",
            isPresented: $showCancelConfirmation
        ) {
            Button("No", role: .cancel) { }
            Button("Yes", role: .destructive) {
                cancelWorkout()
            }
        }
        .alert(
            "Finish Workout?",
            isPresented: $showFinishConfirmation
        ) {
            Button("No", role: .cancel) { }
            Button("Yes") {
                // finishWorkout already plays confetti for 2s before
                // navigating away, so no extra delay needed here.
                finishWorkout()
            }
        }
        .sheet(isPresented: $showOptionsSheet) {
            if planViewModel.activePlan.exercises.indices.contains(optionsSheetExerciseIndex) {
                ExerciseOptionsSheet(
                    exercise: planViewModel.activePlan.exercises[optionsSheetExerciseIndex]
                )
                .environment(\.colorScheme, .dark)
            }
        }
        .sheet(isPresented: $showTimerSettings) {
            BreakDurationPickerView(
                selectedDuration: $selectedBreakDuration,
                onSave: {
                    GlobalSettings.shared.breakDuration = selectedBreakDuration
                }
            )
            .fixedSize(horizontal: false, vertical: true)
            .presentationDetents([.height(300)])
            .environment(\.colorScheme, .dark)
        }
        .sheet(isPresented: $inviteFriendSheetActive) {
            WorkoutWithFriendView(activeWorkoutPlan: planViewModel.activePlan)
                .environment(\.colorScheme, .dark)
        }
        // One editor sheet for every way in (Add, exercise name, set row).
        // It used to be attached once per exercise card plus once in the
        // bottom toolbar, all bound to the same flag; the toolbar's copy
        // also vanished with the bar in the iPhone Duo's side column.
        // Each sheet sits on its own background view: chained onto the
        // sheets above, they never presented (CLAUDE.md: two presentations
        // of the same flavor on one view conflict).
        .background(
            Color.clear
                .sheet(isPresented: $exerciseEditorIsPresented) {
                    ExerciseEditorView(focusNameOnAppear: focusNameFieldOnEdit)
                        .environment(\.colorScheme, .dark)
                }
        )
        .background(
            Color.clear
                .sheet(isPresented: $reorderDeleteViewPresented) {
                    ReorderDeleteView(mode: .exercise)
                        .presentationDetents([.medium, .large], selection: $reorderDetent)
                        .environment(\.colorScheme, .dark)
                }
        )
        .onAppear {
            // Broadcast my starting position so the peer's avatar column
            // shows me at the first incomplete set right away.
            if sessionClient.isPaired {
                sessionClient.sendPositionUpdate(myPosition)
            }
        }
        .onReceive(PhoneSessionManager.shared.$setCompletedFromWatch) { request in
            guard let request else { return }
            handleWatchSetCompletion(request)
            // Clear so a stale value doesn't fire again on a future
            // re-subscription (the @Published replays its current value to
            // new subscribers).
            PhoneSessionManager.shared.setCompletedFromWatch = nil
        }
        .onChange(of: myPosition) { _, new in
            if sessionClient.isPaired {
                sessionClient.sendPositionUpdate(new)
            }
        }
        .onChange(of: sessionClient.state) { _, new in
            // On every transition INTO .paired (initial pair, peer rejoined
            // after leaving, both phones recovering from a server restart),
            // re-broadcast my joint-mode state. The peer's SessionClient
            // cleared its peerPositions / peerCompletedSets / peerBreakTimer
            // dicts when it reconnected, and the server doesn't persist any
            // of it — so without this, the peer's view of me would stay
            // empty until I happen to do something.
            if case .paired = new {
                rebroadcastJointStateForPeer()
            }
        }
        .onChange(of: sessionClient.peerAway) { old, new in
            // The PEER backgrounded Forge (we got peerAway), then returned
            // (we got peerReturned). On iOS 18 their WS actually died and
            // they reconnected — at which point their SessionClient cleared
            // its joint-mode dicts. Their `state` stayed .paired throughout
            // (they were `.away`, not disconnected, on the server side),
            // so the .paired observer above doesn't fire on their side
            // and they have no idea our state needs replaying. Detect the
            // any-peer-was-away → no-peer-away transition here and re-
            // broadcast our state so the returning peer's gutter
            // repopulates without waiting for our next set tap.
            if !old.isEmpty && new.isEmpty {
                rebroadcastJointStateForPeer()
            }
        }
        .onChange(of: sessionClient.isPaired) { _, isPaired in
            // Peer left mid-workout: collapse the chat panel + reset its
            // state so the next pairing starts cleanly. The toolbar's
            // `showChatRow` already reactively hides the toggle row.
            if !isPaired && isChatOpen {
                chatPanelVisible = false
                chatPanelHeight = 0
                chatPanelCornerRadius = 0
                isChatOpen = false
            }
            if !isPaired {
                unreadChatCount = 0
            }
        }
        .onChange(of: sessionClient.chatEntries.count) { oldCount, newCount in
            // While the chat panel is minimized, surface peer messages
            // via an unread count in the Open Chat label + a single
            // light haptic per arrival batch. No-op when the panel is
            // open (user is reading them in real time) or when the
            // delta is our own send (`isMine`).
            guard !isChatOpen, newCount > oldCount else { return }
            let newPeerCount = sessionClient.chatEntries
                .suffix(newCount - oldCount)
                .filter { !$0.isMine }
                .count
            guard newPeerCount > 0 else { return }
            unreadChatCount += newPeerCount
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
        ) { notification in
            // Pull the keyboard's animation duration + curve from the
            // notification so our chat container's slide-up matches the
            // system keyboard's slide-up — they animate as one piece.
            guard
                let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            else { return }
            let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            withAnimation(.easeOut(duration: duration)) {
                keyboardHeight = frame.height
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
        ) { notification in
            let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            withAnimation(.easeOut(duration: duration)) {
                keyboardHeight = 0
            }
        }
    }

    private func setCircleAccessibilityLabel(exerciseIndex: Int, setIndex: Int) -> String {
        let exercise = planViewModel.activePlan.exercises[exerciseIndex]
        let done = exercise.sets[setIndex].completed
        return "\(done ? "Undo" : "Complete") Set \(setIndex + 1), \(exercise.name)"
    }

    // MARK: Rest timer placements (iPhone Duo)

    /// About 40% of the window: wide enough for the ring and Up Next, and
    /// the list keeps at least phone width.
    private var restPaneWidth: CGFloat {
        min(400, max(320, containerSize.width * 0.38))
    }

    private func breakTimer(axis: BreakTimerView.Axis,
                            ringDiameter: CGFloat,
                            showsCancelButton: Bool,
                            isCollapsed: Bool = false,
                            onToggleCollapsed: (() -> Void)? = nil) -> some View {
        let nextSet = findNextIncompleteSet()
        return BreakTimerView(
            durationSeconds: selectedBreakDuration,
            endDate: breakTimerEndDate ?? Date().addingTimeInterval(TimeInterval(selectedBreakDuration)),
            timerVisible: $timerVisible,
            nextExerciseName: nextSet?.exerciseName,
            nextSetDescription: nextSet?.setDescription,
            onExpired: {
                // do NOT cancel the pending notification on natural expiry —
                // it has either already fired or is about to, and cancelling
                // would race against system delivery.
                // do NOT notify the watch either — the watch fires its own
                // haptic at the same deadline; sending `timerDismissed` here
                // would cancel its expiry task before the haptic plays.
                dismissBreakTimerView(cancelPendingNotification: false,
                                      notifyWatch: false)
            },
            onCancelTapped: {
                dismissBreakTimerView()
            },
            ringDiameter: ringDiameter,
            showsCancelButton: showsCancelButton,
            axis: axis,
            centersVertically: usesRestPane,
            isCollapsed: isCollapsed,
            onToggleCollapsed: onToggleCollapsed
        )
    }

    /// The collapsed rest panel's ring.
    private let collapsedRingDiameter: CGFloat = 60
    /// Small screens with the custom header: the expanded panel is full to
    /// its bottom edge, so the collapse chevron goes up into the header
    /// opposite the X (which moved there for the same reason).
    private var collapseSitsInHeader: Bool { isSmallScreen && !usesSystemToolbar }
    /// The collapse / expand chevron's drawn circle (BreakTimerView).
    private let collapseToggleSize: CGFloat = 30
    /// An exercise card's padding: the collapsed timer's content lines up
    /// with the cards' content below it.
    private let cardContentInset: CGFloat = 17

    private var lockedTapShake: CGFloat { CGFloat(lockedSetTapCount) }

    /// A tap on a checkbox the rest has locked (the list is browsable
    /// mid-rest: collapsed panel, or the open Duo): shake the timer, buzz,
    /// and tell VoiceOver why nothing was ticked.
    private func rejectLockedSetTap() {
        withAnimation(.linear(duration: 0.4)) {
            lockedSetTapCount += 1
        }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        AccessibilityNotification.Announcement("Locked until the rest ends").post()
    }

    /// Shrinks the compact rest panel to header height so the list can be
    /// browsed mid-rest, or grows it back. The timer runs on either way.
    private func setRestPanelCollapsed(_ collapsed: Bool) {
        withAnimation(.easeInOut(duration: settings.animationStandard)) {
            isRestPanelCollapsed = collapsed
            scrollViewScaleEffect = collapsed ? 1.0 : 0.95
            scrollViewVisible = collapsed
        }
    }

    /// Regular width, wide: the timer while resting, Up Next otherwise, so
    /// the pane never appears or vanishes under the list.
    private var restPane: some View {
        ZStack {
            if timerEnabled {
                breakTimer(axis: .vertical,
                           ringDiameter: min(restPaneWidth * 0.68, 260),
                           showsCancelButton: !usesSystemToolbar)
                    .modifier(ShakeEffect(animatableData: lockedTapShake))
            } else {
                UpNextPanel(next: findNextIncompleteSet(),
                            percentCompleted: percentCompleted,
                            axis: .vertical)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            BlurView(style: .systemChromeMaterial)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 30))
                .ignoresSafeArea()
        )
    }

    /// Regular width, tall: the same two states as a band under the title.
    private var restBand: some View {
        ZStack {
            if timerEnabled {
                breakTimer(axis: .horizontal,
                           ringDiameter: min(240, restBandHeight - 48),
                           showsCancelButton: !usesSystemToolbar)
                    .modifier(ShakeEffect(animatableData: lockedTapShake))
            } else {
                UpNextPanel(next: findNextIncompleteSet(),
                            percentCompleted: percentCompleted,
                            axis: .horizontal)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Handles a tap on a set's completion circle. Extracted from the Button
    /// action closure in the view body — the flow is non-trivial:
    ///  1. Predict whether toggling this set to completed will start a break
    ///     timer, and pre-empt `restingForSet` BEFORE the plan mutation so
    ///     the recompute resolves the avatar to the rest row in one step
    ///     (no intermediate "next set" frame — Stage 6d gotcha).
    ///  2. Toggle the set inside a `withAnimation` and broadcast the change.
    ///  3. If the toggle just-completed an incomplete set AND the exercise
    ///     isn't already fully complete, schedule the break-timer start
    ///     animation (1s grace period → scroll view shrinks → timer fades in).
    ///  4. Recompute avatar position + percent + Live Activity at the end.
    /// Shared entry point for the three pathways into the editor sheet
    /// (exercise name button, set row button, ellipsis button). Always opens
    /// in `.log` mode against the tapped exercise. `focusName` is set true
    /// only by the name-text pathway so the keyboard comes up automatically.
    private func openExerciseLogEditor(exerciseIndex: Int, focusName: Bool) {
        // Mid-rest the list is for browsing only (it is hit-test-off then,
        // and this covers VoiceOver, which activates regardless).
        guard !isScrollViewDisabled else { return }
        exerciseViewModel.activeExerciseMode = .log
        exerciseViewModel.activeExercise = planViewModel.activePlan.exercises[exerciseIndex]
        exerciseViewModel.activeExerciseIndex = exerciseIndex
        focusNameFieldOnEdit = focusName
        exerciseEditorIsPresented = true
    }

    private func handleSetTap(exerciseIndex: Int, setIndex: Int) {
        let willComplete = !planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed
        if willComplete {
            var simulated = planViewModel.activePlan.exercises[exerciseIndex].sets
            simulated[setIndex].completed = true
            let willStartTimer = !simulated.allSatisfy(\.completed)
            if willStartTimer {
                restingForSet = RestingSet(exercise: exerciseIndex, set: setIndex)
            }
        }

        withAnimation(.easeOut(duration: settings.animationQuick)) {
            planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed.toggle()
            let isNowCompleted = planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed
            if sessionClient.isPaired {
                sessionClient.sendSetCompletion(
                    exerciseIndex: exerciseIndex,
                    setIndex: setIndex,
                    completed: isNowCompleted
                )
            }
            if isNowCompleted {
                popUp()
            } else {
                popDown()
            }

            if !planViewModel.activePlan.exercises[exerciseIndex].completed,
               isNowCompleted {
                scheduleBreakTimerStart(exerciseIndex: exerciseIndex, setIndex: setIndex)
            }

            feedbackGenerator.impactOccurred()
            calcPercentCompleted()
            updateLiveActivity()
            recomputeMyPosition()
        }
    }

    /// Looks up the per-gap break duration for the gap immediately AFTER the
    /// given set. Falls back to the global default for legacy exercises
    /// whose `breakDurations` is nil or whose array is mis-sized.
    private func breakDurationForGap(exerciseIndex: Int, setIndex: Int) -> Int {
        let fallback = GlobalSettings.shared.breakDuration
        guard planViewModel.activePlan.exercises.indices.contains(exerciseIndex) else {
            return fallback
        }
        let exercise = planViewModel.activePlan.exercises[exerciseIndex]
        guard let durations = exercise.breakDurations,
              durations.indices.contains(setIndex) else {
            return fallback
        }
        return durations[setIndex]
    }

    /// Schedules the break-timer start animation after a 1-second grace
    /// period — matches the pre-refactor timing exactly. The `guard
    /// !isWorkoutDone` checks prevent the animation from firing if the
    /// workout was cancelled / finished during the delay.
    private func scheduleBreakTimerStart(exerciseIndex: Int, setIndex: Int) {
        isScrollViewDisabled = true
        // Per-gap break duration (the timer between this set and the next).
        // Falls back to the global default for legacy exercises whose
        // `breakDurations` is nil. Programmatic assignment to
        // `selectedBreakDuration` is safe — there's no onChange that would
        // write back to GlobalSettings; the global default only updates from
        // explicit user actions (picker-sheet Save, editor break-timer
        // spinner taps).
        let perGapDuration = breakDurationForGap(exerciseIndex: exerciseIndex, setIndex: setIndex)
        selectedBreakDuration = perGapDuration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard !isWorkoutDone else { return }
            withAnimation(.easeInOut(duration: settings.animationStandard)) {
                // Regular width keeps the list beside the timer, unscaled.
                scrollViewScaleEffect = isRegularWidth ? 1.0 : 0.95
                scrollViewVisible = false
                isRestPanelExpanded = true
                isRestPanelCollapsed = false
                timerEnabled = true
                breakTimerEndDate = Date().addingTimeInterval(TimeInterval(perGapDuration))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard !isWorkoutDone else { return }
                    withAnimation(.easeInOut(duration: settings.animationStandard)) {
                        timerVisible = true
                    }
                }
            }
            // Scheduled here, once, not when BreakTimerView appears: the view
            // is rebuilt whenever the iPhone Duo opens or closes mid-rest.
            BreakTimerView.scheduleRestNotification(after: perGapDuration)
            updateLiveActivity()
            if let endDate = breakTimerEndDate {
                let nextSetForWatch = findNextIncompleteSet()
                PhoneSessionManager.shared.sendTimerStarted(
                    endDate: endDate,
                    duration: perGapDuration,
                    exerciseName: nextSetForWatch?.exerciseName,
                    setDescription: nextSetForWatch?.setDescription
                )
                if sessionClient.isPaired {
                    sessionClient.sendBreakTimerUpdate(
                        endDate: endDate,
                        exerciseIndex: exerciseIndex,
                        setIndex: setIndex
                    )
                }
            }
        }
    }

    /// Pushes my current avatar position, every completed set, and any
    /// active break timer to the peer. Called on every transition into
    /// .paired so a freshly-(re)paired peer's local view of me is
    /// fully populated without waiting for the next user action.
    private func rebroadcastJointStateForPeer() {
        guard sessionClient.isPaired else { return }

        sessionClient.sendPositionUpdate(myPosition)

        for (exerciseIndex, exercise) in planViewModel.activePlan.exercises.enumerated() {
            for (setIndex, set) in exercise.sets.enumerated() where set.completed {
                sessionClient.sendSetCompletion(
                    exerciseIndex: exerciseIndex,
                    setIndex: setIndex,
                    completed: true
                )
            }
        }

        if let endDate = breakTimerEndDate, timerEnabled {
            // Use myPosition's setIndex/exerciseIndex if currently resting;
            // fall back to (0, 0) which the receiver ignores when endDate
            // is non-nil only for placement, not for the dict key.
            let exIdx = myPosition.exerciseIndex
            let sIdx = myPosition.setIndex
            sessionClient.sendBreakTimerUpdate(
                endDate: endDate,
                exerciseIndex: exIdx,
                setIndex: sIdx
            )
        }
    }

    /// Entry point for the invite-friend button in the top toolbar.
    /// Always presents `WorkoutWithFriendView` as a sheet so the user sees
    /// the feature explainer first. The view itself owns the host-side
    /// session-creation work AND the first-time profile prompt — we just
    /// raise the curtain here.
    private func handleShareTap() {
        inviteFriendSheetActive = true
    }
}

// % Complete label + animation functions
extension WorkoutInProgressView {

    var formattedElapsedTime: String {
        let h = elapsedSeconds / 3600
        let m = (elapsedSeconds % 3600) / 60
        let s = elapsedSeconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    func cancelWorkout() {
        // stop timers
        dismissBreakTimerView()
        endLiveActivity()
        PhoneSessionManager.shared.sendWorkoutEnded()
        healthManager.endWorkoutSession()
        isWorkoutDone = true

        // Reset ready flag so the next workout-start round-trip works with a
        // single tap per phone. Without this, server-side isReady stays true,
        // one tap toggles to false, and re-entering requires two taps each.
        sessionClient.setReady(false)

        // Reset set completions (same as finishWorkout)
        for exerciseIndex in planViewModel.activePlan.exercises.indices {
            for setIndex in planViewModel.activePlan.exercises[exerciseIndex].sets.indices {
                planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed = false
            }
            planViewModel.activePlan.exercises[exerciseIndex].completed = false
        }

        // Save plan modifications (added/reordered/logged exercises)
        // but do NOT set lastCompleted and do NOT save a CompletedWorkout.
        if planViewModel.workoutPlans.indices.contains(planViewModel.activePlanIndex) {
            planViewModel.workoutPlans[planViewModel.activePlanIndex] = planViewModel.activePlan
        }
        planViewModel.savePlans()

        // In joint mode, fully end the collab session rather than dropping
        // the user back onto PlanSuggestionView — otherwise they could
        // suggest a new plan and re-trigger startWorkout, stomping a state
        // the partner is no longer expecting. The state observer on
        // CompletedWorkoutsView unwinds the NavigationStack to History
        // when state becomes .idle.
        let wasInSession = sessionClient.sessionId != nil
        dismiss()
        completedWorkoutsViewModel.isSelectPlanViewActive = false
        if wasInSession {
            // Flush `workoutCancelled` before closing the socket so the
            // peer surfaces a "Friend left session" banner instead of the
            // generic disconnect/Re-invite UI. Server also clears
            // `workoutInProgress` so a re-joiner doesn't get auto-routed
            // back into the now-orphaned workout.
            Task { await sessionClient.sendWorkoutCancelledAndDisconnect() }
        }
    }

    func finishWorkout() {
        // stop timers
        dismissBreakTimerView()
        endLiveActivity()
        PhoneSessionManager.shared.sendWorkoutEnded()
        isWorkoutDone = true

        // Reset ready flag (see cancelWorkout for rationale).
        sessionClient.setReady(false)

        // save completed workout to persistant storage
        let completedWorkout = CompletedWorkout(
            date: Date(),
            workout: planViewModel.activePlan,
            elapsedTime: Date().timeIntervalSince(startDate),
            completion: "\(percentCompleted)%"
        )
        completedWorkoutsViewModel.completedWorkouts.append(completedWorkout)
        completedWorkoutsViewModel.saveCompletedWorkouts()

        // Save to Apple Health — live session saves automatically via its builder;
        // fall back to manual save if no session was started (e.g. HealthKit denied).
        // When the live session finishes, patch calories into the just-saved workout.
        if healthManager.hasActiveSession {
            healthManager.endWorkoutSession { calories in
                Log.debug("[Forge] endWorkoutSession callback — calories: \(calories as Any)")
                if let lastIndex = completedWorkoutsViewModel.completedWorkouts.indices.last {
                    completedWorkoutsViewModel.completedWorkouts[lastIndex].caloriesBurned = calories
                    completedWorkoutsViewModel.saveCompletedWorkouts()
                }
            }
        } else {
            healthManager.saveWorkout(startDate: startDate, endDate: Date(), elapsedTime: Date().timeIntervalSince(startDate))
        }

        triggerHapticFeedback()
        withAnimation(.easeInOut(duration: settings.animationSlow)) {
            isDoneCheckMarkVisible = true
        }
        withAnimation(.easeInOut(duration: 2.0)) {
            scrollViewScaleEffect = 0.95
            isWorkoutOpacityFull = false
        }
        // Explicitly nil-animation for the confetti flag. Without this,
        // iOS 18 propagates the surrounding 2s easeInOut transaction
        // onto this bare state change, and the conditional view's
        // default .opacity insertion transition fades the confetti in
        // over 2s — peaking just as the dismiss timer fires (so the
        // confetti barely appears before it's cut off). iOS 26 changed
        // transaction propagation, hiding the bug. withAnimation(nil)
        // forces zero-duration insertion regardless of OS version.
        withAnimation(nil) {
            showConfetti = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            // Reset set completions and save plan AFTER the dismiss animation,
            // so the user never sees exercises visually unchecking.
            for exerciseIndex in planViewModel.activePlan.exercises.indices {
                for setIndex in planViewModel.activePlan.exercises[exerciseIndex].sets.indices {
                    planViewModel.activePlan.exercises[exerciseIndex].sets[setIndex].completed = false
                }
                planViewModel.activePlan.exercises[exerciseIndex].completed = false
            }

            planViewModel.activePlan.lastCompleted = Date()
            if planViewModel.workoutPlans.indices.contains(planViewModel.activePlanIndex) {
                planViewModel.workoutPlans[planViewModel.activePlanIndex] = planViewModel.activePlan
            }
            planViewModel.savePlans()

            // Joint-mode exit deferred until AFTER the 2s confetti / fade
            // animation. Firing this earlier flips sessionClient.state to
            // .idle, which triggers CompletedWorkoutsView's state observer
            // to unwind the collab nav stack — popping PlanSuggestionView
            // and tearing down the .fullScreenCover that hosts this view,
            // cutting the confetti short. The peer sees their "Friend
            // finished" banner ~2s later, which is fine: by that point
            // Phone 1 has actually finished.
            if sessionClient.sessionId != nil {
                Task { await sessionClient.sendWorkoutFinishedAndDisconnect() }
            }

            dismiss()
            // after dismissing this view, send user back to CompletedWorkoutsView
            completedWorkoutsViewModel.isSelectPlanViewActive = false
        }
    }

    /// Open/close animation for the mid-workout chat panel. All three
    /// animatable properties (height, content opacity, top-edge corner
    /// radius) run IN PARALLEL inside one withAnimation transaction.
    /// Custom timing curve: very steep initial slope (high peak velocity)
    /// trailing into a long flat tail (gentle settle), at a slightly
    /// extended duration.
    /// The panel is rendered inside `WorkoutBottomToolbarView`'s blur
    /// container, so animating the height grows the whole toolbar upward
    /// as one piece.
    func toggleChatPanel() {
        let opening = !isChatOpen
        // When closing, dismiss the keyboard if it's up so it slides
        // down in sync with the chat-container collapse instead of
        // floating mid-screen until the user taps elsewhere.
        if !opening {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
            )
        } else {
            unreadChatCount = 0
        }
        // Target: chat panel top edge lands at the same vertical
        // position as the first exercise row, so the gap between the
        // chat panel and the top toolbar matches the gap between the
        // first exercise row and the top toolbar. The first exercise's
        // top is at `safeAreaTop + 118` (118pt scroll spacer below the
        // safe area inset that ScrollView automatically inserts).
        let firstExerciseTop = safeAreaTop + 118 + restBandHeight
        let target = opening
            ? max(200, screenHeight - firstExerciseTop - bottomToolbarHeight - chatRowExtraHeight)
            : 0
        withAnimation(.timingCurve(0.05, 0.85, 0.2, 1.0, duration: 0.35)) {
            chatPanelHeight = target
            chatPanelVisible = opening
            chatPanelCornerRadius = opening ? 30 : 0
            isChatOpen = opening
        }
    }

    func dismissBreakTimerView(cancelPendingNotification: Bool = true,
                               notifyWatch: Bool = true) {
        Log.debug("[Forge] dismissBreakTimerView called (cancelPendingNotification: \(cancelPendingNotification), notifyWatch: \(notifyWatch))")

        // Remove scheduled notification only when the user explicitly dismisses the
        // timer (X button or Done). On natural expiry, the notification has either
        // already fired or is suppressed by AppDelegate's willPresent handler, so
        // cancellation is unnecessary and would race against system delivery.
        if cancelPendingNotification {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [BreakTimerView.notificationIdentifier])
        }

        withAnimation(.easeInOut(duration: settings.animationStandard)) {
            timerVisible = false
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation(.easeInOut(duration: settings.animationStandard)) {
                isScrollViewDisabled = false
                scrollViewVisible = true
                if !isWorkoutDone {
                    scrollViewScaleEffect = 1.0
                }
                timerEnabled = false       // removes BreakTimerView from view tree → its onDisappear cancels its timer subscription
                breakTimerEndDate = nil
                isRestPanelExpanded = false
                isRestPanelCollapsed = false   // every rest starts expanded
                // Clear the rest-adjustment hint and let recompute resolve
                // the avatar back to the first incomplete set.
                restingForSet = nil
                recomputeMyPosition()
            }
            updateLiveActivity()
            // Skip on natural expiry: the watch fires its own haptic at the
            // same deadline via its local Task.sleep, and `timerDismissed`
            // would cancel that task before the haptic plays.
            if notifyWatch {
                PhoneSessionManager.shared.sendTimerDismissed()
            }
            if sessionClient.isPaired {
                // Indices are ignored by the receiver when endDate is nil —
                // they just clear the peer's entry from peerBreakTimer.
                sessionClient.sendBreakTimerUpdate(
                    endDate: nil,
                    exerciseIndex: 0,
                    setIndex: 0
                )
            }
        }
    }

    func triggerHapticFeedback() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    
    /// Sum of set counts across every exercise in the active plan.
    /// Watched by `.onChange` so the percent display refreshes on any
    /// total-changing edit (add/remove exercise, add/remove set within
    /// an exercise) — not just on set-completion taps.
    private var totalSetCount: Int {
        planViewModel.activePlan.exercises.reduce(0) { $0 + $1.sets.count }
    }

    private func calcPercentCompleted() {
        var totalSets = 0
        var completedSets = 0
        for exercise in planViewModel.activePlan.exercises {
            for set in exercise.sets {
                totalSets += 1
                if set.completed {
                    completedSets += 1
                }
            }
        }
        
        if !(totalSets == 0 ){
            let  workoutCompletion = (Float(completedSets) / Float(totalSets))
            let workoutCompletionInt = Int(workoutCompletion*100)
            self.percentCompleted = workoutCompletionInt
        }  else  {
            self.percentCompleted = 0
        }
    }

    private func popUp() {
        withAnimation(.easeInOut(duration: popAnimationSpeed)) {
            popScaleEffect = popUpScaleSize
        }
        
        withAnimation(Animation.easeInOut(duration: popAnimationSpeed).delay(popAnimationDelay)) {
            popScaleEffect = 1.0
        }
    }
    
    private func popDown() {
        withAnimation(.easeInOut(duration: popAnimationSpeed)) {
            popScaleEffect = popDownScaleSize
        }

        withAnimation(Animation.easeInOut(duration: popAnimationSpeed).delay(popAnimationDelay)) {
            popScaleEffect = 1.0
        }
    }

    // MARK: - Live Activity

    private func findNextIncompleteSet() -> (exerciseName: String, setDescription: String)? {
        for exercise in planViewModel.activePlan.exercises {
            for (index, set) in exercise.sets.enumerated() {
                if !set.completed {
                    let setLabel = "Set \(index + 1)"
                    let weightString = WeightUnit.formatWeight(lbs: Double(set.weight), in: settings.weightUnit)
                    let detail = set.tillFailure
                        ? "Until Failure"
                        : "\(weightString) x \(set.reps) rep\(set.reps == 1 ? "" : "s")"
                    return (exercise.name, "\(setLabel)  →  \(detail)")
                }
            }
        }
        return nil
    }

    /// Returns the indices + display strings for the first incomplete set, or
    /// nil if every set is complete. Shares `findNextIncompleteSet`'s
    /// formatting so the watch's "next set" string matches the Live Activity
    /// and break-timer-start strings exactly.
    private func findNextIncompleteSetWithIndices()
        -> (exerciseIndex: Int, setIndex: Int, exerciseName: String, setDescription: String)? {
        for (exIdx, exercise) in planViewModel.activePlan.exercises.enumerated() {
            for (sIdx, set) in exercise.sets.enumerated() {
                if !set.completed {
                    let setLabel = "Set \(sIdx + 1)"
                    let weightString = WeightUnit.formatWeight(lbs: Double(set.weight), in: settings.weightUnit)
                    let detail = set.tillFailure
                        ? "Until Failure"
                        : "\(weightString) x \(set.reps) rep\(set.reps == 1 ? "" : "s")"
                    return (exIdx, sIdx, exercise.name, "\(setLabel)  →  \(detail)")
                }
            }
        }
        return nil
    }

    /// Pushes the user's next-set descriptor to the watch so the watch can
    /// render the idle "next set + Complete" view between break timers.
    /// Suppressed during the 3s starting countdown — the watch stays on the
    /// dumbbell idle until the workout truly begins.
    private func pushNextSetInfoToWatch() {
        guard shouldShowWorkout else { return }

        if let next = findNextIncompleteSetWithIndices() {
            PhoneSessionManager.shared.sendNextSetInfo(
                exerciseIndex: next.exerciseIndex,
                setIndex: next.setIndex,
                exerciseName: next.exerciseName,
                setDescription: next.setDescription,
                isAwaitingFinish: false
            )
        } else {
            // Every set is complete — watch shows "Finish on iPhone".
            PhoneSessionManager.shared.sendNextSetInfo(
                exerciseIndex: 0,
                setIndex: 0,
                exerciseName: "",
                setDescription: "",
                isAwaitingFinish: true
            )
        }
    }

    /// Validates a watch-originated Complete tap against current workout
    /// state, then routes a valid tap through the existing `handleSetTap`
    /// path so strikethrough animation, break-timer scheduling, peer
    /// broadcast, Live Activity, and the next watch push all fire normally.
    /// Stale taps (e.g. user already tapped on the phone, or the indices
    /// don't match the current next-set) are dropped, with a corrective
    /// `nextSetInfo` re-pushed so the watch self-corrects within a frame.
    private func handleWatchSetCompletion(_ request: SetCompletionRequest) {
        // Defense in depth: phone push is already gated on shouldShowWorkout,
        // but a queued transferUserInfo could arrive during the countdown.
        guard shouldShowWorkout else { return }

        let plan = planViewModel.activePlan
        let exIdx = request.exerciseIndex
        let sIdx = request.setIndex

        guard plan.exercises.indices.contains(exIdx),
              plan.exercises[exIdx].sets.indices.contains(sIdx) else {
            pushNextSetInfoToWatch()
            return
        }

        guard !plan.exercises[exIdx].sets[sIdx].completed else {
            pushNextSetInfoToWatch()
            return
        }

        guard let next = findNextIncompleteSetWithIndices(),
              next.exerciseIndex == exIdx,
              next.setIndex == sIdx else {
            pushNextSetInfoToWatch()
            return
        }

        handleSetTap(exerciseIndex: exIdx, setIndex: sIdx)
    }

    private func buildContentState() -> WorkoutActivityAttributes.ContentState {
        let nextSet = findNextIncompleteSet()
        return WorkoutActivityAttributes.ContentState(
            percentCompleted: percentCompleted,
            isResting: timerEnabled,
            restEndDate: timerEnabled ? breakTimerEndDate : nil,
            nextExerciseName: nextSet?.exerciseName,
            nextSetDescription: nextSet?.setDescription
        )
    }

    func startLiveActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = WorkoutActivityAttributes(planName: planViewModel.activePlan.name)
        let state = buildContentState()
        do {
            workoutActivity = try Activity.request(
                attributes: attributes,
                content: .init(state: state, staleDate: nil),
                pushType: nil
            )
        } catch {
            Log.debug("[Forge] Failed to start Live Activity: \(error)")
        }
    }

    func updateLiveActivity() {
        guard let workoutActivity else { return }
        let state = buildContentState()
        Task {
            await workoutActivity.update(.init(state: state, staleDate: nil))
        }
    }

    func endLiveActivity() {
        guard let workoutActivity else { return }
        let state = buildContentState()
        Task {
            await workoutActivity.end(.init(state: state, staleDate: nil), dismissalPolicy: .immediate)
        }
        self.workoutActivity = nil
    }

    // MARK: - Joint workout (Stage 6a + 6b)

    // myPosition is an @State property declared at the top of the struct
    // and assigned by recomputeMyPosition() below.

    /// Single source of truth for avatar position. Applies the unified rule:
    /// position is the first incomplete set, with a rest-row adjustment if
    /// a break timer is active for the set immediately preceding it. Out-
    /// of-order completion / un-completion fall out naturally — there's no
    /// special branching for "natural" vs "skipped" taps.
    private func recomputeMyPosition() {
        // Every recompute also re-pushes the watch's idle "next set" info so
        // the watch always mirrors the phone's view of the upcoming set.
        // Suppressed by `pushNextSetInfoToWatch` itself during the 3s
        // starting countdown.
        defer { pushNextSetInfoToWatch() }

        let plan = planViewModel.activePlan
        guard !plan.exercises.isEmpty else {
            myPosition = UserPosition(exerciseIndex: 0, setIndex: 0, isResting: false)
            return
        }

        // Find the first incomplete set across all exercises. Zero-set
        // exercises naturally skip because firstIndex on an empty array
        // returns nil — so a corrupt plan can't jam the avatar on a row
        // that doesn't exist.
        var firstIncomplete: (ex: Int, set: Int)? = nil
        for (exIdx, ex) in plan.exercises.enumerated() {
            if let sIdx = ex.sets.firstIndex(where: { !$0.completed }) {
                firstIncomplete = (exIdx, sIdx)
                break
            }
        }

        guard let next = firstIncomplete else {
            // Workout fully complete — park at the final set of the last
            // non-empty exercise. A zero-set trailing exercise would otherwise
            // produce an invalid position (setIndex = 0 with no set there).
            if let lastEx = plan.exercises.indices.reversed().first(where: {
                !plan.exercises[$0].sets.isEmpty
            }) {
                let lastSet = plan.exercises[lastEx].sets.count - 1
                myPosition = UserPosition(exerciseIndex: lastEx, setIndex: lastSet, isResting: false)
            } else {
                myPosition = UserPosition(exerciseIndex: 0, setIndex: 0, isResting: false)
            }
            return
        }

        // Rest adjustment: if the active break timer is for the set right
        // before first-incomplete (in the same exercise), the avatar belongs
        // on that rest row, not on the upcoming set.
        if let resting = restingForSet,
           resting.exercise == next.ex,
           resting.set == next.set - 1 {
            myPosition = UserPosition(
                exerciseIndex: resting.exercise,
                setIndex: resting.set,
                isResting: true
            )
            return
        }

        myPosition = UserPosition(exerciseIndex: next.ex, setIndex: next.set, isResting: false)
    }

    /// Renders the leftmost avatar column for a given row (either a set row
    /// or a rest-break row). Shows any participants whose current position
    /// matches, each with a right-arrow affordance. Fixed-width frame so
    /// rows stay aligned whether or not an avatar lives here this frame.
    @ViewBuilder
    private func avatarColumn(for position: UserPosition) -> some View {
        let showMe = myPosition == position
        let peerIdsHere = sessionClient.peerPositions
            .filter { $0.value == position }
            .map { $0.key }
        let totalHere = (showMe ? 1 : 0) + peerIdsHere.count
        let anyoneHere = totalHere > 0
        // Single avatar sits a bit larger; when two stack, shrink them back
        // to the compact size so the overlap still reads cleanly.
        let avatarDiameter: CGFloat = totalHere >= 2 ? 22 : 28

        HStack(spacing: 0) {
            // Cluster zone — fixed width matching the widest possible cluster
            // (two overlapped 22pt avatars = 34pt). Cluster is right-aligned
            // inside the zone so its right edge stays at a constant x position
            // regardless of how many avatars are present. Peers render first
            // (leftmost, behind); user renders last (on top, to the right).
            HStack {
                Spacer(minLength: 0)
                HStack(spacing: -10) {
                    ForEach(peerIdsHere, id: \.self) { peerId in
                        let profile = sessionClient.peerProfiles[peerId]
                        let isAway = sessionClient.peerAway[peerId] != nil
                        avatar(
                            data: profile?.photoData,
                            fallbackInitial: initial(from: profile?.name ?? "?"),
                            diameter: avatarDiameter,
                            borderColor: .black,
                            borderWidth: 2
                        )
                        // Gutter avatars are small (22-28pt) — the moon
                        // badge from `awayDimmedAvatar` would be too
                        // cramped here, and these sit alongside a
                        // black-bordered cluster, so opacity-only is
                        // the cleaner read. The chat header carries
                        // the canonical badge.
                        .opacity(isAway ? 0.45 : 1.0)
                        .animation(.easeInOut(duration: 0.25), value: isAway)
                    }
                    if showMe {
                        avatar(
                            data: sessionClient.myProfile?.photoData,
                            fallbackInitial: initial(from: sessionClient.myProfile?.name ?? "?"),
                            diameter: avatarDiameter,
                            borderColor: .black,
                            borderWidth: 2
                        )
                    }
                }
            }
            .frame(width: 34)

            // Triangle — always rendered (opacity 0 when nobody's here) so the
            // gutter's intrinsic width stays constant across every row. The
            // symmetric 4pt horizontal paddings make the avatar↔triangle gap
            // and the triangle↔card gap identical.
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.gray)
                .opacity(anyoneHere ? 1 : 0)
                .padding(.leading, 4)
                .padding(.trailing, 4)
        }
    }

    /// The horizontal rest-break row that sits between set rows (within an
    /// exercise) and at the bottom of every exercise card except the last
    /// (between exercises). "Rest (Xs)" label + peer / user connector
    /// columns, right-justified like the set rows. Wrapped in a Button so tapping anywhere on the row opens
    /// the break-duration picker — replaces the timer icon that used to
    /// live in the top toolbar.
    @ViewBuilder
    private func restBreakRow(exerciseIndex: Int, setIndex: Int) -> some View {
        let displayDuration = breakDurationForGap(exerciseIndex: exerciseIndex, setIndex: setIndex)
        Button(action: {
            // Browsing mid-rest: the list's rows are read-only.
            guard !isScrollViewDisabled else { return }
            showTimerSettings = true
        }) {
            // Mirrors the set row: label right-justified, then the
            // connector(s) under the checkbox column(s).
            HStack(spacing: 0) {
                Spacer()
                Text("Rest ( \(displayDuration)s )")
                    .font(.system(size: 14))
                    .fontWeight(.bold)
                    .foregroundColor(darkGray)
                    .padding(.vertical, 15)
                if sessionClient.isPaired {
                    restConnectorColumn()
                        .padding(.leading, setTextToControlGap)
                }
                restConnectorColumn()
                    .padding(.leading, sessionClient.isPaired ? peerToMyControlGap : setTextToControlGap)
                    .padding(.trailing, controlTrailingInset)
            }
            .frame(height: restRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isScrollViewDisabled)
    }

    /// The line-dot-line connector rendered between successive set rows as a
    /// visual marker for the rest break. Extracted into a helper because
    /// joint mode needs one under the peer column and one under the user
    /// column (before Stage 6a there was only one, aligned to the single
    /// set-button column).
    private func restConnectorColumn() -> some View {
        VStack(spacing: 0) {
            Rectangle().frame(width: 1, height: 12).foregroundColor(darkGray)
            Circle().frame(width: 6, height: 6).foregroundColor(darkGray).padding(.vertical, 8)
            Rectangle().frame(width: 1, height: 12).foregroundColor(darkGray)
        }
        .frame(width: setButtonSize)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func peerCompletionCircle(exerciseIndex: Int, setIndex: Int) -> some View {
        let completed = sessionClient.peerCompletedSets.contains(
            PeerSetKey(exerciseIndex: exerciseIndex, setIndex: setIndex)
        )
        if completed {
            ZStack {
                Image(systemName: "checkmark")
                    .resizable()
                    .frame(width: 13, height: 11)
                    .fontWeight(.bold)
                    .foregroundColor(Color.gray)
                    .padding(.top, 1)
                Circle()
                    .stroke(lineWidth: 2)
                    .frame(width: setButtonSize, height: setButtonSize)
                    .foregroundColor(Color.gray)
            }
            .opacity(0.5)
        } else {
            Circle()
                .stroke(lineWidth: 2)
                .frame(width: setButtonSize, height: setButtonSize)
                .foregroundColor(Color.gray)
        }
    }

}

struct BreakDurationPickerView: View {
    @Binding var selectedDuration: Int
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editingDuration: Int = 0

    @EnvironmentObject var settings: GlobalSettings
    private let buttonCircleBgColor = GlobalSettings.shared.buttonCircleBgColor
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .light)
    private let step = 5
    private let minDuration = 5
    private let maxDuration = 300
    private var durationRange: [Int] { Array(stride(from: maxDuration, through: minDuration, by: -step)) }

    var body: some View {
        VStack {
            // Top toolbar: X button, title, checkmark button
            HStack {
                Button(action: { dismiss() }) {
                    ZStack {
                        Circle()
                            .frame(width: 28, height: 28)
                            .foregroundColor(buttonCircleBgColor)
                        Image(systemName: "xmark")
                            .resizable()
                            .frame(width: 11, height: 11)
                            .fontWeight(.bold)
                            .foregroundColor(.gray)
                    }
                }
                .padding(.leading, 20)

                Spacer()

                Text("Break Timer")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(settings.fgColor)

                Spacer()

                Button(action: {
                    selectedDuration = editingDuration
                    onSave()
                    dismiss()
                }) {
                    ZStack {
                        Circle()
                            .frame(width: 28, height: 28)
                            .foregroundColor(buttonCircleBgColor)
                        Image(systemName: "checkmark")
                            .resizable()
                            .frame(width: 15, height: 13)
                            .fontWeight(.bold)
                            .foregroundColor(settings.fgColor)
                    }
                }
                .padding(.trailing, 20)
            }
            .padding(.top, 25)

            Picker(selection: $editingDuration, label: Text("Duration")) {
                ForEach(durationRange, id: \.self) { value in
                    Text("\(value)s")
                        .foregroundColor(settings.fgColor)
                        .tag(value)
                }
            }
            .pickerStyle(WheelPickerStyle())
            .frame(maxHeight: 150)

            HStack {
                Button(action: {
                    if editingDuration > minDuration {
                        editingDuration -= step
                        feedbackGenerator.impactOccurred()
                    }
                }) {
                    Image(systemName: "minus")
                        .foregroundColor(.black)
                        .font(.system(size: 15))
                        .bold()
                        .padding(5)
                }

                Rectangle().frame(width: 1, height: 18).foregroundColor(.black).opacity(0.3)

                Button(action: {
                    if editingDuration < maxDuration {
                        editingDuration += step
                        feedbackGenerator.impactOccurred()
                    }
                }) {
                    Image(systemName: "plus")
                        .foregroundColor(.black)
                        .font(.system(size: 15))
                        .bold()
                        .padding(5)
                }
            }
            .frame(width: 85, height: 30)
            .background(settings.fgColor)
            .cornerRadius(settings.cornerRadiusSmall)
            .padding(.bottom, 20)
        }
        .onAppear {
            editingDuration = selectedDuration
        }
    }
}

// MARK: - Previews
//
// Caveats: WorkoutInProgressView shows a 3-second `StartingCountdownView`
// on first appear before the workout body renders, so plan to wait those
// 3s after the Canvas spins up. ActivityKit / HealthKit / WatchConnectivity
// calls fail silently in Canvas (they're network-style side effects, not
// layout drivers). The avatar gutter geometry is anchor-driven, so it
// resolves on the first real layout pass.

#Preview("Solo mode") {
    WorkoutInProgressView()
        .environmentObject(PlanViewModel(mockPlans: mockWorkoutPlans))
        .environmentObject(ExerciseViewModel())
        .environmentObject(CompletedWorkoutsViewModel(mockCompletedWorkouts: mockCompletedWorkouts))
        .environmentObject(WorkoutHealthManager())
        .environmentObject(SessionClient())   // .idle — no joint-mode chrome
        .environmentObject(GlobalSettings.shared)
        .preferredColorScheme(.dark)
}

#Preview("Joint mode") {
    WorkoutInProgressView()
        .environmentObject(PlanViewModel(mockPlans: mockWorkoutPlans))
        .environmentObject(ExerciseViewModel())
        .environmentObject(CompletedWorkoutsViewModel(mockCompletedWorkouts: mockCompletedWorkouts))
        .environmentObject(WorkoutHealthManager())
        .environmentObject(MockSessionClient.midWorkout())
        .environmentObject(GlobalSettings.shared)
        .preferredColorScheme(.dark)
}
