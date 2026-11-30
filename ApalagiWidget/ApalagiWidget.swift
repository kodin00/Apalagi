import WidgetKit
import SwiftUI

struct TodoEntry: TimelineEntry {
    let date: Date
    let titles: [String]
}

struct TodoProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodoEntry {
        TodoEntry(date: .now, titles: ["Plan your day", "Make something good", "Take a little break"])
    }

    func getSnapshot(in context: Context, completion: @escaping (TodoEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodoEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .after(.now.addingTimeInterval(900))))
    }

    private func entry() -> TodoEntry {
        TodoEntry(date: .now, titles: UserDefaults(suiteName: "group.com.kodin.Apalagi")?
            .stringArray(forKey: "todoTitles") ?? [])
    }
}

struct TodoWidgetView: View {
    let entry: TodoEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if entry.titles.isEmpty {
                Spacer(minLength: 0)
                Label("All clear", systemImage: "checkmark.circle")
                    .font(.title3.weight(.semibold))
                Text("A little room for what's next.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(entry.titles.prefix(family == .systemLarge ? 8 : 3).enumerated()), id: \.offset) { _, title in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "circle").foregroundStyle(.tint)
                        Text(title).lineLimit(1)
                    }
                    .font(.subheadline)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.background, for: .widget)
    }
}

struct ApalagiWidget: Widget {
    let kind = "ApalagiTodos"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TodoProvider()) { entry in
            TodoWidgetView(entry: entry)
        }
        .configurationDisplayName("Apalagi")
        .description("Keep your next todos close at hand.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
