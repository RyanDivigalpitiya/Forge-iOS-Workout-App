# CLAUDE.md

Guidance for Claude Code in this repository.

## Project Overview

Forge — minimal native iOS weightlifting app (SwiftUI, Swift 5). Only system frameworks (SwiftUI, Combine, UIKit, UserNotifications, ActivityKit, WidgetKit, HealthKit, WatchConnectivity). Dark-mode only. Apple Watch companion (haptic break-timer alerts) + self-hosted Swift server (`server/`) for collab. Flow: History → Plan Selector → Active Workout → History. History's menu also opens Body Weight, Progress Photos, Meal Plans and Settings.

## Build, Run & Test

```bash
open Forge.xcodeproj
xcodebuild -project Forge.xcodeproj -scheme Forge -configuration Debug
xcodebuild test -project Forge.xcodeproj -scheme Forge \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

- Targets: iOS 18.6 (`Forge`, `ForgeWidgetsExtension`), watchOS 11.0 (`ForgeWatch`), iOS 26.4 sim-only (`ForgeTests`).
- Bundle IDs: `Ryan-Div.Forge`, `Ryan-Div.Forge.ForgeWidgets`, `Ryan-Div.Forge.watchkitapp`, `Ryan-Div.ForgeTests`.
- Builds must be **warning-free**. Fix new deprecation warnings in the same change.

## Architecture

**MVVM + SwiftUI EnvironmentObjects** injected at `ForgeApp.swift`:

- `CompletedWorkoutsViewModel` — history CRUD/formatting
- `PlanViewModel` — plan CRUD, reorder, duration estimation, exercise transfer
- `ExerciseViewModel` — active exercise state during editing
- `WorkoutHealthManager` — HealthKit auth, live workout sessions (iOS 26+), manual saves
- `GlobalSettings.shared` — theming singleton, also `@EnvironmentObject` for reactive theme
- `BodyWeightViewModel`, `ProgressPhotosViewModel` — History menu's Body Weight and Progress Photos
- `MealPlanViewModel` — Meal Plans: targets, the day's meals, the saved-food library (see "Meal Plans" below)

All ViewModels are `ObservableObject` with `@Published`.

**Persistence:** UserDefaults + JSON `Codable`. Keys: `"workoutPlans"`, `"completedWorkouts"`, `"breakDurationSeconds"`, `"colorTheme"`, `"collabProfile"`, `"bodyWeightEntries"`, `"mealTargets"`, `"mealPlan"`, `"foodLibrary"`. `PlanViewModel`/`CompletedWorkoutsViewModel`/`BodyWeightViewModel`/`MealPlanViewModel` accept `userDefaults:` for test isolation.

**Theming:** `GlobalSettings.shared`. `fgColor` from `@Published colorTheme` (persisted via Combine sink — **not** `didSet`, which breaks `objectWillChange`). Six themes, default red `#FF436B`. Bg `#161616`. Use `settings.fgColor` directly. Constants: `darkGray`, `editorDarkGray`, `buttonCircleBgColor`, `setButtonSize`, `setsFontSize`, `setsSpacing`, `bottomToolbarHeight`, `cornerRadiusSmall/Medium/Large` (5/8/16), `animationQuick/Standard/Slow` (0.2/0.5/1.0). `breakDuration` UserDefaults-backed (default 60s, 5–300s).

## Data Models (`Forge/Data Model/`)

- `WorkoutPlan` → `[Exercise]` → `[Set]` (weight, reps, tillFailure, completed). All `Identifiable + Codable` with UUIDs. `WorkoutPlan` carries `lineageId: UUID?` (preserved through `importPlan` + collab auto-import) and `fingerprint: String?` (SHA-256 over ordered `(lowercased+trimmed name, setCount)` pairs; auto-refreshed via `exercises.didSet`; defines structural equality). Both optional for backward-compat decode; `migrateLineageAndFingerprintIfNeeded()` in `PlanViewModel.init()` backfills. `PlanSnapshot` (wire) carries both.
- `CompletedWorkout` — date, elapsed time, completion %, optional `caloriesBurned: Double?`.
- `Exercise.sets` `didSet` auto-computes `areSetsUnique` and `completed`.
- `EditorMode.swift` — `PlanEditorMode`/`ExerciseEditorMode`/`ReorderDeleteMode` enums.
- `WorkoutActivityAttributes` — ActivityKit. Static: `planName`. Dynamic: `percentCompleted`, `isResting`, `restEndDate`, `nextExerciseName`, `nextSetDescription`. Compiled into Forge + ForgeWidgetsExtension.
- `PlanTransferType.swift` — `UTType.forgePlan` + `WorkoutPlan: Transferable`. `sharePreviewImage` pre-renders `dumbbell.fill` to 160pt UIImage (handing `Image(systemName:)` to `SharePreview` renders blank).

## Key Views (`Forge/Views/`)

Views with non-obvious behaviors:

- `WorkoutInProgressView` — active workout. Live Activity + HealthKit + stopwatch + break timer + collab + chat. Joint-mode avatar gutter + anchor-driven row positioning. Set rows read right to left: the checkbox sits at the card's trailing edge (in reach of the thumb), and the ellipsis, checkboxes and rest dots share one centre line `controlCentreInset` in from the card's content edge; paired, the friend's grey circle sits just inside yours and the avatar gutter stays on the leading edge. Exercise-name text and the Set # / weight × reps area of each set row are both plain Buttons that open `ExerciseEditorView` (name pre-focused for the name button); the corner ellipsis opens `ExerciseOptionsSheet` instead.
- `ExerciseOptionsSheet` — in-workout ellipsis sheet. Single sheet that morphs between menu / history (`ExerciseProgressCard` with `showsBackground: false`) / editor (`ExerciseEditorContent`) stages, animating the sheet detent per stage under one `withAnimation`. Top-bar X always closes the whole sheet (no morph back to menu).
- `HistoryView` — read-only past workout. Segmented tabs: Most Recent (calories/completion/duration + per-exercise sets) and Full History (per-exercise progress cards: Weight PR / Reps PR + Weight↔Reps line chart via SwiftUI Charts).
- `SetView` — reusable row. `Content`(`.individual`/`.summary`) × `Appearance`(`.standard`/`.muted`/`.workoutActive`/`.workoutActiveCollab`). The two workout appearances lay the row out right to left (reps × weight, then the Set chip, right-justified) with the strikethrough growing from the trailing edge; the plan editor and history keep left to right.
- `BreakTimerView` — configurable rest timer (`TimelineView`) + `UNTimeIntervalNotificationTrigger`.
- `WorkoutChatToolbar` — mid-workout chat. ZStack sibling of bottom toolbar; expands upward; rises with keyboard via parent's manual avoidance.
- `WorkoutWithFriendView` — collab Copy/Share. `activeWorkoutPlan` switches History entry vs mid-workout invite.
- `PlanSuggestionView` — collab carousel + chat + Ready. `resolveCoverState()` runs match-and-route on appear + `workoutInProgress.id` change so re-joiners auto-route into active workout.
- `CollabChatPanel` — chat + `KeyboardPersistentTextView`. Custom long-press iMessage-Tapback reaction picker.
- `CollabStatusBanner` — capsule overlay. `.waitingForPeer` shows "Re-invite" reusing existing `sessionId`. `peerExitInfo` override for clean exits.

Other views (`SettingsView`, `SelectPlanView`, `PlanEditorView`, `ExerciseEditorView` (thin wrapper around `ExerciseEditorContent` so the editor body can be re-embedded by `ExerciseOptionsSheet` without duplicating state), `HomogeneousSetPicker`, `HeterogeneousSetEditor`, `StartingCountdownView`, `WorkoutBottomToolbarView`, `ReorderDeleteView`, `BreakTimerWatchView`, `ConnectingView`, `JoinSessionView`) — read the file.

## Live Activity (`ForgeWidgets/`)

- `ForgeWidgetsBundle.swift` registers `WorkoutLiveActivity`. `WorkoutActivityAttributes.swift` lives in `Forge/Data Model/`, shared.
- Lock Screen, Dynamic Island compact + expanded.
- **Dynamic Island compact trailing % or countdown must be `frame(width: 36)` + `minimumScaleFactor(0.6)` to prevent island stretch.**
- Lifecycle hooks in `WorkoutInProgressView`: `startLiveActivity()`, `updateLiveActivity()`, `endLiveActivity()`.
- **`GlobalSettings` is NOT compiled into the widget — `WorkoutLiveActivity` defines its own `fgColor`.** `WidgetBackground` asset is `#161616`.

## HealthKit (`Forge/View Model/WorkoutHealthManager.swift`)

`@EnvironmentObject`. Authorizes write on `HKObjectType.workoutType()`, read on `activeEnergyBurned` + `heartRate`.

- Live session (iOS 26+): `startWorkoutSession()` → `HKWorkoutSession` + `HKLiveWorkoutBuilder` (HR + calories from Watch). `endWorkoutSession(completion:)` extracts calories via `workout.statistics(for: .activeEnergyBurned)`. Live Activity auto-surfaces on Watch.
- Calorie capture: `finishWorkout()` saves `CompletedWorkout` immediately with nil calories, patches via completion handler.
- Manual save fallback: `saveWorkout(...)` uses `HKWorkoutBuilder` for `.functionalStrengthTraining`.
- Lifecycle: session starts after the 3s countdown. `finishWorkout` ends if active else manual-saves; `cancelWorkout` ends unconditionally.
- **Gotcha:** Use `Swift.Set` (not `Set`) when calling HealthKit APIs — the project's `Set` data model shadows Swift's built-in.

## Apple Watch (`ForgeWatch/`)

Standalone watchOS app paired via WatchConnectivity. iOS won't route notifications to Watch while phone is foreground, so Watch handles haptics. `WatchSessionManager` (watch) ↔ `PhoneSessionManager` (phone, singleton activated in `ForgeApp.init()`). Bidirectional: phone pushes timer + workout state; watch can Complete the next set back to the phone.

- Wire (phone→watch): `workoutStarted`, `timerStarted` (endDate, duration, exerciseName, setDescription), `timerDismissed`, `nextSetInfo` (next-set descriptor pushed on every position recompute so the watch can render an idle "next set + Complete" view between break timers; also signals "Finish on iPhone" when all sets are done), `workoutEnded`.
- Wire (watch→phone): `setCompletedFromWatch` (exerciseIndex, setIndex). Phone validates indices against current state in `WorkoutInProgressView.handleWatchSetCompletion` and routes valid taps through the existing `handleSetTap`; stale taps drop with a corrective `nextSetInfo` re-push so the watch self-corrects.
- **Dual delivery:** every message via both `sendMessage` (real-time) AND `updateApplicationContext` (guaranteed eventual). Watch checks `receivedApplicationContext` on activation. Watch→phone Complete taps additionally use `transferUserInfo` for queued guaranteed delivery.
- **Haptic:** `WKInterfaceDevice.current().play(.notification)` fires from the watch's own `Task.sleep` deadline in `WatchSessionManager.scheduleExpiryTask` — NOT driven by phone messages. See the natural-expiry race below.

## Plan Sharing (`.forgeplan`)

JSON-encoded `WorkoutPlan` under exported UTI `Ryan-Div.Forge.workoutPlan`. `SelectPlanView` swipe-right `ShareLink(item: plan)`. `PlanViewModel.importPlan(_:)` is the single import funnel — strips `completed`, clears `lastCompleted`, auto-suffixes name collisions, preserves `lineageId`. `CompletedWorkoutsView.onOpenURL` handles incoming files.

**Info.plist setup:** Forge target uses `GENERATE_INFOPLIST_FILE=YES` + `INFOPLIST_KEY_*`, but array-of-dict entries (document types, UTI, URL schemes) need a real plist. `Forge/Info.plist` holds only those; `INFOPLIST_FILE = Forge/Info.plist` merges keys on top. Extend it for new array-of-dict keys; don't flip back to pure build-settings generation.

## Collaborative Workout Feature

Two friends each running Forge join a shared real-time session. Host taps invite (`person.2.fill` on History or in-workout) → `WorkoutWithFriendView` → Copy/Share generates `forge://session/<uuid>`. Receiver auto-joins. Paired users see each other's set completions, break timers, profile avatars; chat during plan selection AND mid-workout. Clean exits broadcast `peerFinished`/`peerCancelled` → labeled banner. Backgrounding does NOT surface a disconnect — server marks slot `.away` for 5 min, peer sees dimmed avatar + moon badge, stable per-device participant ID rebinds the slot on reconnect.

**Stack:** self-hosted Swift server in `server/` (Hummingbird 2 + HummingbirdWebSocket, separate SwiftPM package). Public exposure via Cloudflare Quick Tunnel. Single WebSocket per client. In-memory session state. Capacity 2.

### Running the server (Mac mini)

```bash
cd server
swift build                                          # first time ~2 min
swift run ForgeServer                                # binds 127.0.0.1:8080
# In a second terminal:
cloudflared tunnel --url http://localhost:8080       # prints a trycloudflare.com URL
```

iOS hardcodes hostname in `SessionClient.serverHost`. `ForgeServer` restarts don't change tunnel URL; `cloudflared` restarts DO (must update + rebuild app).

### Server source layout (`server/Sources/ForgeServer/`)

- `main.swift` — top-level async entry.
- `Application+build.swift` — HTTP `/` health + `WS /sessions/:id` upgrade + per-connection task group.
- `Protocol.swift` — `ServerMessage`/`ClientMessage` enums + `Profile`/`PeerInfo`/`PlanSnapshot`. **Every protocol change requires server redeploy + app rebuild in lockstep.**
- `SessionManager.swift` — actor holding `[UUID: Session]`; lazy-creates on first `addParticipant`, deletes when empty. Per-session: `suggestedPlan`, `workoutInProgress`, per-participant `isReady` + `state: ParticipantState (.connected/.away(since:))` + `awayTimeout: Task`.

### Feature-specific gotchas

- **iOS backgrounding kills WebSockets within seconds (iOS 18 reliably; iOS 26 sometimes survives).** Mitigations: server lazy-creates sessions on first WS connect; client auto-reconnects via `.onChange(of: scenePhase)`; the away/return architecture makes brief backgrounds invisible.
- **Background-aware presence (away/return).** On `scenePhase → .background`, client awaits `goingBackground` (must flush during iOS's ~5s grace). Server marks slot `.away`, broadcasts `peerAway` (NOT `peerLeft`), starts 5-min timeout. Reconnect within window → `?participantId=<uuid>` lets `addParticipant` return `.rebound` → timeout cancelled, broadcast `peerReturned`. Timeout fires → real `peerLeft`. Other phone shows dimmed avatar + moon badge for `.away`; loud "Friend disconnected" only for true disconnects.
- **`peerReturned` re-broadcast must trigger from the still-paired peer, NOT the returning peer.** When OTHER peer was `.away` and returns, my `state` stayed `.paired`, so `.onChange(of: state) { case .paired }` doesn't fire. Returning peer's `reconnect()` cleared their per-peer dicts — they need ME to replay. `WorkoutInProgressView` has a SECOND observer on `peerAway` non-empty→empty calling `rebroadcastJointStateForPeer()`.
- **`disconnect()` clears `sessionId`; the read-loop error path does NOT.** Load-bearing for reconnect — clearing on socket error would lose rejoin target. Socket failures → `.disconnected(reason:)` with sessionId intact.
- **Hummingbird 2 `onUpgrade` context lacks `.parameters`.** Only `shouldUpgrade`'s context has route params. In `onUpgrade`, parse from `context.request.uri.path.split(separator: "/").last`. `participantId` from `context.request.uri.query`.
- **`main.swift` cannot contain `@main`** — filename itself makes it the entry point.
- **Cloudflare Quick Tunnel URL is ephemeral per `cloudflared` invocation.** Survives `ForgeServer` restarts, not `cloudflared` restarts.
- **Hummingbird's default `maxFrameSize` is 16 KB** — profile photos blow past it. `inbound.messages(maxSize:)` is the reassembled-*message* cap, NOT per-frame. Per-frame requires `WebSocketServerConfiguration.maxFrameSize: 1 << 20`. Without it, oversized frames close at protocol layer *before* `onUpgrade` sees anything.
- **`UIGraphicsImageRenderer` uses `UIScreen.main.scale` by default** — for wire transport, force `format.scale = 1.0`. `resizeImage` in `CollabHelpers.swift` does this.
- **Collab nav unwinds via state observer, not chained `dismiss()`.** `CompletedWorkoutsView` watches `sessionClient.state`; on `.idle` resets nav-destination flags. Deep views call only `sessionClient.disconnect()`.
- **Two `.fullScreenCover`/`.sheet` modifiers of the same flavor on the same view silently conflict** — only the first attaches. Use a single `.sheet(item:)` / `.fullScreenCover(item:)` driven by an `Identifiable` enum.
- **Joint-mode set sync is positional: `(exerciseIndex: Int, setIndex: Int)`.** Each peer may use their own local plan with their own UUIDs (same-plan-detection routing), so positional is the only encoding that resolves to "the same exercise" on both phones. `peerSetCompletion` wire and `PeerSetKey` carry no UUIDs. `SetSnapshot` has no id either.
- **`KeyboardPersistentTextView` intercepts `"\n"` in `shouldChangeTextIn` to fire `onSubmit` and return `false`,** keeping first-responder. SwiftUI `TextField` + `.submitLabel(.send)` + `.onSubmit` always dismisses the keyboard before the handler fires. Bonus: explicitly set `autocorrectionType = .no`, `spellCheckingType = .no`, `smartInsert/Dashes/QuotesType = .no` — SwiftUI's `.autocorrectionDisabled()` is inconsistent.
- **Multi-line chat input requires UITextView + `noIntrinsicMetric` width override.** Default UITextView (with `isScrollEnabled = false`) reports `intrinsicContentSize.width` = longest line — SwiftUI HStack honors that. `WrappingUITextView` returns `noIntrinsicMetric` for width. Height clamped via dynamic `@State` driven by `sizeThatFits`. Asymmetric `textContainerInset` (top: 8, bottom: 5) compensates for ascender > descender.
- **iOS QuickPath candidate ribbon is NOT app-disableable.** Drawn by system keyboard; only Settings → General → Keyboard → Slide to Type turns it off.
- **Mid-workout chat needs MANUAL keyboard avoidance.** SwiftUI default leaves Minimize Chat (below input field) hidden. `WorkoutInProgressView` opts the chat container out via `.ignoresSafeArea(.keyboard)`, manually tracks `keyboardHeight` (pulling animation duration from `userInfo`), drives `.padding(.bottom, X)` from it, AND shrinks `chatPanelHeight` by `(keyboardHeight - bottomToolbarHeight)` so chat container's TOP edge stays fixed.
- **Confetti must complete BEFORE collab disconnect fires.** Disconnect → `.idle` → state observer → nav unwind → `fullScreenCover` teardown happened mid-confetti. Disconnect now deferred inside the 2s `asyncAfter` block alongside `dismiss()`.
- **`Forge/Views/` is a `PBXFileSystemSynchronizedRootGroup`** — drop `.swift` files in subdirs and they auto-link. `Forge/View Model/` and `Forge/Data Model/` are traditional groups; new files need pbxproj surgery.
- **`@EnvironmentObject` does NOT auto-propagate from `@StateObject` parent** — must explicitly `.environmentObject(...)`. SessionClient lives as `@StateObject` on `CompletedWorkoutsView`; inject ONCE on NavigationStack.
- **Avatar position must be `@State`, not derived.** Computing it from set-completion + `timerEnabled` + `isEnteringRest` caused intermediate-state flash bugs because those don't transition atomically inside one body eval. Promoted to `@State`, written ONCE per discrete event via `recomputeMyPosition()`. New inputs go through `recomputeMyPosition`.
- **Avatar gutter geometry is anchor-driven**, not parallel-VStack. Hardcoded row heights drifted when an exercise name wrapped. Use `RowAnchorKey: PreferenceKey<[RowID: Anchor<CGRect>]>` from each row via `.anchorPreference(value: .bounds)`, resolved by `.overlayPreferenceValue` absolutely positioning one `avatarColumn` per row at its measured `midY`.
- **Stale per-peer state must be cleared on BOTH `reconnect()` AND `peerLeft`.** Server assigns fresh `myId` per WS connection. `peerProfiles`/`peerPositions`/`peerBreakTimer`/`peerReady` (keyed by peer UUID) lingered as ghost "?" avatars without this. `peerCompletedSets` keyed positionally doesn't need this.
- **After every `.paired` transition, re-broadcast joint state.** Server only persists `suggestedPlan` + `workoutInProgress`. `WorkoutInProgressView`'s `.onChange(of: state) { case .paired }` calls `rebroadcastJointStateForPeer()`, iterating `activePlan.exercises.enumerated()` emitting positional `setCompletion`. Symmetric, idempotent.
- **Hummingbird autoPing is 30s; iOS-side `sendPing` is the missing complement.** Dead connections only surface when next outbound message fails. `pingTask` in `openSocket` calls `sendPing` every 30s; pong-error → `.disconnected` → auto-reconnect.
- **Mid-workout rejoin needs server-side `workoutInProgress` tracking.** Without it a rejoiner can stomp partner's active workout. Server records on all-ready transition, persists for session lifetime, sends in `welcome`. iOS routes rejoiner straight into `WorkoutInProgressView`.
- **`@StateObject` lifecycle vs `disconnect()` vs `reconnect()`.** `disconnect()` is user-initiated, clears EVERYTHING incl. `sessionId` + `hasSubmittedProfile` → `.idle`. `reconnect()` for transient drops — preserves `sessionId`, `hasSubmittedProfile`, `myProfile`, `chatEntries` but clears per-peer dicts. Combine state sink that schedules reconnect guards on `sessionId != nil`.
- **Clean exit broadcast must flush before close frame.** `sendWorkoutFinished/CancelledAndDisconnect()` use awaited `task.send` (not fire-and-forget) so message lands before `disconnect()` closes socket. Without await, peer sees a generic disconnect instead of the labeled exit banner.
- **Don't use `.contextMenu` for the chat reaction picker.** Native lift/dismiss produces platform-specific glitches: badge clipping during lift snapshot, iOS 18 bubble wobble (UIKit layer outside SwiftUI's transactions), behind-bubble flash on stamp. Custom long-press picker (`onLongPressGesture` + sibling capsule view in per-row VStack) sidesteps all of it.
- **Reaction picker emoji must be `Text` + `.onTapGesture`, not `Button`.** Even with `.buttonStyle(.plain)`, iOS button tint absorbs colored emoji glyphs.
- **Chat reactions wire protocol shares a `messageId` between peers.** `ChatEntry.id` is the shared id — sender mints it once, server forwards inside `peerChat`, both peers key the same row. Lets `setReaction`/`peerReactionChanged` address a specific message.
- **Same-plan-detection routing.** `PlanViewModel.findMatch(forFingerprint:lineageId:)` returns `.fingerprintMatch` (silent reuse of B's local plan, preserves B's weights/reps), `.lineageMatch` (divergence sheet), or `.none` (auto-import). Fingerprint excludes weights/reps/tillFailure — only structure (exercise names + set counts). `PlanSuggestionView.routeIntoActiveWorkout(snapshot:)` switches on it. Auto-import branches set `lastAutoImportedPlanName` → `CompletedWorkoutsView` shows a 4s capsule toast. **Divergence sheet has only "use friend's version" options — no "use my version".** Positional sync requires shared structure. Options: ephemeral (read-only, `activePlanIndex = -1`) or persistent (import as new plan with name suffix). Routing always sets a valid `activePlanIndex`, so the prior stale-index destructive overwrite at `WorkoutInProgressView.finishWorkout`/`cancelWorkout` is unreachable. Don't reintroduce a write site that bypasses this routing.

## iPhone Duo (iOS 27.1+)

Two layouts, not one per pose: compact width (every iPhone, and the Duo closed — outer display, Forge gets 382×644) and regular width (the Duo open — inner display, 951×669 wide or 669×951 tall; portrait-only is ignored there). Opening and closing resize the window in place, so state must carry across (the break timer does — see below). Native Duo layout needs the iOS 27.1+ SDK (Xcode 27.1+); new APIs are fenced with `#if compiler(>=6.4)` + `if #available(iOS 27.1, *)`. Apple's docs and what was seen on a real Duo live in `~/SPARC/SPARC_SHARED_RESOURCES/SPARC_DESIGN_SYSTEM_IOS/docs/apple/` and `…/Claude/long-term-memory/` (Duo and iOS 27 postdate the model's training data).

- **Side column.** On the outer display, and the inner display in landscape, iOS moves toolbars into a vertical column on the trailing edge. Only bars a `NavigationStack` owns move, and only items that are a plain title + symbol (`Label`). A custom view (an icon-and-word `HStack`) stays horizontal — a custom bar stays stuck at the bottom beside the column. `@Environment(\.forgeBarsAreVertical)` (`Shared/Duo/DuoLayout.swift`) says when bars are vertical; read it in the view that declares `.toolbar`, never inside toolbar content (that makes the item a custom view). Pattern: `if barsAreVertical { Label items } else { today's custom bar }`.
- **Column items drop `foregroundColor`** (iOS redraws them from title + symbol); use `.tint(settings.fgColor)`. Prominent actions (Start Workout, Done, Save): `.buttonStyle(.borderedProminent)` + `.tint`. Order: Back/Close first (`.cancellationAction`), then the prominent action (`.confirmationAction`), top-bar items at the top, bottom-bar items at the bottom. Counts are `.badge(n)`, not text. Never the ellipsis symbol for app menus — iOS 27 reserves it for the overflow menu (Home's menu is `line.3.horizontal`).
- **Full-screen covers with their own bars** (`WorkoutInProgressView`, `PlanEditorView`) wrap themselves in a `NavigationStack` so their toolbar can go vertical; where custom bars are used both system bars are hidden with `.toolbarVisibility`, so other iPhones look as before. The workout uses the system toolbar whenever bars are vertical **or** width is regular (in portrait the custom header's buttons sat under the status corner; system bars avoid it), except when paired (collab keeps custom bars until Part 2).
- **Regular-width layouts.** Home: History list beside the selected workout (`HistoryView(isEmbedded: true)`) — a width-driven `HStack`, not `NavigationSplitView`, which hides its sidebar at 669pt (inner display, portrait). Select Plan: two-column grid, Share/Edit/Delete in each card's context menu, Order mode falls back to the list. Workout: the rest timer gets its own pane (wide) or band (tall) instead of growing over the list; between rests it shows `UpNextPanel`. Beside the side column (closed, and open in landscape) the workout's title block is a floating rounded panel lined up with the exercise cards (`usesFloatingHeader`); open in portrait and on every other iPhone it stays a bar across the top.
- **Folds.** `readingFold(into:)` reads the active division `ReservedRegion` (never the hinge angle). Book (vertical fold): the workout's list and rest pane, and Home's two columns, sit either side of it. Flat in landscape the workout splits at the hinge too, so it matches the book pose: `readingFold(into:includingInactive: true)` reads the hinge's inactive division. Laptop/tabletop (horizontal fold): the workout's title + timer take the top half, the list starts below the fold.
- **Never `UIScreen.main`.** Measure: `onGeometryChange` on the root for the window (size + safe-area insets — a background with `.ignoresSafeArea()` still reports the inset size), `readingWidth(into:)` for a sheet. Track insets continuously, not once in `.onAppear`. **Layout-loop trap:** don't size children as fixed fractions of a width you measure on their own container if they can sum past it (20/60/20 columns + `HStack` spacing did, and the exercise editor hung at 100% CPU) — keep one column flexible.
- **Break timer survives open/close.** `BreakTimerView` counts down from the parent's `breakTimerEndDate`; the rest notification is scheduled once by `scheduleBreakTimerStart`, not on the view's appear (the view is rebuilt when the timer moves between panel and pane). A rebuild after the deadline expires immediately.
- **Sheets.** Open, sheets are bottom sheets centred horizontally and detents (the options sheet's morph) still work. Closed, a sheet whose only control is Close/Dismiss uses `.forgeHorizontalBarsOnly()` (`toolbarVerticalBehavior(.disabled)`) so it runs the full width. Closed, a sheet covers the side column but its content still gets the column as a trailing safe-area inset; sheets that draw their own header use `.forgeSheetSpansSideColumn()` or their content sits off-centre.
- **Several `.sheet`s on the workout view:** chaining a new one after the existing three never presented — the editor and reorder sheets each sit on their own `Color.clear` background view.
- **Simulator QA.** Make your own "iPhone Duo" simulator (leave other sessions' simulators alone); it boots closed. Poses need a UI test: `XCUIDevice.shared.hinge.angle` in **radians** (Xcode 27.3 beta), reach 0/π from ≥10° away. A standalone XcodeGen UI-test project can drive Forge by bundle id (`XCUIApplication(bundleIdentifier:)`) with `-ForgeQA`; screenshot a display with `simctl io <udid> screenshot --display=<port uuid>` (inner = 2007 px wide port, outer = 1398).

## Meal Plans

History menu → Meal Plans (`Forge/Views/Meals/`). Plans what goes in each meal against daily calorie and macro targets; nothing is logged. Design canvas: https://claude.ai/artifact/9h6RBfQyWVrFnCJ82g5uxe. Decisions and their reasons: `meal-plans-plan.md`.

- **Model** (`Forge/Data Model/Macros.swift`, `MealTargets.swift`, `MealPlan.swift`): `Macros` (calories + grams of protein, carbs, fat) indexed by `MacroKind`; `MealTargetsSettings` (meal count, weight lb, height cm, `WeightGoal`, weekly rate lb, protein g/lb, one `MealTarget` per meal with `locked`); `Food` (library: name, `ServingSize` amount + `ServingUnit`, macros in that serving, `lastUsed`); `MealFood` (a COPY of a food in a meal with `foodId` back to the library and its own `amount`); `Meal` (name + foods). The day plan is `[Meal?]`, one per slot. Units convert within mass (g, oz), volume (ml, cup, tbsp, tsp) or count (piece); across them only for a food with `GramWeights` (grams per piece / per ml, database foods only). **Volumes are US customary** (Ryan, 2026-12-13, after first asking for Canadian 250 ml cups): cup 236.588 ml, tbsp 14.7868 ml, tsp 4.92892 ml. Health Canada's measures are in ml, so its "250 ml" is a little over a cup; database foods convert through ml, so this needs nothing special. `Food` and `MealFood` also carry optional `weights` and `source` (`FoodSource`: database + code + `edited`); both decode as nil from older data. Food names may run to 150 characters (`Validation.maxFoodNameLength`; Health Canada's reach 142), plan and meal names stay at 50.
- **Maths, in one place:** `MealTargetsCalculator` (`Forge/View Model/`). Mifflin–St Jeor for a man with age fixed at 30, × 1.55, ± 500 cal/day per lb/week, 1,500 floor; protein = g/lb × weight; fat = 25% of calories, never under 0.3 g/lb; carbs the rest (when protein + fat alone exceed the calories, carbs are 0 and `Daily.proteinAndFatExcess` drives a note on Set Meal Targets). Meals split evenly in notches (5 cal, 1 g), remainders to the earliest; a sliver left by a fractional locked meal goes to the first unlocked one, so columns add up exactly. **A meal's calories and macros move together** (Ryan, 2026-12-13): a calorie notch in `adjust` carries a slice of protein/carbs/fat in the mix of the meal it comes from (a raise takes a slice of the giver, a cut gives a slice of this meal), and a macro notch carries its calories (4/4/9, so calories can leave the 5s). One unlocked other moves the opposite way by the same amounts (most of that column on a raise, least on a cut, ties to the earliest); with none unlocked the sum stops matching and the UI shows the mismatch row + leave alert. **Targets are stored unrounded** (a 5 cal slice is a fraction of a gram; rounding every notch drifted). `displayed` rounds each column by largest remainder so the shown meals add up: screens read `MealPlanViewModel.mealTarget(at:)` / `shownMealTargets`, never `targets.meals` directly. `mismatch` is in whole numbers. Changing steps 1–3 keeps locked meals and re-splits the rest. On target = within 5%, never stricter than ±20 cal / ±2 g. Every screen calls these; don't recompute elsewhere.
- **`MealPlanViewModel`** persists each of targets / plan / library to its own key. Fail loud: data that won't decode sets `loadError` (banner on Meal Plans) and that key is never written over; unreadable TARGETS also freeze the plan (not trimmed to zero slots, no new targets started), or a good plan would be written over. `MealTargetsSettings` decodes missing keys to defaults, so adding a field later can't make every user's targets unreadable — keep new fields defaulted. `updateInputs` ignores a change that changes nothing (a stepper at its limit), since re-splitting would undo hand-tuned unlocked meals. A meal saved with no name and no foods is stored as nothing planned. `updateFood` refreshes every meal copy with that `foodId` (amounts kept; reset to one serving if the serving moved to another kind of unit); `deleteFood` leaves meal copies alone.
- **Meal editor** (laid out from Ryan's mockup, 2026-12-13) is a full-screen cover editing a draft `Meal`; Cancel discards, Save writes. The header stays put and only the food cards scroll; the header is `fixedSize` vertically, or when space is short its labels shrink (`minimumScaleFactor`) before the list gives way. Header: name, "Meal N Targets" + pencil, each target over its status chip, the Meal Total card (gap as a check or "−14g" over "under", then the total in white), a row of chevrons. Food card: name + pencil (Edit Entry), status chips with the food's share of each macro under them in the meal's status colour, then SERVING: an amount wheel (`ServingUnit.wheelOptions`) with a white `VerticalStepper` beside it (white because on this screen the theme colour means off target) and a unit menu when the unit converts (`ServingSize.converted(to:)` snaps to the new unit's notch). Header columns, the Meal Total card's and each card's are inset 14 so they line up. Add Food is one sheet that morphs History → New/Edit Entry → Choose Amount (detents animate with the stage) and returns to History after an add, so several foods go in per visit.
- **Wheels are the exercise editor's.** Every number in Meal Plans (step 1, each meal target, New/Edit Entry macros, Choose Amount; not a food card's serving, a plain wheel with a `VerticalStepper` beside it as Ryan drew it) uses `WheelStepperColumn` (`Forge/Views/Shared/`), the Sets / Lbs / Reps column that `HomogeneousSetPicker` now also uses: a wheel with the 85 × 30 − | + capsule under it. Ryan's call (2026-12-13), with a known trade-off: on Set Meal Targets a swipe that starts on a wheel turns it instead of scrolling the page (scroll from headers and gaps). Meal-target wheels list a window around their value (±400 cal, ±60 g), not 0 to the day's total: sixteen full-range wheels made the page heavy. A meal-target wheel jump goes through `MealPlanViewModel.setMealTarget`, which applies one-notch adjustments (counted from the shown value) so unlocked meals still make up the difference. Steppers with no wheel (weekly rate, protein, serving size) use `StepperCapsule`, styled the same. White column chips are all sized to "Calories". **Reset** under Meal Targets (`resetMealSplit`) unlocks every meal and re-splits evenly; it dims when the split is already even.
- **Health Canada's foods** (Ryan, 2026-12-13; research and his decisions in `food-database-research.md`): Add Food searches a bundled copy of the Canadian Nutrient File 2026 (5,993 foods, EN + FR names, macros per 100 g, household measures as grams per piece / per ml) beside the saved foods. Fully offline by his choice; no key, nothing leaves the phone. Data asset `CanadianNutrientFile` (`Forge/Assets.xcassets/CanadianNutrientFile.dataset/cnf.json`, one food per line) is generated by `tools/cnf/build_cnf_bundle.py` from Health Canada's CSVs (see `tools/cnf/README.md`); never hand-edit it. `FoodDatabase` (`Forge/View Model/`) loads it off the main thread once (a failure shows in Add Food, nothing stands in) and ranks search: every typed word must start a word of the English or French name or Health Canada's alternate names, in any order, plurals folded, accents/ligatures ignored; then whole words, early name parts, everyday food groups and plain forms beat prepared ones (tuned on egg, rice, chicken breast, oatmeal, steak, honey — change it against `FoodDatabaseTests.everydayFoodsRankFirst`). Results list under SAVED and HEALTH CANADA, with the licence line under them; foods already saved are left out of Health Canada's list. Choose Amount for a Health Canada food offers every unit, starts at 1 piece when it has pieces, and lets the piece size (egg sizes) and volume form (banana slices / mashed) be picked; the food is saved to the library (serving 100 g, Health Canada's exact values, its weights and source) only when it goes into a meal (`MealPlanViewModel.saveDatabaseFood`, never twice). In Edit Entry Health Canada's values stay exact and follow a new serving until a macro wheel moves; then the food is marked "Based on Health Canada" (`FoodSource.edited`), as CNF's terms ask. Settings → About → Sources (`MealDataSourcesView`) carries the Open Government Licence – Canada credit and link, and the Mifflin–St Jeor citation. Health Canada's online CNF API serves the 2015 data and can't search: don't build on it.
- **Removed slot.** Set Meal Targets can be opened from a meal's own editor; if the meal count drops below that slot the editor shows a warning and refuses Save rather than dropping the meal.
- **Duo:** width ≥ 760 (open, wide) splits Meal Plans (list | selected meal), Set Meal Targets (steps | targets) and the editor (header | food cards); width ≥ 600 (open, tall) puts steps 2–3, meal targets and food cards in two columns. The editor uses system bars when bars are vertical or width is regular, else the drawn footer. Closed, the side column's clock draws over a sheet that spans it: `AddFoodSheet` reads the trailing safe-area inset before `forgeSheetSpansSideColumn()` and keeps its title row and tabs clear of it.
- **On target colour** is green `#6BE38F` (white on the green theme so the states never match); off target is `settings.fgColor`. A check or a signed number always goes with the colour. The check is Ryan's `IconCheckmark` (`CheckIcon`); the section chevrons are his `IconChevronUp` (`ChevronIcon`, rotated for down). His exported chevron SVG rendered blank (its transform rotated the shape about a point far outside the 36 × 20 box), so the asset is the same polygon redrawn; check any SVG he hands over by rendering it (`qlmanage -t`) before shipping it.

## Timer & Notification System

- Workout start countdown: 3s, skippable. `StartingCountdownView` signals via `onCompletion`.
- Rest panel (compact width): grows over the list to 80% of the window; its chevron (at the panel's bottom, or top-right in the header on small screens with custom bars, opposite the X) collapses it to header height (`isRestPanelCollapsed`, reset every rest) — a small ring + Up Next in the title block's place — so the list can be browsed mid-rest. The open Duo's list scrolls beside the pane/band likewise. Two separate locks: `isScrollViewDisabled` (tap → rest end) dims the checkboxes — a tap on one shakes the timer (`ShakeEffect`, counter-driven: the floating panel itself, else the collapsed row, pane or band) with an error haptic and a VoiceOver announcement, so they are not `.disabled`, which would swallow the tap — disables the ellipses, and makes names / set rows / Rest rows inert without fading them (`.disabled` fades plain buttons; they get `allowsHitTesting` plus guards in their actions for VoiceOver); `isListScrollLocked` stops scrolling only while the panel covers the list.
- Rest timer: 5–300s (default 60s). `BreakTimerView` uses `TimelineView(.periodic(from:by:))` (immune to parent re-renders, unlike `Timer.publish`) and counts down from the end date its parent passes in. The workout view schedules the `UNTimeIntervalNotificationTrigger` for the backgrounded alert once per rest (`BreakTimerView.scheduleRestNotification(after:)`).
- Foreground suppression: `AppDelegate.userNotificationCenter(_:willPresent:)` suppresses `"workoutCategory"` notifications while app is active.

**Critical races on natural break-timer expiry.** `dismissBreakTimerView(cancelPendingNotification:notifyWatch:)` — the natural-expiry path (`BreakTimerView.onExpired`) MUST pass BOTH `cancelPendingNotification: false` AND `notifyWatch: false`:
- `cancelPendingNotification: false` — otherwise the in-app timer cancels the iOS local notification at the exact moment iOS is delivering it. Bites hardest under Xcode debugger (keeps app alive in background → in-app timer keeps ticking and races system delivery).
- `notifyWatch: false` — otherwise the phone broadcasts `timerDismissed` to the watch at the same wall-clock instant the watch's own `Task.sleep` is about to fire its haptic; the watch's `timerDismissed` handler cancels the expiry task before the haptic plays. Result: silent expiry on the watch.

User-initiated dismiss paths (X button, finish/cancel) leave both flags `true` — they want the watch's `.counting` state cleared.

## Testing

- Framework: Swift Testing (`import Testing`, `@Test`, `#expect`). Not XCTest.
- Target: `ForgeTests/` (`PBXFileSystemSynchronizedRootGroup`).
- Suites: `ExerciseTests`, `PlanViewModelTests`, `CompletedWorkoutsViewModelTests`, `ValidationTests`, `WorkoutPlanFingerprintTests`, `SessionClientTests`, `MealTargetsCalculatorTests`, `MealPlanViewModelTests`, `FoodDatabaseTests` (loads the app's own CNF asset; the test host is Forge) and others — 231 cases in 12 suites as of 2026-12-13.
- Persistence isolation: test classes touching persistence are `final class` (init/deinit = setUp/tearDown). Each gets its own `UserDefaults(suiteName: "ForgeTests.\(UUID().uuidString)")`, removes domain in `deinit`.
- Mock data: `Forge/View Model/MockData.swift` exposes `mockWorkoutPlans` + `mockCompletedWorkouts` as module-internal globals. Tests use `@testable import Forge`.
- The shared `Forge.xcscheme`'s `TestAction` lists ForgeTests (added 2026-12-04), so `xcodebuild test -scheme Forge -destination …` runs the suite from the command line.
- **`-ForgeQA` launch argument (DEBUG only)** — `QALaunchOptions` overwrites the stored plans and history with the mock data and skips the notification and HealthKit prompts, so a UI test can drive a fresh simulator. It also seeds a planned meal day; add `-ForgeQAMealsEmpty` to start Meal Plans empty instead. Never pass it to an install that holds real data. Release ignores it.

## Subtle gotchas

- **`Timer.publish` in child views breaks when parents re-render frequently.** `WorkoutInProgressView` updates `elapsedSeconds` every second; children using `Timer.publish` get recreated and never fire. Use `TimelineView`.
- **`didSet` on `@Published` properties breaks `objectWillChange`** — compiler-generated setter bypasses property wrapper's `objectWillChange.send()`. Use a Combine `$prop.dropFirst().sink` subscriber for side effects (see `GlobalSettings.colorTheme`).
- **`navigationBarTitleTextColor` must force-update existing bars.** `UINavigationBar.appearance()` only applies to newly created bars. Extension in `CompletedWorkoutsView.swift` traverses all `UIWindowScene` windows on `.onChange(of: color)` and directly sets `standardAppearance`/`scrollEdgeAppearance`.
- **Multiple `Button`s in a single `List` row require `.buttonStyle(.borderless)`.** Without it, List treats the whole row as one tappable area and fires the last button's action regardless of tap location.
- **`UIScreen.main`** is now used only in the collab screens (`PlanSuggestionView`, `WorkoutWithFriendView`; Duo Part 2). Everything else sizes from its own container — see "iPhone Duo" above. Don't add new uses: on iPhone Duo the screen is not the window.
- **`activeExerciseIndex` is stale in `.add` mode.** `ExerciseEditorView.saveExercise()` gates `existingExercise` lookup on mode being `.edit`/`.log` — never trust `activeExerciseIndex` in `.add` mode.
- **Don't put workflow-critical `@StateObject`s on the `App` struct if any view's `onAppear` resets navigation flags.** Promoting `PlanViewModel` to `@StateObject` on `ForgeApp` caused Scene body to re-evaluate on every publish, popping the workout fullScreenCover every time a plan was tapped. Working pattern: inline `.environmentObject(PlanViewModel())` in `ForgeApp.body` + `@EnvironmentObject` in views. App-wide hooks like `.onOpenURL` attach to root *view*, not Scene.
- **`SessionClient.State` carries peerIds in the `.paired` case** — there is no independent `@Published peerIds`; the "connected without peers" illegal state is unrepresentable. Read via `sessionClient.isPaired`, pattern-match `case .paired(let ids) = state`, or use the `peerIds` computed accessor (returns `[]` in non-paired).
- **`Log.debug(_:)` is the project's logging channel** (`Forge/View Model/Log.swift`) — `@autoclosure` + `#if DEBUG`-guarded. Use it instead of `print` in the Forge target. `ForgeWatch` still uses bare `print`. For user-visible error surfaces, still use a banner / alert per "Fail Loud, Never Fake".
- **`LinearGradient`'s `startPoint`/`endPoint` are NOT animatable via `withAnimation`** — wrapping endpoint changes snaps to the final state. For continuously-animating gradients, drive phase from `TimelineView(.animation) { context in ... }` recomputing endpoints from wall-clock time.
- **`@FocusState` set during a present transition gets silently dropped.** Auto-focusing a TextField in a sheet/nav-pushed view's `.onAppear` requires a small delay (~0.4s).
- **`Charts` is imported only by `ExerciseProgressCard`** (Full History tab). Don't pull it into `ForgeWidgets` or `ForgeWatch`. `progressSeries`/`weightPR`/`repsPR` on `CompletedWorkoutsViewModel` exclude incomplete sets per "Fail Loud, Never Fake".

## Future development roadmap

- [ ] **Server upgrade: production deployment + background chat notifications** — Cloudflare Named Tunnel + launchd supervision + secrets baseline + server-side chat history + APNs push. Full plan in `server-upgrade-plan.md`.
- [~] **UI refactor: multi-iPhone-size support** — partial. Target SE 3rd gen → 17 Pro Max, portrait-only. Outstanding: replace `UIScreen.main` in the collab screens, verify `SetView` strikethrough alignment on small/large screens, break-timer panel still uses 80% of the window's height leaving excess space on Air / Pro Max.
- [~] **iPhone Duo redesign** — Part 1 (everything but Workout with a Friend) done and merged into `dev` 2026-12-12. Part 2: the collab screens (custom bars, chat panel, `UIScreen.main`). Design proposal: https://claude.ai/artifact/D59QzrCkJwFSKfXyZvPc18
- [x] **Plan identity layers + same-plan collab + progress history** — `lineageId`/`fingerprint`; collab same-plan detection + positional set sync + divergence sheet; per-exercise progress visualization in `HistoryView` Full History tab.
- [~] **Meal Plans** — built on branch `meal-plans` 2026-12-13 (targets, meals, food library with serving sizes, Duo layouts), tested in simulators; next: Ryan on his Duo, then merge into `dev`. Plan: `meal-plans-plan.md`. Health Canada food search on branch `food-database` (off `meal-plans`); next: barcode scanning (Ryan, 2026-12-13: "implement that afterwards").
- [ ] **Advanced UI / animation polish** — final pass before TestFlight.
- [ ] **TestFlight deployment**.
- [ ] **App Store submission**.

## Git usage

- Don't credit yourself as a co-author in commit messages.
- Don't run git commands unless explicitly asked. Git operations supporting an explicitly-requested task are fine.

## Error Handling Philosophy: Fail Loud, Never Fake

Prefer a visible failure over a silent fallback.

- Never silently swallow errors to keep things "working." Surface the error. Don't substitute placeholder data.
- Fallbacks are acceptable only when disclosed (banner, log warning, annotation).
- Design for debuggability, not cosmetic stability.

Priority order:
1. Works correctly with real data
2. Falls back visibly — clearly signals degraded mode
3. Fails with a clear error message
4. Silently degrades to look "fine" ← never do this

Never build automated testing that finds shortcuts to a pass result. Passed tests must be due to genuinely correct code.
