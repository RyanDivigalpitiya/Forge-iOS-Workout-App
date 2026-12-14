import SwiftUI

@main
struct ForgeApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var healthManager = WorkoutHealthManager()

    init() {
        QALaunchOptions.seedMockDataIfRequested()

        if !QALaunchOptions.isActive {
            let center = UNUserNotificationCenter.current()
            center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                if let error = error {
                    Log.debug("[Forge] Notification authorization error: \(error)")
                }
                Log.debug("[Forge] Notification permissions \(granted ? "granted" : "denied")")
            }
        }

        PhoneSessionManager.shared.activateSession()
    }

    var body: some Scene {
        WindowGroup {
            CompletedWorkoutsView()
                .environmentObject(CompletedWorkoutsViewModel())
                .environmentObject(PlanViewModel())
                .environmentObject(ExerciseViewModel())
                .environmentObject(BodyWeightViewModel())
                .environmentObject(ProgressPhotosViewModel())
                .environmentObject(MealPlanViewModel())
                .environmentObject(healthManager)
                .environmentObject(GlobalSettings.shared)
                .environment(\.colorScheme, .dark)
                .onAppear {
                    if !QALaunchOptions.isActive {
                        healthManager.requestAuthorization()
                    }
                }
        }
    }
}
