import Foundation
import Testing
@testable import Forge

/// Covers PlanViewModel's pure functions (`calculateWorkoutDuration`,
/// `isThereNonZeroDecimal`), persistence round-trips via an injected
/// UserDefaults, and the mutation helpers (`movePlan`, `deletePlan`,
/// `moveExercise`, `deleteExercise`).
///
/// This is a `final class` (not `struct`) so `deinit` can clean up the
/// isolated UserDefaults suite after each test. Swift Testing creates a
/// fresh instance per `@Test`, so `init` + `deinit` act like setUp/tearDown.
final class PlanViewModelTests {

    let suiteName: String
    let testDefaults: UserDefaults

    init() {
        suiteName = "ForgeTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: suiteName)!
    }

    deinit {
        testDefaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - calculateWorkoutDuration

    @Test func calculateWorkoutDurationEmptyPlanReturnsZero() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let plan = WorkoutPlan(name: "Empty", exercises: [])
        #expect(vm.calculateWorkoutDuration(for: plan) == 0)
    }

    @Test func calculateWorkoutDurationExerciseWithNoSetsReturnsZero() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let exercise = Exercise(name: "Empty", sets: [])
        let plan = WorkoutPlan(name: "Only Empty Exercise", exercises: [exercise])
        // Filter removes the exercise → guard triggers → returns 0.
        #expect(vm.calculateWorkoutDuration(for: plan) == 0)
    }

    @Test func calculateWorkoutDurationSingleSetOneExercise() {
        // Algorithm: 300s setup + (12*3 + 60) exerciseTime + 300 - 60
        //           = 300 + 96 + 240 = 636s = 10 min (Int division).
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let set = Set(weight: 100, reps: 12, tillFailure: false, completed: false)
        let exercise = Exercise(name: "Bench", sets: [set])
        let plan = WorkoutPlan(name: "Test", exercises: [exercise])
        #expect(vm.calculateWorkoutDuration(for: plan) == 10)
    }

    @Test func calculateWorkoutDurationThreeSetsOneExercise() {
        // 300 + (3 * (10*3 + 60)) + 300 - 60 = 300 + 270 + 240 = 810s = 13 min.
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let sets = Array(repeating: Set(weight: 100, reps: 10, tillFailure: false, completed: false), count: 3)
        let exercise = Exercise(name: "Squat", sets: sets)
        let plan = WorkoutPlan(name: "Test", exercises: [exercise])
        #expect(vm.calculateWorkoutDuration(for: plan) == 13)
    }

    @Test func calculateWorkoutDurationFiltersEmptyExercises() {
        // A plan with one exercise that has sets and one empty exercise should
        // produce the same result as a plan with just the non-empty exercise.
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let realExercise = Exercise(
            name: "Real",
            sets: [Set(weight: 100, reps: 12, tillFailure: false, completed: false)]
        )
        let emptyExercise = Exercise(name: "Empty", sets: [])

        let fullPlan = WorkoutPlan(name: "Full", exercises: [realExercise, emptyExercise])
        let filteredPlan = WorkoutPlan(name: "Filtered", exercises: [realExercise])

        #expect(vm.calculateWorkoutDuration(for: fullPlan) == vm.calculateWorkoutDuration(for: filteredPlan))
    }

    // MARK: - isThereNonZeroDecimal

    @Test func isThereNonZeroDecimalIntegerValue() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        #expect(vm.isThereNonZeroDecimal(in: 10.0) == "10")
    }

    @Test func isThereNonZeroDecimalHalfValue() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        #expect(vm.isThereNonZeroDecimal(in: 10.5) == "10.5")
    }

    @Test func isThereNonZeroDecimalZero() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        #expect(vm.isThereNonZeroDecimal(in: 0.0) == "0")
    }

    // MARK: - Persistence round-trip

    @Test func saveAndLoadPlansRoundTrip() {
        // NOTE: all persistence tests inject `testDefaults` so they never
        // touch UserDefaults.standard. Fresh per-test suite via init()/deinit().
        let vm = PlanViewModel(mockPlans: mockWorkoutPlans, userDefaults: testDefaults)
        vm.savePlans()

        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.count == mockWorkoutPlans.count)
        #expect(reloaded.workoutPlans.map(\.name) == mockWorkoutPlans.map(\.name))
        #expect(reloaded.workoutPlans.first?.exercises.count == mockWorkoutPlans.first?.exercises.count)
    }

    @Test func saveAndLoadPlansPreservesBreakDurations() {
        var exercise = Exercise(
            name: "Bench Press",
            sets: [
                Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false),
                Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false),
                Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)
            ]
        )
        exercise.breakDurations = [75, 120]
        let plan = WorkoutPlan(name: "Custom Rests", exercises: [exercise])

        let vm = PlanViewModel(mockPlans: [plan], userDefaults: testDefaults)
        vm.savePlans()

        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.first?.exercises.first?.breakDurations == [75, 120])
    }

    @Test func legacyPlansDecodeWithNilBreakDurations() {
        // A plan persisted before the breakDurations field existed must
        // decode cleanly. PlanViewModel.init then runs the migration which
        // backfills concrete per-exercise arrays — without that, every
        // legacy exercise would share the global default and edits would
        // appear to "propagate" between exercises.
        let json = """
        [
          {
            "id": "11111111-1111-1111-1111-111111111111",
            "name": "Legacy",
            "exercises": [
              {
                "id": "22222222-2222-2222-2222-222222222222",
                "name": "Bench Press",
                "sets": [
                  {
                    "id": "33333333-3333-3333-3333-333333333333",
                    "weight": 100,
                    "reps": 10,
                    "tillFailure": false,
                    "completed": false
                  },
                  {
                    "id": "44444444-4444-4444-4444-444444444444",
                    "weight": 100,
                    "reps": 10,
                    "tillFailure": false,
                    "completed": false
                  },
                  {
                    "id": "55555555-5555-5555-5555-555555555555",
                    "weight": 100,
                    "reps": 10,
                    "tillFailure": false,
                    "completed": false
                  }
                ],
                "areSetsUnique": false,
                "completed": false
              }
            ]
          }
        ]
        """
        testDefaults.set(Data(json.utf8), forKey: "workoutPlans")

        let vm = PlanViewModel(userDefaults: testDefaults)

        #expect(vm.workoutPlans.count == 1)
        // Migration backfills (sets.count - 1) entries seeded from the
        // current global default.
        let durations = vm.workoutPlans.first?.exercises.first?.breakDurations
        #expect(durations?.count == 2)
        #expect(durations?.allSatisfy { $0 == GlobalSettings.shared.breakDuration } == true)
    }

    @Test func breakDurationsMigrationIsIdempotent() {
        // After the first load migrates a legacy plan, a subsequent load
        // must not touch already-populated exercises (e.g. an exercise the
        // user has since saved with custom values).
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false),
                   Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        var plan = WorkoutPlan(name: "P", exercises: [exercise])
        plan.exercises[0].breakDurations = [123]   // user-specified value

        let vm = PlanViewModel(mockPlans: [plan], userDefaults: testDefaults)
        vm.savePlans()

        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.first?.exercises.first?.breakDurations == [123])
    }

    @Test func loadPlansFromEmptyDefaultsReturnsEmpty() {
        let vm = PlanViewModel(userDefaults: testDefaults)
        #expect(vm.workoutPlans.isEmpty)
    }

    // MARK: - movePlan / deletePlan

    @Test func movePlanReordersAndPersists() {
        let vm = PlanViewModel(mockPlans: mockWorkoutPlans, userDefaults: testDefaults)
        let originalFirstName = vm.workoutPlans[0].name

        // Move index 0 to the end (IndexSet(integer: 0), toOffset: 3).
        vm.movePlan(from: IndexSet(integer: 0), to: 3)

        #expect(vm.workoutPlans.last?.name == originalFirstName)

        // Verify the move persisted via a fresh VM reading the same defaults.
        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.last?.name == originalFirstName)
    }

    @Test func deletePlanRemovesAndPersists() {
        let vm = PlanViewModel(mockPlans: mockWorkoutPlans, userDefaults: testDefaults)
        let originalCount = vm.workoutPlans.count
        let nameToDelete = vm.workoutPlans[1].name

        vm.deletePlan(at: IndexSet(integer: 1))

        #expect(vm.workoutPlans.count == originalCount - 1)
        #expect(vm.workoutPlans.contains(where: { $0.name == nameToDelete }) == false)

        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.count == originalCount - 1)
    }

    // MARK: - moveExercise / deleteExercise

    @Test func moveExerciseReordersActivePlan() {
        let vm = PlanViewModel(mockPlans: mockWorkoutPlans, userDefaults: testDefaults)
        // init(mockPlans:) sets activePlan to mockPlans.first
        let originalFirstName = vm.activePlan.exercises[0].name
        let exerciseCount = vm.activePlan.exercises.count

        vm.moveExercise(from: IndexSet(integer: 0), to: exerciseCount)

        #expect(vm.activePlan.exercises.last?.name == originalFirstName)
    }

    @Test func deleteExerciseRemovesFromActivePlan() {
        let vm = PlanViewModel(mockPlans: mockWorkoutPlans, userDefaults: testDefaults)
        let originalCount = vm.activePlan.exercises.count

        vm.deleteExercise(at: IndexSet(integer: 0))

        #expect(vm.activePlan.exercises.count == originalCount - 1)
    }

    // MARK: - importPlan

    @Test func importPlanStripsCompletionState() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let sets = [
            Set(weight: 100, reps: 10, tillFailure: false, completed: true),
            Set(weight: 100, reps: 10, tillFailure: false, completed: true),
        ]
        let exercise = Exercise(name: "Bench", sets: sets)
        var plan = WorkoutPlan(name: "Shared", exercises: [exercise])
        plan.lastCompleted = Date()

        vm.importPlan(plan)

        let imported = vm.workoutPlans[0]
        #expect(imported.lastCompleted == nil)
        #expect(imported.exercises[0].sets.allSatisfy { $0.completed == false })
        #expect(imported.exercises[0].completed == false)
    }

    @Test func importPlanSuffixesOnNameCollision() {
        let existing = WorkoutPlan(name: "Push Day", exercises: [])
        let vm = PlanViewModel(mockPlans: [existing], userDefaults: testDefaults)
        let incoming = WorkoutPlan(name: "Push Day", exercises: [])

        vm.importPlan(incoming)
        #expect(vm.workoutPlans.map(\.name) == ["Push Day", "Push Day (Imported)"])

        vm.importPlan(WorkoutPlan(name: "Push Day", exercises: []))
        #expect(vm.workoutPlans.map(\.name).last == "Push Day (Imported) 2")
    }

    @Test func importPlanKeepsOriginalNameWhenNoCollision() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let plan = WorkoutPlan(name: "Leg Day", exercises: [])

        vm.importPlan(plan)

        #expect(vm.workoutPlans.first?.name == "Leg Day")
    }

    @Test func importPlanPersistsAcrossReload() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        vm.importPlan(WorkoutPlan(name: "Shared", exercises: []))

        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.first?.name == "Shared")
    }

    @Test func importPlanPreservesIncomingLineageId() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        var incoming = WorkoutPlan(name: "Shared", exercises: [])
        let originalLineage = UUID()
        incoming.lineageId = originalLineage

        vm.importPlan(incoming)

        #expect(vm.workoutPlans.first?.lineageId == originalLineage)
    }

    @Test func importPlanMintsLineageIdWhenIncomingHasNone() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        var incoming = WorkoutPlan(name: "Shared", exercises: [])
        incoming.lineageId = nil

        vm.importPlan(incoming)

        #expect(vm.workoutPlans.first?.lineageId != nil)
    }

    @Test func importPlanRefreshesFingerprintToMatchSanitizedStructure() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        let plan = WorkoutPlan(name: "Shared", exercises: [exercise])
        let expectedFingerprint = WorkoutPlan.computeFingerprint(for: [exercise])

        vm.importPlan(plan)

        #expect(vm.workoutPlans.first?.fingerprint == expectedFingerprint)
    }

    // MARK: - importPlans (batch)

    @Test func importPlansAppendsEachAndPersistsOnce() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let exA = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        let exB = Exercise(
            name: "Squat",
            sets: [Forge.Set(weight: 200, reps: 5, tillFailure: false, completed: false)]
        )
        let planA = WorkoutPlan(name: "Push", exercises: [exA])
        let planB = WorkoutPlan(name: "Legs", exercises: [exB])

        vm.importPlans([planA, planB])

        #expect(vm.workoutPlans.count == 2)
        #expect(vm.workoutPlans.map(\.name) == ["Push", "Legs"])
        #expect(vm.lastBatchImportCount == 2)

        // Reload via a fresh VM to confirm savePlans was actually called.
        let reloaded = PlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.workoutPlans.count == 2)
        #expect(reloaded.workoutPlans.map(\.name) == ["Push", "Legs"])
    }

    @Test func importPlansAutoSuffixesNameCollisions() {
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        // Pre-seed an existing "Push Day" plan so the first incoming
        // "Push Day" collides with it, the second collides with both.
        let existing = WorkoutPlan(name: "Push Day", exercises: [exercise])
        let vm = PlanViewModel(mockPlans: [existing], userDefaults: testDefaults)

        let incomingA = WorkoutPlan(name: "Push Day", exercises: [exercise])
        let incomingB = WorkoutPlan(name: "Push Day", exercises: [exercise])
        vm.importPlans([incomingA, incomingB])

        #expect(vm.workoutPlans.count == 3)
        let names = vm.workoutPlans.map(\.name)
        #expect(names[0] == "Push Day")
        // uniqueName(for:) uses the same scheme as single imports:
        // "(Imported)" for the first collision, then "(Imported) 2".
        #expect(names.contains("Push Day (Imported)"))
        #expect(names.contains("Push Day (Imported) 2"))
    }

    @Test func importPlansPreservesIncomingLineageIds() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        let lid1 = UUID()
        let lid2 = UUID()
        var planA = WorkoutPlan(name: "A", exercises: [exercise])
        planA.lineageId = lid1
        var planB = WorkoutPlan(name: "B", exercises: [exercise])
        planB.lineageId = lid2

        vm.importPlans([planA, planB])

        #expect(vm.workoutPlans[0].lineageId == lid1)
        #expect(vm.workoutPlans[1].lineageId == lid2)
    }

    @Test func importPlansEmptyArrayIsNoOp() {
        let vm = PlanViewModel(mockPlans: [], userDefaults: testDefaults)
        vm.importPlans([])
        #expect(vm.workoutPlans.isEmpty)
        #expect(vm.lastBatchImportCount == nil)
    }

    // MARK: - Migration (lineageId / fingerprint backfill)

    /// Test-only mirror used to encode plan blobs that lack the new identity
    /// fields, simulating data persisted by an older app version. Decoding
    /// back into the real `WorkoutPlan` (which has optional fields) leaves
    /// both nil — exactly the state the migration handles.
    private struct LegacyPlanBlob: Encodable {
        let id: UUID
        let name: String
        let exercises: [Exercise]
        let lastCompleted: Date?
    }

    private func seedLegacyPlans(_ plans: [LegacyPlanBlob]) {
        let data = try! JSONEncoder().encode(plans)
        testDefaults.set(data, forKey: "workoutPlans")
    }

    @Test func migrationBackfillsLineageIdAndFingerprintOnLoad() {
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        seedLegacyPlans([
            LegacyPlanBlob(id: UUID(), name: "Push Day", exercises: [exercise], lastCompleted: nil),
            LegacyPlanBlob(id: UUID(), name: "Pull Day", exercises: [exercise], lastCompleted: nil),
        ])

        let vm = PlanViewModel(userDefaults: testDefaults)

        #expect(vm.workoutPlans.count == 2)
        for plan in vm.workoutPlans {
            #expect(plan.lineageId != nil)
            #expect(plan.fingerprint != nil)
            // Each migrated plan's fingerprint should match what
            // computeFingerprint produces for its exercises — proves the
            // migration ran refreshFingerprint, not just defaulted to "".
            #expect(plan.fingerprint == WorkoutPlan.computeFingerprint(for: plan.exercises))
        }
        // Each plan gets its own freshly-minted lineageId (no accidental
        // shared-pointer issue).
        #expect(vm.workoutPlans[0].lineageId != vm.workoutPlans[1].lineageId)
    }

    @Test func migrationIsIdempotent() {
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        seedLegacyPlans([
            LegacyPlanBlob(id: UUID(), name: "Push Day", exercises: [exercise], lastCompleted: nil),
        ])

        // First load → migration runs, persists.
        let vm1 = PlanViewModel(userDefaults: testDefaults)
        let firstLineage = vm1.workoutPlans[0].lineageId
        let firstFingerprint = vm1.workoutPlans[0].fingerprint
        let blobAfterFirst = testDefaults.data(forKey: "workoutPlans")

        // Second load → all fields already present, migration should detect
        // no work to do; UserDefaults blob byte-identical.
        let vm2 = PlanViewModel(userDefaults: testDefaults)
        let blobAfterSecond = testDefaults.data(forKey: "workoutPlans")

        #expect(vm2.workoutPlans[0].lineageId == firstLineage)
        #expect(vm2.workoutPlans[0].fingerprint == firstFingerprint)
        #expect(blobAfterFirst == blobAfterSecond)
    }

    // MARK: - findMatch (Phase C same-plan detection)

    @Test func findMatchReturnsFingerprintMatchWhenFingerprintCoincides() {
        let bench = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        let plan = WorkoutPlan(name: "Push Day", exercises: [bench])
        let vm = PlanViewModel(mockPlans: [plan], userDefaults: testDefaults)

        // Suggester sends a different name + lineageId, but identical
        // structure → fingerprint coincides because it's content-derived.
        let suggesterFingerprint = WorkoutPlan.computeFingerprint(for: [bench])
        let result = vm.findMatch(forFingerprint: suggesterFingerprint, lineageId: UUID())

        guard case .fingerprintMatch(let matched, let idx) = result else {
            Issue.record("Expected .fingerprintMatch, got \(result)")
            return
        }
        #expect(matched.id == plan.id)
        #expect(idx == 0)
    }

    @Test func findMatchReturnsLineageMatchWhenOnlyLineageCoincides() {
        let lineage = UUID()
        var plan = WorkoutPlan(
            name: "Push Day",
            exercises: [Exercise(
                name: "Bench Press",
                sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
            )]
        )
        plan.lineageId = lineage
        let vm = PlanViewModel(mockPlans: [plan], userDefaults: testDefaults)

        // Different fingerprint (different exercise count) but same lineage.
        let result = vm.findMatch(
            forFingerprint: "different-fingerprint",
            lineageId: lineage
        )

        guard case .lineageMatch(let matched, let idx) = result else {
            Issue.record("Expected .lineageMatch, got \(result)")
            return
        }
        #expect(matched.id == plan.id)
        #expect(idx == 0)
    }

    @Test func findMatchReturnsNoneWhenNeitherCoincides() {
        let plan = WorkoutPlan(
            name: "Push Day",
            exercises: [Exercise(
                name: "Bench Press",
                sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
            )]
        )
        let vm = PlanViewModel(mockPlans: [plan], userDefaults: testDefaults)

        let result = vm.findMatch(
            forFingerprint: "totally-different-hash",
            lineageId: UUID()
        )

        guard case .none = result else {
            Issue.record("Expected .none, got \(result)")
            return
        }
    }

    @Test func findMatchPrioritizesFingerprintOverLineage() {
        // Seed two plans:
        // - planA: lineage L_A, structure F1
        // - planB: lineage L_B, structure F2 (different from F1)
        // Then query with fingerprint=F2 and lineageId=L_A. The prioritization
        // rule says: fingerprint match wins, even though lineage matches a
        // different plan.
        let benchExercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        let benchAndCurl = [
            benchExercise,
            Exercise(
                name: "Bicep Curl",
                sets: [Forge.Set(weight: 30, reps: 12, tillFailure: false, completed: false)]
            )
        ]
        var planA = WorkoutPlan(name: "Push Day A", exercises: [benchExercise])
        planA.lineageId = UUID()
        var planB = WorkoutPlan(name: "Push Day B", exercises: benchAndCurl)
        planB.lineageId = UUID()
        let vm = PlanViewModel(mockPlans: [planA, planB], userDefaults: testDefaults)

        let result = vm.findMatch(
            forFingerprint: planB.fingerprint,
            lineageId: planA.lineageId
        )

        guard case .fingerprintMatch(let matched, let idx) = result else {
            Issue.record("Expected .fingerprintMatch (priority over lineage), got \(result)")
            return
        }
        #expect(matched.id == planB.id)
        #expect(idx == 1)
    }

    @Test func roundTripPreservesLineageAndFingerprint() {
        let exercise = Exercise(
            name: "Bench Press",
            sets: [Forge.Set(weight: 100, reps: 10, tillFailure: false, completed: false)]
        )
        let plan = WorkoutPlan(name: "Shared", exercises: [exercise])
        let originalLineage = plan.lineageId
        let originalFingerprint = plan.fingerprint

        let vm = PlanViewModel(mockPlans: [plan], userDefaults: testDefaults)
        vm.savePlans()
        let reloaded = PlanViewModel(userDefaults: testDefaults)

        #expect(reloaded.workoutPlans[0].lineageId == originalLineage)
        #expect(reloaded.workoutPlans[0].fingerprint == originalFingerprint)
    }
}
