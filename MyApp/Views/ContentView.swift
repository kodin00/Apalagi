import SwiftUI
#if os(macOS)
import AppKit
#endif

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var store: ApalagiPresenter

    var body: some View {
        TabView {
            ItemListView(store: store, kind: "todo")
                .tabItem { Label("Todos", systemImage: "checklist") }

            ItemListView(store: store, kind: "note")
                .tabItem { Label("Notes", systemImage: "note.text") }

            store.router.settingsView(presenter: store)
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(.accentColor)
        .onAppear { store.scheduleSync() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.scheduleSync() }
        }
    }
}
