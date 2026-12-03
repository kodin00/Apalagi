import SwiftUI

struct ItemListView: View {
    @Bindable var store: ApalagiPresenter
    let kind: String

    private var isTodo: Bool { kind == "todo" }
    private var currentItems: [ApalagiItem] { isTodo ? store.todos : store.notes }
    private var completedItems: [ApalagiItem] { isTodo ? store.completed : [] }

    var body: some View {
        @Bindable var router = store.router
        NavigationStack {
            List {
                if currentItems.isEmpty && completedItems.isEmpty {
                    ContentUnavailableView {
                        Label(
                            store.searchText.isEmpty ? (isTodo ? "No Todos Yet" : "No Notes Yet") : "No Results",
                            systemImage: store.searchText.isEmpty ? (isTodo ? "checkmark.circle" : "note.text") : "magnifyingglass"
                        )
                    } description: {
                        Text(store.searchText.isEmpty
                             ? (isTodo ? "Add a todo to keep track of what’s next." : "Capture a thought or idea in a new note.")
                             : "Try a different search.")
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(currentItems) { item in
                        itemRow(item)
                    }

                    if !completedItems.isEmpty {
                        Section("Completed") {
                            ForEach(completedItems) { item in
                                itemRow(item)
                            }
                        }
                    }
                }
            }
            .refreshable { if isTodo { await store.sync() } }
            .navigationTitle(isTodo ? "Todos" : "Notes")
            .searchable(text: $store.searchText, prompt: "Search")
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
                Button {
                    store.router.create(kind: kind)
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color.accentColor, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isTodo ? "New Todo" : "New Note")
                .help(isTodo ? "New Todo" : "New Note")
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                .padding(16)
            }
            .sheet(item: $router.editingItem) { item in
                ItemEditor(item: item, isNew: store.isNew(item)) { updated in
                    store.save(updated)
                }
            }
        }
    }

    private func itemRow(_ item: ApalagiItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if isTodo {
                Button {
                    store.toggle(item)
                } label: {
                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isCompleted ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.isCompleted ? "Mark incomplete" : "Mark complete")
            }

            Button {
                store.router.edit(item)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.body)
                        .strikethrough(item.isCompleted)
                        .foregroundStyle(item.isCompleted ? .secondary : .primary)
                    if !item.notes.isEmpty {
                        Text(item.notes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { store.router.edit(item) }
            if isTodo {
                Button(item.isCompleted ? "Mark Incomplete" : "Mark Complete",
                       systemImage: item.isCompleted ? "circle" : "checkmark.circle") {
                    store.toggle(item)
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                store.delete(item)
            }
        }
        #if os(iOS)
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
                store.delete(item)
            }
        }
        #endif
    }
}
