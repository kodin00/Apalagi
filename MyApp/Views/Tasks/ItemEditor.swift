import SwiftUI

struct ItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: ApalagiItem
    let isNew: Bool
    let onSave: (ApalagiItem) -> Void

    init(item: ApalagiItem, isNew: Bool, onSave: @escaping (ApalagiItem) -> Void) {
        _item = State(initialValue: item)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField(item.kind == "todo" ? "What needs doing?" : "Note title", text: $item.title)
                }
                Section("Notes") {
                    TextEditor(text: $item.notes)
                        .frame(minHeight: 150)
                }
            }
            .navigationTitle(isNew ? (item.kind == "todo" ? "New Todo" : "New Note") : "Edit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(item)
                        dismiss()
                    }
                    .disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (item.kind == "todo" && item.title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > 160))
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 340, minHeight: 360)
        #endif
    }
}
