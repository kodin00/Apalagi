import SwiftUI
import Observation

/// Owns navigation state; views render routes and forward user actions.
@MainActor
@Observable
final class ApalagiRouter {
    var editingItem: ApalagiItem?

    func create(kind: String) {
        editingItem = ApalagiItem(kind: kind)
    }

    func edit(_ item: ApalagiItem) {
        editingItem = item
    }

    func closeEditor() {
        editingItem = nil
    }

    func settingsView(presenter: ApalagiPresenter) -> some View {
        SettingsView(store: presenter)
    }
}

/// Composition root for the VIPER components. Each app instance has one module.
@MainActor
enum ApalagiModule {
    static func makePresenter() -> ApalagiPresenter {
        ApalagiPresenter(interactor: ApalagiInteractor(), router: ApalagiRouter())
    }
}
