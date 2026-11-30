import Foundation

struct ApalagiItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var isCompleted: Bool = false
    var kind: String = "todo"
    var updatedAt: Date = Date()
    var deleted: Bool = false
}

struct SyncEnvelope: Codable {
    var items: [ApalagiItem]
}
