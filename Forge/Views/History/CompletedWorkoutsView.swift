import SwiftUI

struct CompletedWorkoutsView: View {
    
    //-//////////////////////////////////////////
    @EnvironmentObject var completedWorkoutsViewModel: CompletedWorkoutsViewModel
    //-//////////////////////////////////////////
    @EnvironmentObject var planViewModel: PlanViewModel

    @State private var historyViewIsPresented = false
    @State private var settingsViewIsPresented = false
    @State private var weightTrackingActive = false
    @State private var progressPhotosActive = false
    @State private var mealPlansActive = false

    @StateObject private var sessionClient = SessionClient()
    @State private var workoutWithFriendActive = false
    @State private var joinerConnectingActive = false

    /// Tracks which row indices have run their on-appear stagger
    /// (mirrors `WorkoutWithFriendView`'s cascade). Rows render at
    /// opacity 0 + .offset(x: 24) until their index lands here.
    /// Re-driven from `.onAppear` so the cascade replays every time
    /// the user navigates back (back from SelectPlanView, dismiss
    /// from WorkoutInProgressView's flow, etc.).
    @State private var appearedRowIndices: Swift.Set<Int> = []
    /// Holds the in-flight cascade so a re-entry (rapid nav-back during
    /// the previous cascade) can cancel before starting fresh.
    @State private var rowCascadeTask: Task<Void, Never>?
    /// Set true when the cascade loop completes. Any row whose index
    /// arrives AFTER the cascade has finished (e.g. a workout completion
    /// whose @Published append lands after the navigation pop has
    /// already triggered .onAppear) renders at final state instead of
    /// getting stuck invisible. Reset to false at the start of every
    /// new cascade so the next nav-back re-animates everything.
    @State private var rowCascadeFinished = false

    @EnvironmentObject var settings: GlobalSettings

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical

    /// Regular width (the iPhone Duo's inner display): the selected past
    /// workout shows beside the list instead of in a sheet.
    @State private var selectedWorkoutId: UUID?
    /// The fold while the iPhone Duo is partly open (nil when flat/closed).
    @State private var fold: FoldDivision?

    private var showsDetailBeside: Bool { horizontalSizeClass == .regular }

    let bgColor = GlobalSettings.shared.bgColor // background colour
    
    var body: some View {
        NavigationStack {
            homeContent
            .sheet(isPresented: $historyViewIsPresented) {
                HistoryView()
                    .presentationDragIndicator(.hidden)
                    .forgeHorizontalBarsOnly()
                    .environment(\.colorScheme, .dark)
            }
            .navigationBarTitle(Text("History"))
            .navigationBarTitleTextColor(settings.fgColor)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        workoutWithFriendActive = true
                    } label: {
                        Label("Workout with a Friend", systemImage: "person.2.fill")
                            .foregroundColor(settings.fgColor)
                    }
                    // In the side column iOS redraws the Label from its title
                    // and symbol, dropping foregroundColor; tint survives.
                    .tint(settings.fgColor)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            weightTrackingActive = true
                        } label: {
                            Label("Body Weight", systemImage: "scalemass")
                        }
                        Button {
                            progressPhotosActive = true
                        } label: {
                            Label("Progress Photos", systemImage: "photo.on.rectangle.angled")
                        }
                        Button {
                            mealPlansActive = true
                        } label: {
                            Label("Meal Plans", systemImage: "fork.knife")
                        }
                        Divider()
                        Button {
                            settingsViewIsPresented = true
                        } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                    } label: {
                        // Not the ellipsis: iOS 27 keeps that symbol for the
                        // system's own overflow menu (it appears in the
                        // iPhone Duo's side column when items run out).
                        Label("Menu", systemImage: "line.3.horizontal")
                            .foregroundColor(settings.fgColor)
                    }
                    .tint(settings.fgColor)
                }
                if barsAreVertical {
                    // In the side column an item must be a plain
                    // title + symbol; a custom label stays horizontal.
                    ToolbarItem(placement: .bottomBar) {
                        Button {
                            completedWorkoutsViewModel.isSelectPlanViewActive = true
                        } label: {
                            Label("Start Workout", systemImage: "figure.run")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.fgColor)
                    }
                } else {
                    ToolbarItemGroup(placement: .bottomBar){
                        Button {
                            completedWorkoutsViewModel.isSelectPlanViewActive = true
                        } label: {
                            HStack {
                                Image(systemName: "figure.run")
                                    .resizable()
                                    .frame(width: 15, height: 20)
                                    .padding(.trailing, 3)
                                Text("Start Workout")
                            }
                        }
                        .padding(5)
                        .padding(.horizontal, 10)
                        .font(.headline)
                        .fontWeight(.bold)
                        .foregroundColor(settings.fgColor)
                    }
                }
            }
            .navigationDestination(isPresented: $completedWorkoutsViewModel.isSelectPlanViewActive) {
                SelectPlanView()
            }
            .navigationDestination(isPresented: $settingsViewIsPresented) {
                SettingsView()
            }
            .navigationDestination(isPresented: $weightTrackingActive) {
                WeightHistoryView()
                    .navigationTitle("Weight Tracking")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(isPresented: $progressPhotosActive) {
                ProgressPhotosView()
                    .navigationTitle("Progress Photos")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(isPresented: $mealPlansActive) {
                MealPlansView()
                    .navigationTitle("Meal Plans")
                    .navigationBarTitleDisplayMode(.large)
            }
            .navigationDestination(isPresented: $workoutWithFriendActive) {
                WorkoutWithFriendView()
                    .environmentObject(sessionClient)
                    .environmentObject(settings)
            }
            .navigationDestination(isPresented: $joinerConnectingActive) {
                ConnectingView()
                    .environmentObject(sessionClient)
                    .environmentObject(settings)
            }
        }
        // Inject sessionClient at the NavigationStack root so every nav
        // destination AND every modal presented from within those
        // destinations (e.g. SelectPlanView's .fullScreenCover into
        // WorkoutInProgressView) inherits it. Without this, solo workouts
        // crash because WorkoutInProgressView reads @EnvironmentObject
        // sessionClient and SwiftUI doesn't auto-propagate @StateObject
        // across .fullScreenCover boundaries.
        .environmentObject(sessionClient)
        .background(.black)
        .accentColor(settings.fgColor)
        // Phase C: surface auto-imported plan name set by
        // PlanSuggestionView's no-match / save-and-use-friends paths.
        // Capsule overlay matches CollabStatusBanner's idiom — sits at
        // the top, ~4s auto-dismiss, no user interaction.
        .overlay(alignment: .top) {
            if let name = planViewModel.lastAutoImportedPlanName {
                Text("Saved \"\(name)\" to your plans")
                    .font(.callout.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule().fill(settings.darkGray)
                    )
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else if let count = planViewModel.lastBatchImportCount {
                Text("\(count) plan\(count == 1 ? "" : "s") imported successfully")
                    .font(.callout.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule().fill(settings.darkGray)
                    )
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: planViewModel.lastAutoImportedPlanName) { _, newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                withAnimation(.easeOut(duration: settings.animationStandard)) {
                    planViewModel.lastAutoImportedPlanName = nil
                }
            }
        }
        .onChange(of: planViewModel.lastBatchImportCount) { _, newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                withAnimation(.easeOut(duration: settings.animationStandard)) {
                    planViewModel.lastBatchImportCount = nil
                }
            }
        }
        .onAppear{
            completedWorkoutsViewModel.isSelectPlanViewActive = false
            triggerRowCascade()
        }
        // `.onAppear` on a NavigationStack root only reliably fires on
        // initial mount — it does NOT fire on subsequent nav-pops back
        // into this view. Watch the navigation/sheet flags instead so
        // the cascade replays whenever a destination/modal dismisses
        // and the user lands back on the History list.
        .onChange(of: anyDestinationOrModalActive) { wasActive, isActive in
            if wasActive && !isActive {
                triggerRowCascade()
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            switch newPhase {
            case .active:
                if oldPhase != .active {
                    sessionClient.reconnect()
                    // After reconnect, the rebind path on the server
                    // implicitly broadcasts peerReturned. This call is
                    // a defensive fallback for the rare case where the
                    // WS survived backgrounding (no reconnect rebind) —
                    // server's markReturned is a no-op if we're already
                    // .connected, so it's safe to fire either way.
                    sessionClient.sendReturningToForeground()
                }
            case .background:
                // Tell the server we're backgrounding BEFORE iOS kills
                // the WS (~5s of background runtime available). The
                // awaited send guarantees the frame leaves the device
                // before the OS suspends us. Without this, every brief
                // app-switch surfaces a "Friend disconnected" banner
                // on the other phone.
                Task { await sessionClient.sendGoingBackgroundAndAwait() }
            case .inactive:
                // Transient (control center, multitasking switcher) —
                // WS usually survives, don't trigger the away path.
                break
            @unknown default:
                break
            }
        }
        .onChange(of: sessionClient.state) { _, newState in
            if newState == .idle {
                workoutWithFriendActive = false
                joinerConnectingActive = false
            }
        }
    }

    // MARK: - Layout

    /// Compact width: the list alone (a row opens the past workout in a
    /// sheet). Regular width: the list beside the selected workout.
    @ViewBuilder
    private var homeContent: some View {
        if showsDetailBeside {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    if let fold, fold.isVertical {
                        // Held like a book: one column each side of the fold.
                        historyList
                            .frame(width: fold.frame.minX)
                        Color.clear
                            .frame(width: fold.frame.width)
                    } else {
                        historyList
                            .frame(width: listColumnWidth(forTotal: proxy.size.width))
                        Rectangle()
                            .fill(Color(white: 0.11))
                            .frame(width: 1)
                            .ignoresSafeArea(edges: .bottom)
                    }
                    detailColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .readingFold(into: $fold)
            }
            .onAppear { selectNewestIfNeeded() }
            .onChange(of: completedWorkoutsViewModel.completedWorkouts.map(\.id)) { oldIds, newIds in
                // A workout just finished (or was imported): show it.
                if newIds.count > oldIds.count, let newest = completedWorkoutsViewModel.completedWorkouts.last {
                    selectedWorkoutId = newest.id
                }
                selectNewestIfNeeded()
            }
        } else {
            historyList
        }
    }

    /// Wide enough for a row's stats line, never wider than it needs; the
    /// detail keeps the rest (at least phone width in both orientations of
    /// the Duo's inner display).
    private func listColumnWidth(forTotal width: CGFloat) -> CGFloat {
        min(360, max(300, width * 0.42))
    }

    @ViewBuilder
    private var detailColumn: some View {
        if selectedWorkout != nil {
            HistoryView(isEmbedded: true)
                // A new identity per workout resets its tab to Most Recent.
                .id(selectedWorkoutId)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 34))
                    .foregroundColor(Color(.systemGray))
                Text("Finished workouts appear here.")
                    .font(.headline)
                    .foregroundColor(Color(.systemGray))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
        }
    }

    private var selectedWorkout: CompletedWorkout? {
        guard let id = selectedWorkoutId else { return nil }
        return completedWorkoutsViewModel.completedWorkouts.first { $0.id == id }
    }

    /// Keeps a valid selection while the detail shows beside the list:
    /// the newest workout when nothing (or a deleted one) is selected.
    private func selectNewestIfNeeded() {
        if let workout = selectedWorkout {
            completedWorkoutsViewModel.activePlan = workout
            return
        }
        guard let newest = completedWorkoutsViewModel.completedWorkouts.last else {
            selectedWorkoutId = nil
            return
        }
        selectedWorkoutId = newest.id
        completedWorkoutsViewModel.activePlan = newest
    }

    private func isSelectedRow(_ workout: CompletedWorkout) -> Bool {
        showsDetailBeside && workout.id == selectedWorkoutId
    }

    /// The grouped list's default horizontal row inset: the gap between a
    /// card's edge and its rows' content.
    private static let listRowInset: CGFloat = 20

    private var historyList: some View {
        List {
            ForEach(completedWorkoutsViewModel.completedWorkouts.indices.reversed(), id: \.self) { completedWorkoutIndex in

                let isAppeared = rowCascadeFinished || appearedRowIndices.contains(completedWorkoutIndex)
                let completedWorkout = completedWorkoutsViewModel.completedWorkouts[completedWorkoutIndex]

                Button(action: {
                    completedWorkoutsViewModel.activePlan = completedWorkout
                    if showsDetailBeside {
                        selectedWorkoutId = completedWorkout.id
                    } else {
                        historyViewIsPresented = true
                    }
                }) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(completedWorkoutsViewModel.numberOfDaysString(from: completedWorkout.dateCompleted))
                        }
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .padding(.bottom, 2)


                        Text(completedWorkout.workout.name)
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundColor(settings.fgColor)
                            .padding(.top, 3)
                            .padding(.bottom, 9)

                        // The narrow list column on the Duo's inner display
                        // (portrait) can't fit the full line: drop the word
                        // "Done", then tighten, then drop the icons, rather
                        // than let the line overflow the row (it then sits
                        // off-centre and pushes the row's divider past the
                        // card) or truncate the numbers.
                        ViewThatFits(in: .horizontal) {
                            ForEach(StatsLineStyle.allCases, id: \.self) { style in
                                statsLine(for: completedWorkout, style: style)
                            }
                        }
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundColor(Color(.systemGray2))
                        .padding(.bottom, 2)
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(isAppeared ? 1 : 0)
                    .offset(x: isAppeared ? 0 : 24)
                }
                // Dividers run from the text to the card's trailing edge
                // (iOS 27 stops them a row inset short of it).
                .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] + Self.listRowInset }
                .listRowBackground(isSelectedRow(completedWorkout) ? Color(white: 0.17) : bgColor)
            }
            .onDelete(perform: completedWorkoutsViewModel.deleteCompletedWorkouts)
        }
        // 20pt either side of the cards, like iPhone's default margin. On
        // the closed Duo the margin is measured from the list's edge, which
        // runs under the side column: the card runs under it too, and its
        // background stops at the column's edge, square on that side (the
        // look we want there). The rows' content keeps clear of the column,
        // so their dividers stop at the same edge.
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }

    /// A history row's stats line, widest first: ViewThatFits takes the
    /// first that fits the row.
    private enum StatsLineStyle: CaseIterable {
        case full, withoutDone, tight, textOnly

        var doneSuffix: String { self == .full ? " Done" : "" }
        var showsIcons: Bool { self != .textOnly }
        /// Between an icon and its value.
        var iconGap: CGFloat { self == .tight ? 3 : 5 }
        /// Between one stat and the next.
        var statGap: CGFloat {
            switch self {
            case .full, .withoutDone: 15
            case .tight: 10
            case .textOnly: 12
            }
        }
    }

    private func statsLine(for completedWorkout: CompletedWorkout, style: StatsLineStyle) -> some View {
        HStack(spacing: style.statGap) {
            stat(icon: "clock.fill",
                 text: completedWorkoutsViewModel.format(timeInterval: completedWorkout.elapsedTime),
                 style: style)
            stat(icon: "checkmark.circle.fill",
                 text: "\(completedWorkout.completion)\(style.doneSuffix)",
                 style: style)
            stat(icon: "flame.circle.fill",
                 text: completedWorkout.caloriesBurned.map { "\(Int($0.rounded())) Cal" } ?? "— Cal",
                 style: style)
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func stat(icon: String, text: String, style: StatsLineStyle) -> some View {
        HStack(spacing: style.iconGap) {
            if style.showsIcons {
                Image(systemName: icon)
                    .resizable()
                    .frame(width: 13, height: 13)
            }
            Text(text)
        }
    }

    /// Single rolled-up boolean covering every navigation/sheet target
    /// reachable from this view. `.onChange` watches it and re-runs the
    /// row cascade on every true→false transition (i.e. whenever the
    /// user pops/dismisses back to the History list). Reading the
    /// `@EnvironmentObject` flag inside makes the computed value
    /// reactive to model changes.
    private var anyDestinationOrModalActive: Bool {
        historyViewIsPresented
            || settingsViewIsPresented
            || workoutWithFriendActive
            || joinerConnectingActive
            || completedWorkoutsViewModel.isSelectPlanViewActive
    }

    /// Replays the staggered fade + slide-from-right cascade across every
    /// visible row. Called from `.onAppear` (initial mount) and from
    /// `.onChange` of `anyDestinationOrModalActive` (every nav-back).
    /// Cancels any in-flight cascade first so rapid re-entries don't
    /// double-animate. Resetting `appearedRowIndices` snaps rows to
    /// their initial state — the snap is masked by the navigation
    /// transition that brought us here.
    ///
    /// The loop re-reads `completedWorkouts.indices` on every iteration
    /// rather than snapshotting once, so a row that gets appended mid-
    /// cascade (e.g. a workout-finish whose @Published mutation lands
    /// just after `.onAppear` fires) still gets picked up and animated
    /// in. The `rowCascadeFinished` flag covers the post-cascade case:
    /// rows added after the loop ends snap to final state via the
    /// `isAppeared` short-circuit instead of getting stuck invisible.
    private func triggerRowCascade() {
        rowCascadeTask?.cancel()
        appearedRowIndices = []
        rowCascadeFinished = false
        rowCascadeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            while !Task.isCancelled {
                let allIndicesNewestFirst = Array(
                    completedWorkoutsViewModel.completedWorkouts.indices.reversed()
                )
                guard let nextIndex = allIndicesNewestFirst.first(where: {
                    !appearedRowIndices.contains($0)
                }) else { break }
                withAnimation(.easeOut(duration: 0.7)) {
                    _ = appearedRowIndices.insert(nextIndex)
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
            rowCascadeFinished = true
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if url.pathExtension.lowercased() == "forgeplanbatch" {
            importIncomingPlanBatch(from: url)
            return
        }
        if url.pathExtension.lowercased() == "forgeplan" {
            importIncomingPlan(from: url)
            return
        }
        if url.scheme?.lowercased() == "forge",
           url.host?.lowercased() == "session" {
            let idString = url.pathComponents.last(where: { $0 != "/" }) ?? ""
            if let id = UUID(uuidString: idString) {
                sessionClient.joinSession(id: id)
                joinerConnectingActive = true
            }
        }
    }

    private func importIncomingPlanBatch(from url: URL) {
        guard url.pathExtension.lowercased() == "forgeplanbatch" else { return }
        let needsScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if needsScopedAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard
            let data = try? Data(contentsOf: url),
            let batch = try? JSONDecoder().decode(WorkoutPlanBatch.self, from: data)
        else {
            Log.debug("Failed to decode shared plan batch at \(url.lastPathComponent)")
            return
        }
        planViewModel.importPlans(batch.plans)
    }

    private func importIncomingPlan(from url: URL) {
        guard url.pathExtension.lowercased() == "forgeplan" else { return }
        let needsScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if needsScopedAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard
            let data = try? Data(contentsOf: url),
            let plan = try? JSONDecoder().decode(WorkoutPlan.self, from: data)
        else {
            Log.debug("Failed to decode shared plan at \(url.lastPathComponent)")
            return
        }
        planViewModel.importPlan(plan)
    }
}

extension View {
    // Sets the text colour for a navigation bar title.
    // Updates the appearance proxy for future bars AND force-updates
    // any existing UINavigationBar instances so the change is visible
    // immediately (not only after an app restart).
    @available(iOS 14, *)
    func navigationBarTitleTextColor(_ color: Color) -> some View {
        let uiColor = UIColor(color)
        UINavigationBar.appearance().titleTextAttributes = [.foregroundColor: uiColor]
        UINavigationBar.appearance().largeTitleTextAttributes = [.foregroundColor: uiColor]
        return self.onChange(of: color) { _, newColor in
            applyNavigationBarTitleColor(UIColor(newColor))
        }
    }
}

private func applyNavigationBarTitleColor(_ color: UIColor) {
    UINavigationBar.appearance().titleTextAttributes = [.foregroundColor: color]
    UINavigationBar.appearance().largeTitleTextAttributes = [.foregroundColor: color]
    for scene in UIApplication.shared.connectedScenes {
        guard let windowScene = scene as? UIWindowScene else { continue }
        for window in windowScene.windows {
            updateNavigationBars(in: window, color: color)
        }
    }
}

private func updateNavigationBars(in view: UIView, color: UIColor) {
    if let navBar = view as? UINavigationBar {
        let standard = navBar.standardAppearance.copy()
        standard.titleTextAttributes[.foregroundColor] = color
        standard.largeTitleTextAttributes[.foregroundColor] = color
        navBar.standardAppearance = standard
        if let scroll = navBar.scrollEdgeAppearance?.copy() {
            scroll.titleTextAttributes[.foregroundColor] = color
            scroll.largeTitleTextAttributes[.foregroundColor] = color
            navBar.scrollEdgeAppearance = scroll
        }
    }
    for subview in view.subviews {
        updateNavigationBars(in: subview, color: color)
    }
}


struct CompletedWorkoutsView_Previews: PreviewProvider {
    @MainActor static var previews: some View {
        CompletedWorkoutsView()
            .environmentObject(CompletedWorkoutsViewModel(mockCompletedWorkouts: mockCompletedWorkoutsLong))
            .environmentObject(PlanViewModel(mockPlans: mockWorkoutPlans))
            .environmentObject(BodyWeightViewModel(mockEntries: mockBodyWeightEntries))
            .environmentObject(makeMockProgressPhotosVM())
            .environmentObject(GlobalSettings.shared)
            .preferredColorScheme(.dark)
    }
}
