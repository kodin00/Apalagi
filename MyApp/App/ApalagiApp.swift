import SwiftUI

@main
struct ApalagiApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MenuBarController.self) private var menuBarController
    #else
    @State private var store = ApalagiModule.makePresenter()
    #endif

    var body: some Scene {
        #if os(macOS)
        Settings { EmptyView() }
        #else
        WindowGroup {
            ContentView(store: store)
        }
        #endif
    }
}
