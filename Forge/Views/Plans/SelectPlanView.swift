import SwiftUI

struct SelectPlanView: View {

    //-/////////////////////////////////////////////////
    @EnvironmentObject var planViewModel: PlanViewModel
    //-/////////////////////////////////////////////////
    @EnvironmentObject var completedWorkoutsViewModel: CompletedWorkoutsViewModel
    //-////////////////////////////////////////////////


    @State private var planEditorIsPresented = false
    @State private var workoutInProgressViewPresented = false
    @State private var editMode: EditMode = .inactive
    @State private var planToDeleteIndex: Int? = nil
    @State private var showDeleteConfirmation = false

    /// Photos.app-style multi-select for batch sharing. Mutually exclusive
    /// with `editMode` (entering one exits the other). Tapping the
    /// top-right toolbar button toggles select mode; tapping a row in
    /// select mode flips its membership in `selectedPlanIds`. The bottom
    /// toolbar swaps to a single ShareLink "Share (N)" while active.
    @State private var isShareSelectMode: Bool = false
    @State private var selectedPlanIds: Swift.Set<UUID> = []

    /// Plan IDs whose row has played the on-appear stagger (mirrors
    /// `CompletedWorkoutsView`'s cascade pattern). Rows render at
    /// opacity 0 + .offset(y: 24) — sliding up from below — until the
    /// id lands here.
    @State private var appearedPlanIds: Swift.Set<UUID> = []
    /// In-flight cascade so a re-entry (rapid back-and-forth between
    /// SelectPlanView and a presented cover) can cancel before
    /// starting a fresh run.
    @State private var planRowCascadeTask: Task<Void, Never>?
    /// Set true when the cascade loop completes. Any plan added AFTER
    /// the cascade finishes (e.g. saved from PlanEditor while we
    /// already finished animating) renders at final state via the
    /// `isAppeared` short-circuit. Reset to false on every new
    /// cascade.
    @State private var planRowCascadeFinished = false

    @EnvironmentObject var settings: GlobalSettings
    let bgColor = GlobalSettings.shared.bgColor // background colour
    let bottomToolbarHeight = GlobalSettings.shared.bottomToolbarHeight // Bottom Toolbar Height

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical

    /// Regular width (the iPhone Duo's inner display): plan cards in two
    /// columns. Two is an even count, so a book fold falls between them.
    /// Order mode keeps the list, which is what can reorder.
    private var showsGrid: Bool {
        horizontalSizeClass == .regular && editMode != .active
    }

    var body: some View {
        ZStack {
            Group {
                if showsGrid {
                    planGrid
                } else {
                    planList
                }
            }
            .alert("Delete Plan?", isPresented: $showDeleteConfirmation) {
                Button("Cancel", role: .cancel) { planToDeleteIndex = nil }
                Button("Delete", role: .destructive) {
                    if let index = planToDeleteIndex {
                        planViewModel.deletePlan(at: IndexSet(integer: index))
                    }
                    planToDeleteIndex = nil
                }
            }
            .fullScreenCover(isPresented: $workoutInProgressViewPresented) {
                WorkoutInProgressView()
                    .environment(\.colorScheme, .dark)
            }

            // In the iPhone Duo's side column these buttons are toolbar
            // items instead (see `toolbar` below); a custom bar would stay
            // stuck at the bottom beside the column.
            if !barsAreVertical {
                VStack {
                    Spacer()
                    customBottomBar
                }
            }
        }
        // .fullScreenCover(isPresented:) for the plan editor stays on
        // the ZStack so it works regardless of which bottom-toolbar
        // variant is currently rendering.
        .fullScreenCover(isPresented: $planEditorIsPresented) {
            PlanEditorView()
                .environment(\.colorScheme, .dark)
        }
        .background(.black)
        .navigationBarTitle(Text("Select Plan"))
        .navigationBarTitleTextColor(settings.fgColor)
        .toolbar {
            if barsAreVertical {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { toggleShareSelectMode() }) {
                        Label(isShareSelectMode ? "Cancel Sharing" : "Select Plans to Share",
                              systemImage: isShareSelectMode ? "xmark" : "square.and.arrow.up")
                    }
                    .tint(settings.fgColor)
                }
                if isShareSelectMode {
                    ToolbarItem(placement: .bottomBar) {
                        ShareLink(
                            item: selectedPlanBatch,
                            preview: SharePreview(
                                "\(selectedPlanIds.count) Workout Plan\(selectedPlanIds.count == 1 ? "" : "s")",
                                image: WorkoutPlan.sharePreviewImage
                            )
                        ) {
                            Label("Share \(selectedPlanIds.count) Plan\(selectedPlanIds.count == 1 ? "" : "s")",
                                  systemImage: "square.and.arrow.up")
                        }
                        .badge(selectedPlanIds.count)
                        .tint(settings.fgColor)
                        .disabled(selectedPlanIds.isEmpty)
                    }
                } else {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button(action: startNewPlan) {
                            Label("New Plan", systemImage: "plus")
                        }
                        .tint(settings.fgColor)
                        Button(action: toggleOrderMode) {
                            Label(editMode == .active ? "Done Ordering" : "Order Plans",
                                  systemImage: editMode == .active ? "checkmark" : "arrow.up.arrow.down")
                        }
                        .tint(settings.fgColor)
                    }
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { toggleShareSelectMode() }) {
                        if isShareSelectMode {
                            Text("Cancel")
                                .foregroundColor(settings.fgColor)
                                .fontWeight(.semibold)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                                .foregroundColor(settings.fgColor)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea(.all, edges: .bottom)
        .onAppear {
            triggerPlanRowCascade()
        }
        // `.onAppear` only fires on initial push; .fullScreenCover
        // dismissals don't unmount this view. Watch the cover flags
        // so the cascade replays whenever the user lands back here
        // from PlanEditor or WorkoutInProgressView.
        .onChange(of: anyChildCoverActive) { wasActive, isActive in
            if wasActive && !isActive {
                triggerPlanRowCascade()
            }
        }
    }

    // MARK: - Layouts

    private var planList: some View {
        List {
            ForEach(planViewModel.workoutPlans) { plan in
              if let index = planViewModel.workoutPlans.firstIndex(where: { $0.id == plan.id }) {
                let isAppeared = planRowCascadeFinished || appearedPlanIds.contains(plan.id)
                planCard(plan, index: index)
                .opacity(isAppeared ? 1 : 0)
                .offset(y: isAppeared ? 0 : 24)
                .contentShape(Rectangle())
                .onTapGesture {
                    if isShareSelectMode {
                        toggleSelection(plan.id)
                    } else {
                        startWorkout(at: index)
                    }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    if !isShareSelectMode {
                        ShareLink(
                            item: plan,
                            preview: SharePreview(
                                plan.name.isEmpty ? "Workout Plan" : plan.name,
                                image: WorkoutPlan.sharePreviewImage
                            )
                        ) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .tint(.blue)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !isShareSelectMode {
                        Button {
                            planToDeleteIndex = index
                            showDeleteConfirmation = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 13, leading: 20, bottom: 13, trailing: 20))
              }
            }
            .onMove(perform: isShareSelectMode ? nil : planViewModel.movePlan)

            // Bottom spacing to clear the toolbar
            Color.clear
                .frame(height: bottomClearance)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
    }

    /// Two columns of the same cards. A grid has no swipe actions, so Share,
    /// Edit and Delete are also in each card's context menu (long press).
    private var planGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)],
                spacing: 24
            ) {
                ForEach(planViewModel.workoutPlans) { plan in
                    if let index = planViewModel.workoutPlans.firstIndex(where: { $0.id == plan.id }) {
                        let isAppeared = planRowCascadeFinished || appearedPlanIds.contains(plan.id)
                        planCard(plan, index: index)
                            .opacity(isAppeared ? 1 : 0)
                            .offset(y: isAppeared ? 0 : 24)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if isShareSelectMode {
                                    toggleSelection(plan.id)
                                } else {
                                    startWorkout(at: index)
                                }
                            }
                            .contextMenu {
                                if !isShareSelectMode {
                                    ShareLink(
                                        item: plan,
                                        preview: SharePreview(
                                            plan.name.isEmpty ? "Workout Plan" : plan.name,
                                            image: WorkoutPlan.sharePreviewImage
                                        )
                                    ) {
                                        Label("Share", systemImage: "square.and.arrow.up")
                                    }
                                    Button {
                                        startEditingPlan(at: index)
                                    } label: {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        planToDeleteIndex = index
                                        showDeleteConfirmation = true
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
            }
            .padding(24)

            Color.clear
                .frame(height: bottomClearance)
        }
        .scrollContentBackground(.hidden)
    }

    /// Room below the last plan for whichever bar is at the bottom.
    private var bottomClearance: CGFloat {
        barsAreVertical ? 24 : 120
    }

    /// One plan's card, shared by the list and the grid.
    private func planCard(_ plan: WorkoutPlan, index: Int) -> some View {
        HStack(spacing:0){
            // Leading checkmark indicator. Always in the
            // layout — frame width / padding / opacity all
            // animate together (driven by the withAnimation
            // in toggleShareSelectMode), so the checkmark
            // fades in while the row content smoothly
            // shrinks to make room.
            Image(systemName: selectedPlanIds.contains(plan.id)
                ? "checkmark.circle.fill"
                : "circle")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: isShareSelectMode ? 22 : 0, height: 22)
                .foregroundColor(selectedPlanIds.contains(plan.id)
                    ? settings.fgColor
                    : Color.gray.opacity(0.5))
                .opacity(isShareSelectMode ? 1 : 0)
                .padding(.trailing, isShareSelectMode ? 12 : 0)
                .clipped()
            VStack {
                VStack {
                    HStack {
                        Text(plan.name)
                            .fontWeight(.bold)
                            .font(.system(size: 30))
                            .foregroundColor(settings.fgColor)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer()
                        HStack {
                            Text("START")
                                .font(.system(size: 12))
                                .foregroundColor(.black)
                                .fontWeight(.bold)
                        }
                        .padding(9)
                        .background(settings.fgColor)
                        .cornerRadius(settings.cornerRadiusSmall)
                        .shadow(
                            color: settings.fgColor.opacity(0.4), // color + transparency
                            radius: 15,                  // blur
                            x: 0,                        // horizontal offset
                            y: 0                         // vertical offset
                        )
                    }
                    .padding(.top,5)

                    if let lastComleted = plan.lastCompleted {
                        HStack {
                            Text("Last Completed: ")
                                .foregroundColor(Color.gray.opacity(0.5))
                                .fontWeight(.bold)
                            Text(completedWorkoutsViewModel.numberOfDaysString(from: lastComleted))
                                .foregroundColor(.white)
                                .fontWeight(.bold)
                            Spacer()
                        }
                        .padding(.top, 1)
                        .padding(.bottom, 13)
                    }
                }


                Divider()

                HStack {
                    // NUMBER OF EXERCISES
                    Image(systemName: "dumbbell.fill")
                        .resizable()
                        .frame(width: 18, height: 13)
                        .foregroundColor(.gray)
                        .opacity(0.4)
                        .padding(.vertical, 15)
                    Text(String(plan.exercises.count) + (plan.exercises.count == 1 ? " Exercise" : " Exercises"))
                        .foregroundColor(Color.gray.opacity(0.5))
                        .fontWeight(.bold)
                    // DURATION OF WORKOUT
                    Image(systemName: "clock.fill")
                        .resizable()
                        .frame(width: 13, height: 13)
                        .foregroundColor(Color.gray.opacity(0.5))
                        .padding(.leading, 10)
                    Text(String(planViewModel.calculateWorkoutDuration(for: plan)) + " min")
                        .foregroundColor(Color.gray.opacity(0.5))
                        .fontWeight(.bold)
                        .padding(.leading, -3)
                    Spacer()
                    // EDIT BUTTON //////////////////
                    Button( action: {
                        startEditingPlan(at: index)
                    }) {
                        Image(systemName: "pencil.circle.fill")
                            .resizable()
                            .frame(width: 15, height: 15)
                            .foregroundColor(Color.gray.opacity(0.5))
                            .padding(.trailing, 2)
                            .padding(.vertical, 15)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit \(plan.name)")
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 20)
            .padding(.top, 5)
            .padding(.bottom, -9)
        }
        .padding(.vertical)
        .padding(.leading)
        .background(bgColor)
        .cornerRadius(15)
    }

    // MARK: - Bottom bar (custom; horizontal bars only)

    private var selectedPlanBatch: WorkoutPlanBatch {
        WorkoutPlanBatch(
            plans: planViewModel.workoutPlans.filter {
                selectedPlanIds.contains($0.id)
            }
        )
    }

    private var customBottomBar: some View {
        // Bottom toolbar — swaps content based on mode
        HStack {
            Spacer()

            if isShareSelectMode {
                // SHARE (N) BUTTON — bundled batch ShareLink
                ShareLink(
                    item: selectedPlanBatch,
                    preview: SharePreview(
                        "\(selectedPlanIds.count) Workout Plan\(selectedPlanIds.count == 1 ? "" : "s")",
                        image: WorkoutPlan.sharePreviewImage
                    )
                ) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                            .resizable()
                            .frame(width: 16, height: 18)
                            .padding(.trailing, 3)
                        Text("Share (\(selectedPlanIds.count))")
                            .font(.system(size: 20))
                    }
                    .fontWeight(.bold)
                    .foregroundColor(selectedPlanIds.isEmpty
                        ? Color.gray.opacity(0.5)
                        : settings.fgColor)
                }
                .disabled(selectedPlanIds.isEmpty)
            } else {
                // NEW BUTTON
                Button(action: startNewPlan) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .resizable()
                            .frame(width: 16, height: 16)
                            .padding(.trailing, 3)
                        Text("New")
                            .font(.system(size: 20))
                    }
                    .fontWeight(.bold)
                    .foregroundColor(settings.fgColor)
                }

                Spacer()

                // REORDER BUTTON
                Button(action: toggleOrderMode) {
                    HStack {
                        Image(systemName: editMode == .active
                            ? "checkmark.circle.fill"
                            : "arrow.up.arrow.down.circle.fill")
                            .resizable()
                            .frame(width: 16, height: 16)
                            .padding(.trailing, 3)
                        Text(editMode == .active ? "Done" : "Order")
                            .font(.system(size: 20))
                    }
                    .fontWeight(.bold)
                    .foregroundColor(settings.fgColor)
                }
            }

            Spacer()
        }
        .frame(height: bottomToolbarHeight)
        .padding(.bottom, 10)
        .background(BlurView(style: .systemChromeMaterial))
    }

    /// Rolled-up presentation flag — true while any fullScreenCover
    /// launched from this view is on screen. Watched by `.onChange`
    /// to detect "user just returned to SelectPlanView."
    private var anyChildCoverActive: Bool {
        planEditorIsPresented || workoutInProgressViewPresented
    }

    /// Replays the staggered fade + slide-up-from-below cascade across
    /// every visible plan row. Same timing as `WorkoutWithFriendView`'s
    /// cascade (80ms initial settle, 0.7s easeOut per row, 80ms inter-
    /// row delay). The loop re-reads `workoutPlans` each iteration so
    /// a plan saved from PlanEditor mid-cascade still gets picked up
    /// and animated. `planRowCascadeFinished` covers the post-cascade
    /// case so late additions render visible instead of stuck blank.
    private func triggerPlanRowCascade() {
        planRowCascadeTask?.cancel()
        appearedPlanIds = []
        planRowCascadeFinished = false
        planRowCascadeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            while !Task.isCancelled {
                let allIdsTopFirst = planViewModel.workoutPlans.map(\.id)
                guard let nextId = allIdsTopFirst.first(where: {
                    !appearedPlanIds.contains($0)
                }) else { break }
                withAnimation(.easeOut(duration: 0.7)) {
                    _ = appearedPlanIds.insert(nextId)
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
            planRowCascadeFinished = true
        }
    }
}

private extension SelectPlanView {
    func startWorkout(at index: Int) {
        guard planViewModel.workoutPlans.indices.contains(index) else { return }
        planViewModel.activePlan = planViewModel.workoutPlans[index]
        planViewModel.activePlanIndex = index
        workoutInProgressViewPresented = true
    }

    func startNewPlan() {
        // set activePlan to a new plan
        planViewModel.activePlan = WorkoutPlan()
        planViewModel.activePlanMode = .add
        planEditorIsPresented = true
    }

    func toggleOrderMode() {
        withAnimation {
            editMode = editMode == .active ? .inactive : .active
        }
    }

    func startEditingPlan(at index: Int) {
        guard planViewModel.workoutPlans.indices.contains(index) else { return }
        planViewModel.activePlan = planViewModel.workoutPlans[index]
        planViewModel.activePlanMode = .edit
        planViewModel.activePlanIndex = index
        planEditorIsPresented = true
    }

    /// Enter / exit share-select mode. Mutually exclusive with reorder
    /// edit mode — entering one clears the other so the bottom toolbar
    /// and gestures aren't fighting over the same row interactions.
    func toggleShareSelectMode() {
        // 0.35s reads as deliberate for a layout-shifting toggle —
        // animationQuick (0.2) feels abrupt when the row content has
        // to shrink AND the checkmarks have to fade in simultaneously.
        withAnimation(.easeInOut(duration: 0.35)) {
            if isShareSelectMode {
                isShareSelectMode = false
                selectedPlanIds.removeAll()
            } else {
                isShareSelectMode = true
                editMode = .inactive
            }
        }
    }

    func toggleSelection(_ planId: UUID) {
        if selectedPlanIds.contains(planId) {
            selectedPlanIds.remove(planId)
        } else {
            selectedPlanIds.insert(planId)
        }
    }
}

struct SelectPlanView_Previews: PreviewProvider {
    static var previews: some View {
        SelectPlanView()
            .environmentObject(ExerciseViewModel())
            .environmentObject(PlanViewModel(mockPlans: mockWorkoutPlans))
            .environmentObject(CompletedWorkoutsViewModel(mockCompletedWorkouts: mockCompletedWorkouts))
            .environmentObject(GlobalSettings.shared)
            .preferredColorScheme(.dark)
    }
}
