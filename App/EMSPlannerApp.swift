import SwiftUI

@main
struct EMSPlannerApp: App {
    @StateObject private var store: Store
    @Environment(\.scenePhase) private var scene

    init() {
        #if DEBUG
        if let demo = Demo.requested {
            _store = StateObject(wrappedValue: demo)
            return
        }
        #endif
        Notifier.shared.setUp()
        _store = StateObject(wrappedValue: Store.shared)
    }
    var body: some Scene {
        WindowGroup {
            root
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian"))
                .environment(\.calendar, Cal.g)
                .preferredColorScheme(.dark)
                .tint(Theme.redText)
        }
        .onChange(of: scene) { _, phase in
            if phase == .active { store.begin() }
            if phase == .background { store.flush() }
        }
    }
    @ViewBuilder private var root: some View {
        #if DEBUG
        if store.isDemo { DemoRoot() } else { ContentView() }
        #else
        ContentView()
        #endif
    }
}
