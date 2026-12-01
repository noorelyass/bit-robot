import Foundation
import RobotKit

/// Thin client for the official Notion REST API.
/// Requests are spaced to stay under ~3 per second, and 429 / 5xx responses
/// are retried with backoff (honoring Retry-After).
actor NotionClient {
    struct APIError: LocalizedError {
        let status: Int
        let code: String
        let message: String
        var errorDescription: String? {
            switch status {
            case 401: return "Notion rejected the token. Check it in Settings."
            case 403: return "The integration doesn't have access to that database. Share the database with it in Notion."
            case 404: return "Notion couldn't find that database. Is it shared with the integration?"
            default: return "Notion error \(status): \(message)"
            }
        }
    }

    static let version = "2022-06-28"
    private let base = URL(string: "https://api.notion.com/v1/")!
    private let session: URLSession
    private var token: String
    private var lastRequest = Date.distantPast
    private let minGap: TimeInterval = 0.35

    init(token: String) {
        self.token = token
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        session = URLSession(configuration: config)
    }

    // MARK: Endpoints

    /// Databases the integration can see: (id, title).
    func searchDatabases() async throws -> [(id: String, title: String)] {
        var out: [(String, String)] = []
        var cursor: String?
        repeat {
            var body: [String: JSONValue] = [
                "filter": .object(["property": .string("object"), "value": .string("database")]),
                "page_size": .number(100),
            ]
            if let cursor { body["start_cursor"] = .string(cursor) }
            let res = try await request("POST", "search", body: .object(body))
            for db in res["results"]?.array ?? [] {
                guard let id = db["id"]?.string else { continue }
                let title = (db["title"]?.array ?? []).compactMap { $0["plain_text"]?.string }.joined()
                out.append((id, title.isEmpty ? "Untitled" : title))
            }
            cursor = res["has_more"]?.bool == true ? res["next_cursor"]?.string : nil
        } while cursor != nil
        return out
    }

    func database(_ id: String) async throws -> JSONValue {
        try await request("GET", "databases/\(id)")
    }

    /// All pages in a database, optionally only those edited since a date.
    func queryPages(database id: String, editedSince: Date?) async throws -> [JSONValue] {
        var pages: [JSONValue] = []
        var cursor: String?
        repeat {
            var body: [String: JSONValue] = ["page_size": .number(100)]
            if let editedSince {
                body["filter"] = .object([
                    "timestamp": .string("last_edited_time"),
                    "last_edited_time": .object(["on_or_after": .string(NotionDates.iso(editedSince))]),
                ])
            }
            if let cursor { body["start_cursor"] = .string(cursor) }
            let res = try await request("POST", "databases/\(id)/query", body: .object(body))
            pages += res["results"]?.array ?? []
            cursor = res["has_more"]?.bool == true ? res["next_cursor"]?.string : nil
        } while cursor != nil
        return pages
    }

    func createPage(database id: String, properties: JSONValue) async throws -> JSONValue {
        try await request("POST", "pages", body: .object([
            "parent": .object(["database_id": .string(id)]),
            "properties": properties,
        ]))
    }

    func updatePage(_ id: String, properties: JSONValue?, archived: Bool? = nil) async throws -> JSONValue {
        var body: [String: JSONValue] = [:]
        if let properties { body["properties"] = properties }
        if let archived { body["archived"] = .bool(archived) }
        return try await request("PATCH", "pages/\(id)", body: .object(body))
    }

    // MARK: Transport

    private func request(_ method: String, _ path: String, body: JSONValue? = nil, attempt: Int = 0) async throws -> JSONValue {
        // Rate limit: space requests out.
        let wait = minGap - Date().timeIntervalSince(lastRequest)
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        lastRequest = Date()

        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.version, forHTTPHeaderField: "Notion-Version")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { req.httpBody = try body.data() }

        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        if status == 429 || (500...599).contains(status), attempt < 4 {
            let retryAfter = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            let delay = retryAfter ?? pow(2, Double(attempt)) // 1, 2, 4, 8 s
            Log.sync.info("notion \(status), retrying in \(delay)s")
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            return try await request(method, path, body: body, attempt: attempt + 1)
        }

        let json = (try? JSONValue.parse(data)) ?? .null
        guard (200...299).contains(status) else {
            // Note: the token is never logged.
            let error = APIError(status: status, code: json["code"]?.string ?? "", message: json["message"]?.string ?? "")
            Log.sync.error("notion \(method, privacy: .public) \(path, privacy: .public) failed: \(status) \(error.code, privacy: .public)")
            throw error
        }
        return json
    }
}
