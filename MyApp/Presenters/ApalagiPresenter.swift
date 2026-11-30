import Foundation
import Observation

/// Presentation state shared by the SwiftUI screens and the native menu.
@MainActor
@Observable
final class ApalagiPresenter {
    private let interactor: ApalagiInteractor
    let router: ApalagiRouter
    var searchText = ""

    init(interactor: ApalagiInteractor, router: ApalagiRouter) {
        self.interactor = interactor
        self.router = router
    }

    var items: [ApalagiItem] { interactor.items }
    private var visibleItems: [ApalagiItem] {
        items.filter {
            !$0.deleted && (searchText.isEmpty ||
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                $0.notes.localizedCaseInsensitiveContains(searchText))
        }.sorted { $0.updatedAt > $1.updatedAt }
    }
    var todos: [ApalagiItem] { visibleItems.filter { $0.kind == "todo" && !$0.isCompleted } }
    var notes: [ApalagiItem] { visibleItems.filter { $0.kind == "note" } }
    var completed: [ApalagiItem] { visibleItems.filter { $0.kind == "todo" && $0.isCompleted } }
    var remainingTasks: [ApalagiItem] {
        items.filter { !$0.deleted && $0.kind == "todo" && !$0.isCompleted }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
    var completedTasks: [ApalagiItem] {
        items.filter { !$0.deleted && $0.kind == "todo" && $0.isCompleted }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
    var totalTaskCount: Int { items.filter { !$0.deleted && $0.kind == "todo" }.count }
    var completedTaskCount: Int { items.filter { !$0.deleted && $0.kind == "todo" && $0.isCompleted }.count }
    var syncEnabled: Bool {
        get { interactor.syncEnabled }
        set { interactor.syncEnabled = newValue }
    }
    var workerURL: String {
        get { interactor.workerURL }
        set { interactor.workerURL = newValue }
    }
    var token: String {
        get { interactor.token }
        set { interactor.token = newValue }
    }
    var syncSecret: String {
        get { interactor.syncSecret }
        set { interactor.syncSecret = newValue }
    }
    var syncing: Bool { interactor.syncing }
    var status: String { interactor.status }
    var lastSynced: Date? { interactor.lastSynced }

    func save(_ item: ApalagiItem) { interactor.save(item) }
    func toggle(_ item: ApalagiItem) { interactor.toggle(item) }
    func delete(_ item: ApalagiItem) { interactor.delete(item) }
    func scheduleSync() { interactor.scheduleSync() }
    func sync() async { await interactor.sync() }
    func isNew(_ item: ApalagiItem) -> Bool { !items.contains { $0.id == item.id } }
}
