import SwiftUI

@main
struct FormaApp: App {
    @StateObject var store = AppStore()
    @StateObject var chat = ChatStore()
    @StateObject var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(chat)
                .environmentObject(router)
                .tint(.green)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.scenePhase) var scenePhase

    var body: some View {
        TabView(selection: $router.tab) {
            DiaryView()
                .tabItem { Label("Щоденник", systemImage: "fork.knife") }
                .tag(AppTab.diary)
            WorkoutHomeView()
                .tabItem { Label("Тренування", systemImage: "dumbbell") }
                .tag(AppTab.workouts)
            ProgressHomeView()
                .tabItem { Label("Прогрес", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.progress)
            ChatView()
                .tabItem { Label("Помічник", systemImage: "sparkles") }
                .tag(AppTab.chat)
            ProfileView()
                .tabItem { Label("Профіль", systemImage: "person.crop.circle") }
                .tag(AppTab.profile)
        }
        .minimizingTabBar()
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { store.saveNow() }
        }
    }
}
