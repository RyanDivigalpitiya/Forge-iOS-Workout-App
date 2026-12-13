import Foundation

/// QA-only launch switches, read once at launch. In Release `isActive` is
/// always false and nothing is seeded.
///
/// `-ForgeQA` replaces the stored plans and history with the mock data
/// and skips the notification and HealthKit permission prompts, so a UI
/// test can drive a fresh simulator (the iPhone Duo QA runner uses it).
/// Add `-ForgeQAMealsEmpty` to start Meal Plans empty instead of seeded.
/// It overwrites the "workoutPlans", "completedWorkouts" and meal-plan keys: never
/// pass it to an install that holds real data.
enum QALaunchOptions {
    #if DEBUG
    static let isActive = ProcessInfo.processInfo.arguments.contains("-ForgeQA")
    #else
    static let isActive = false
    #endif

    static func seedMockDataIfRequested() {
        #if DEBUG
        guard isActive else { return }
        let defaults = UserDefaults.standard
        do {
            defaults.set(try JSONEncoder().encode(mockWorkoutPlans), forKey: "workoutPlans")
            defaults.set(try JSONEncoder().encode(mockCompletedWorkoutsLong), forKey: "completedWorkouts")
            if ProcessInfo.processInfo.arguments.contains("-ForgeQAMealsEmpty") {
                // First-visit Meal Plans: no targets, no meals, no saved foods or meals.
                for key in [MealPlanViewModel.targetsKey, MealPlanViewModel.planKey, MealPlanViewModel.libraryKey,
                            MealPlanViewModel.savedMealsKey] {
                    defaults.removeObject(forKey: key)
                }
            } else {
                MealPlanViewModel.seedMock(into: defaults)
            }
            Log.debug("[Forge] -ForgeQA: seeded mock plans and history")
        } catch {
            Log.debug("[Forge] -ForgeQA: could not encode the mock data: \(error)")
        }
        #endif
    }
}
