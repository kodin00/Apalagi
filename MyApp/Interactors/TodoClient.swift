import Foundation

struct TodoRecord: Codable {
    let id: UUID
    let title: String
    let completed: Bool
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, completed
        case updatedAt = "updated_at"
    }
}

enum TodoAPIError: LocalizedError {
    case invalidResponse
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "The server returned an invalid response."
        case .http(let code, let message):
            switch code {
            case 401: "Invalid key. Check TODO_WRITE_KEY in Settings."
            case 403: "This key cannot write todos. Use TODO_WRITE_KEY."
            case 400: "Invalid input: \(message)"
            case 404: "This todo no longer exists."
            default: "HTTP \(code): \(message)"
            }
        }
    }
}

struct TodoClient {
    let baseURL: URL
    let key: String

    private func request(_ method: String, id: UUID? = nil, body: Data? = nil, offset: Int? = nil) async throws -> Data {
        var url = baseURL.appendingPathComponent("api/todos")
        if let id { url.appendPathComponent(id.uuidString.lowercased()) }
        if method == "GET", id == nil {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw TodoAPIError.invalidResponse
            }
            components.queryItems = [URLQueryItem(name: "limit", value: "50")]
            if let offset { components.queryItems?.append(URLQueryItem(name: "offset", value: String(offset))) }
            guard let pagedURL = components.url else { throw TodoAPIError.invalidResponse }
            url = pagedURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw TodoAPIError.invalidResponse }
        let expected = method == "POST" ? 201 : method == "DELETE" ? 204 : 200
        guard response.statusCode == expected else {
            struct ErrorBody: Decodable { let error: String }
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data).error) ?? "Please try again."
            throw TodoAPIError.http(response.statusCode, message)
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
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
        return try decoder.decode(type, from: data)
    }

    func list() async throws -> [TodoRecord] {
        struct Page: Decodable {
            let todos: [TodoRecord]
            let next_offset: Int?
        }
        var todos: [TodoRecord] = []
        var offset: Int?
        var seen = Set<Int>()
        repeat {
            let page = try decode(Page.self, from: await request("GET", offset: offset))
            todos.append(contentsOf: page.todos)
            offset = page.next_offset
            if let offset, !seen.insert(offset).inserted { throw TodoAPIError.invalidResponse }
        } while offset != nil
        return Array(Dictionary(todos.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last }).values)
    }

    func get(_ id: UUID) async throws -> TodoRecord {
        try decode(TodoRecord.self, from: await request("GET", id: id))
    }

    func create(title: String) async throws -> TodoRecord {
        struct Body: Encodable { let title: String }
        let body = try JSONEncoder().encode(Body(title: title))
        return try decode(TodoRecord.self, from: await request("POST", body: body))
    }

    func update(_ id: UUID, title: String?, completed: Bool?) async throws -> TodoRecord {
        struct Body: Encodable { let title: String?; let completed: Bool? }
        let body = try JSONEncoder().encode(Body(title: title, completed: completed))
        return try decode(TodoRecord.self, from: await request("PATCH", id: id, body: body))
    }

    func delete(_ id: UUID) async throws {
        do { _ = try await request("DELETE", id: id) }
        catch TodoAPIError.http(404, _) { /* Already deleted on another device. */ }
    }
}
