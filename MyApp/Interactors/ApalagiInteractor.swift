import Foundation
import CryptoKit
import Observation
import Security
import WidgetKit

@MainActor
@Observable
final class ApalagiInteractor {
    private(set) var items: [ApalagiItem] = []
    var syncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(syncEnabled, forKey: "syncEnabled")
            scheduleSync()
        }
    }
    var workerURL: String {
        didSet {
            UserDefaults.standard.set(workerURL, forKey: "workerURL")
            scheduleSync()
        }
    }
    var token: String {
        didSet {
            do {
                try TokenVault.save(token)
                scheduleSync()
            }
            catch { status = "Could not save your access token: \(error.localizedDescription)" }
        }
    }
    private(set) var syncing = false
    var status = ""
    var lastSynced: Date?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?
    @ObservationIgnored private var completedTaskCleanup: Task<Void, Never>?
    private var revision = 0
    private let fileURL: URL
    private var syncRecords: [String: [UUID: TodoRecord]] = [:]
    private var syncFileURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("todo-sync.json") }

    init() {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("Apalagi", isDirectory: true)
        fileURL = directory.appendingPathComponent("items.json")
        syncEnabled = UserDefaults.standard.bool(forKey: "syncEnabled")
        workerURL = UserDefaults.standard.string(forKey: "workerURL") ?? "https://todo.addinsatria.com"
        token = TokenVault.load()
        lastSynced = UserDefaults.standard.object(forKey: "lastSynced") as? Date
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                items = try JSONDecoder().decode([ApalagiItem].self, from: Data(contentsOf: fileURL))
            }
        } catch {
            status = "Could not read saved items: \(error.localizedDescription)"
        }
        if FileManager.default.fileExists(atPath: syncFileURL.path) {
            do {
                syncRecords = try JSONDecoder().decode([String: [UUID: TodoRecord]].self, from: Data(contentsOf: syncFileURL))
            } catch {
                // Do not upload tasks with lost server identities.
                status = "Could not read sync history: \(error.localizedDescription)"
                syncEnabled = false
            }
        }
        updateWidget()
        completedTaskCleanup = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(600)) }
                catch { return }
                guard let self else { return }
                self.clearCompletedTasks()
            }
        }
    }

    deinit {
        completedTaskCleanup?.cancel()
    }

    private func clearCompletedTasks() {
        let now = Date()
        var changed = false
        for index in items.indices where !items[index].deleted &&
            items[index].kind == "todo" && items[index].isCompleted {
            // Preserve deletion timestamps so sync cannot restore cleaned-up tasks.
            items[index].deleted = true
            items[index].updatedAt = now
            changed = true
        }
        guard changed else { return }
        persist()
        revision += 1
        scheduleSync()
    }

    func save(_ item: ApalagiItem) {
        var updated = item
        updated.title = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.title.isEmpty else { return }
        guard updated.kind != "todo" || updated.title.unicodeScalars.count <= 160 else {
            status = "Todo titles can contain at most 160 characters."
            return
        }
        updated.updatedAt = Date()
        if let index = items.firstIndex(where: { $0.id == updated.id }) {
            items[index] = updated
        } else {
            items.append(updated)
        }
        persist()
        revision += 1
        scheduleSync()
    }

    func toggle(_ item: ApalagiItem) {
        var updated = item
        updated.isCompleted.toggle()
        save(updated)
    }

    func delete(_ item: ApalagiItem) {
        var updated = item
        // Keep deletion timestamps so another device cannot resurrect a deleted item.
        updated.deleted = true
        save(updated)
    }

    private func persist() {
        do {
            try JSONEncoder().encode(items).write(to: fileURL, options: .atomic)
                updateWidget()
        } catch {
            status = "Could not save items: \(error.localizedDescription)"
        }
    }

    private func updateWidget() {
        let defaults = UserDefaults(suiteName: "group.com.kodin.Apalagi")
        let titles = items.filter { !$0.deleted && !$0.isCompleted && $0.kind == "todo" }
            .sorted { $0.updatedAt > $1.updatedAt }.map(\.title)
        defaults?.set(titles, forKey: "todoTitles")
        WidgetCenter.shared.reloadAllTimelines()
    }

    // Debounce typing and quick edits without cancelling an in-flight request.
    func scheduleSync() {
        pendingSync?.cancel()
        guard syncEnabled else { return }
        pendingSync = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) }
            catch { return }
            guard let self else { return }
            self.pendingSync = nil
            await self.sync()
        }
    }

    func sync() async {
        guard syncEnabled, !syncing else { return }
        guard let baseURL = URL(string: workerURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              baseURL.scheme == "https", baseURL.host != nil,
              baseURL.user == nil, baseURL.password == nil,
              baseURL.query == nil, baseURL.fragment == nil else {
            status = "Enter a valid HTTPS base URL in Settings."
            return
        }
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            status = "Enter your TODO_WRITE_KEY in Settings."
            return
        }
        let requestedURL = workerURL
        let requestedToken = token
        let requestedRevision = revision
        let namespace = SHA256.hash(data: Data(baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).utf8))
            .map { String(format: "%02x", $0) }.joined()
        let client = TodoClient(baseURL: baseURL, key: key)
        syncing = true
        defer {
            syncing = false
            if syncEnabled && (revision != requestedRevision || workerURL != requestedURL || token != requestedToken) {
                scheduleSync()
            }
        }
        func stillCurrent() -> Bool {
            syncEnabled && workerURL == requestedURL && token == requestedToken
        }
        func remember(_ records: [UUID: TodoRecord]) throws {
            syncRecords[namespace] = records
            try JSONEncoder().encode(syncRecords).write(to: syncFileURL, options: .atomic)
        }
        do {
            var records = syncRecords[namespace] ?? [:]
            let snapshot = items.filter { $0.kind == "todo" }
            for local in snapshot {
                guard stillCurrent() else { return }
                if let record = records[local.id] {
                    if local.deleted {
                        try await client.delete(record.id)
                        guard stillCurrent() else { return }
                        records.removeValue(forKey: local.id)
                        try remember(records)
                    } else if local.title != record.title || local.isCompleted != record.completed {
                        do {
                            let updated = try await client.update(record.id, title: local.title != record.title ? local.title : nil,
                                                                  completed: local.isCompleted != record.completed ? local.isCompleted : nil)
                            guard stillCurrent() else { return }
                            records[local.id] = updated
                        } catch TodoAPIError.http(404, _) {
                            guard stillCurrent() else { return }
                            if let index = items.firstIndex(where: { $0.id == local.id }), items[index] == local {
                                items[index].deleted = true
                            }
                            records.removeValue(forKey: local.id)
                            persist()
                        }
                        try remember(records)
                    }
                } else if !local.deleted {
                    let created = try await client.create(title: local.title)
                    // Save the server identity immediately so a later PATCH failure cannot create a duplicate.
                    records[local.id] = created
                    try remember(records)
                    guard stillCurrent() else { return }
                    if local.isCompleted {
                        records[local.id] = try await client.update(created.id, title: local.title, completed: true)
                        try remember(records)
                    }
                }
            }

            let remote = try await client.list()
            guard stillCurrent() else { return }
            let remoteIDs = Set(remote.map(\.id))
            let snapshots = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.id, $0) })
            for (localID, record) in records where !remoteIDs.contains(record.id) {
                if let index = items.firstIndex(where: { $0.id == localID }),
                   items[index] == snapshots[localID] {
                    items[index].deleted = true
                }
                records.removeValue(forKey: localID)
            }
            for todo in remote {
                if let localID = records.first(where: { $0.value.id == todo.id })?.key,
                   let index = items.firstIndex(where: { $0.id == localID }) {
                    // Preserve edits made while requests were in flight.
                    if items[index] == snapshots[localID] {
                        items[index].title = todo.title
                        items[index].isCompleted = todo.completed
                        items[index].updatedAt = todo.updatedAt
                    }
                    records[localID] = todo
                } else {
                    let item = ApalagiItem(title: todo.title, isCompleted: todo.completed, updatedAt: todo.updatedAt)
                    items.append(item)
                    records[item.id] = todo
                }
            }
            try remember(records)
            persist()
            lastSynced = Date()
            UserDefaults.standard.set(lastSynced, forKey: "lastSynced")
            status = "Everything is up to date."
        } catch {
            if stillCurrent() { status = "Sync failed: \(error.localizedDescription)" }
        }
    }
}

private enum TokenVault {
    static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.kodin.Apalagi.sync",
        kSecAttrAccount as String: "workerToken"
    ]

    static func load(account: String = "workerToken") -> String {
        var query = query
        query[kSecAttrAccount as String] = account
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func save(_ token: String, account: String = "workerToken") throws {
        var query = query
        query[kSecAttrAccount as String] = account
        let data = Data(token.utf8)
        let result = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if result == errSecItemNotFound {
            var entry = query
            entry[kSecValueData as String] = data
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(entry as CFDictionary, nil)
            guard added == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(added)) }
        } else if result != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(result))
        }
    }
}
