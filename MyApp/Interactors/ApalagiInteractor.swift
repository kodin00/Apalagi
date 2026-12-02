import Foundation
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
    var syncSecret: String {
        didSet {
            do {
                try TokenVault.save(syncSecret, account: "syncSecret")
                scheduleSync()
            } catch {
                status = "Could not save your sync secret: \(error.localizedDescription)"
            }
        }
    }
    private(set) var syncing = false
    var status = ""
    var lastSynced: Date?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?
    @ObservationIgnored private var completedTaskCleanup: Task<Void, Never>?
    private var revision = 0
    private let fileURL: URL

    init() {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("Apalagi", isDirectory: true)
        fileURL = directory.appendingPathComponent("items.json")
        syncEnabled = UserDefaults.standard.bool(forKey: "syncEnabled")
        workerURL = UserDefaults.standard.string(forKey: "workerURL") ?? ""
        token = TokenVault.load()
        syncSecret = TokenVault.load(account: "syncSecret")
        lastSynced = UserDefaults.standard.object(forKey: "lastSynced") as? Date
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                items = try JSONDecoder().decode([ApalagiItem].self, from: Data(contentsOf: fileURL))
            }
        } catch {
            status = "Could not read saved items: \(error.localizedDescription)"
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
            await self.sync()
        }
    }

    func sync() async {
        guard syncEnabled, !syncing else { return }
        guard let url = URL(string: workerURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
            status = "Enter a valid HTTPS sync URL in Settings."
            return
        }
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status = "Enter the access token from your Worker."
            return
        }
        let requestedURL = workerURL
        let requestedToken = token
        let requestedSecret = syncSecret
        let requestedRevision = revision
        syncing = true
        defer {
            syncing = false
            if syncEnabled && (revision != requestedRevision || workerURL != requestedURL || token != requestedToken || syncSecret != requestedSecret) {
                scheduleSync()
            }
        }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .custom { date, encoder in
                var container = encoder.singleValueContainer()
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                try container.encode(formatter.string(from: date))
            }
            var request = URLRequest(url: url)
            request.httpMethod = "PUT"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if !requestedSecret.isEmpty {
                request.setValue(requestedSecret, forHTTPHeaderField: "X-Sync-Secret")
            }
            request.httpBody = try encoder.encode(SyncEnvelope(items: items))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw SyncError.invalidResponse }
            guard (200...299).contains(response.statusCode) else { throw SyncError.http(response.statusCode) }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { decoder in
                let container = try decoder.singleValueContainer()
                let value = try container.decode(String.self)
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: value) { return date }
                formatter.formatOptions = [.withInternetDateTime]
                if let date = formatter.date(from: value) { return date }
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid timestamp")
            }
            let remote = try decoder.decode(SyncEnvelope.self, from: data)
            // Ignore responses from a server or account the user has since changed.
            guard syncEnabled, workerURL == requestedURL, token == requestedToken, syncSecret == requestedSecret else { return }
            // Merge against current state: edits made while the request was in flight survive.
            var merged = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, b in
                a.updatedAt >= b.updatedAt ? a : b
            })
            for item in remote.items {
                if let local = merged[item.id], local.updatedAt >= item.updatedAt { continue }
                merged[item.id] = item
            }
            items = Array(merged.values)
            persist()
            lastSynced = Date()
            UserDefaults.standard.set(lastSynced, forKey: "lastSynced")
            status = revision == requestedRevision ? "Everything is up to date." : "Syncing latest edits…"
        } catch {
            status = "Sync failed: \(error.localizedDescription)"
        }
    }
}

private enum SyncError: LocalizedError {
    case invalidResponse
    case http(Int)
    var errorDescription: String? {
        switch self {
        case .invalidResponse: "The server returned an invalid response."
        case .http(let code): code == 401 ? "Check your access token." : "The server returned HTTP \(code)."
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
