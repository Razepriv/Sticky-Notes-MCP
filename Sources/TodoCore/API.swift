import Foundation

/// The note's REST API, without the network: a request in, a response out. It is for the user's own scripts on this Mac.
///
/// It can add, read and close items. It cannot approve one, because approving can tell an agent to go ahead, and that
/// is for the user to do on the note.
public struct API {
    public static let version = "1.0.0"
    static let longestList = 500

    let folder: URL
    let token: String

    public init(folder: URL, token: String) {
        self.folder = folder
        self.token = token
    }

    public func respond(to request: HTTPRequest) -> HTTPResponse {
        // A web page must never reach the note, not even through a name that points to this Mac.
        guard request.headers["origin"] == nil, request.isForThisMac else {
            return .problem(403, "Only programs on this Mac can use this API, not web pages.")
        }
        if request.path == "/v1/health" {
            return request.method == "GET" ? .json(200, ["status": "ok", "version": Self.version]) : .notAllowed("GET")
        }
        guard isAllowed(request) else {
            var response = HTTPResponse.problem(401, "Send the token from Sticky Notes MCP's settings as \"Authorization: Bearer <token>\".")
            response.headers["WWW-Authenticate"] = "Bearer"
            return response
        }
        do {
            if request.path == "/v1/items" {
                switch request.method {
                case "GET": return try list(request)
                case "POST": return try add(request)
                default: return .notAllowed("GET, POST")
                }
            }
            let parts = request.path.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 4, request.path.hasPrefix("/v1/items/"), UUID(uuidString: String(parts[3])) != nil else {
                return .problem(404, "There is nothing at this address.")
            }
            let id = parts[3].lowercased()
            switch request.method {
            case "GET": return try item(id)
            case "DELETE": return try close(id)
            default: return .notAllowed("GET, DELETE")
            }
        } catch {
            return .problem(503, "The note can't be opened right now. Try again.")
        }
    }

    /// Compares all of it, so that the time it takes does not tell how much was right.
    private func isAllowed(_ request: HTTPRequest) -> Bool {
        guard let header = request.headers["authorization"], header.lowercased().hasPrefix("bearer ") else { return false }
        let given = Array(header.dropFirst(7).utf8), wanted = Array(token.utf8)
        guard !wanted.isEmpty, given.count == wanted.count else { return false }
        return zip(given, wanted).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private func list(_ request: HTTPRequest) throws -> HTTPResponse {
        var state: ItemState?
        if let name = request.query["state"] {
            guard let known = ItemState(rawValue: name) else {
                return .problem(400, "state must be open, continuing, approved, or cleared.")
            }
            state = known
        }
        let store = try Store(folder: folder)
        let items = state == nil ? try store.visibleItems() : try store.latestItems(state: state!, limit: Self.longestList)
        return .json(200, ["items": items.map(\.fields)])
    }

    private func add(_ request: HTTPRequest) throws -> HTTPResponse {
        // A web form can only send other types without asking first.
        guard request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else {
            return .problem(415, "Send JSON, with \"Content-Type: application/json\".")
        }
        guard let fields = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
            return .problem(400, "The body must be a JSON object.")
        }
        func text(_ key: String) -> String? { (fields[key] as? String).flatMap { $0.isVisible ? $0 : nil } }
        guard let kind = text("kind").flatMap(Kind.init), kind != .permission else {
            return .problem(400, "kind must be question, review, or todo.")
        }
        guard let title = text("title") else { return .problem(400, "title is required.") }
        guard let agent = text("agent").flatMap(Agent.init) else { return .problem(400, "agent must be claude or codex.") }
        guard let place = text("folder"), place.hasPrefix("/") else {
            return .problem(400, "folder is required, as an absolute path.")
        }
        if kind == .question, text("question") == nil {
            return .problem(400, "question is required when kind is question.")
        }
        if text("link") != nil, text("link")?.safeLink == nil {
            return .problem(400, "link must be an absolute file path or an https address.")
        }
        let draft = Draft(kind: kind, title: title, question: text("question"), details: text("details"),
                          prompt: text("prompt"), link: text("link"), whom: text("for"))
        let store = try Store(folder: folder)
        let id = try store.add(draft, agent: agent, folder: place)
        guard let item = try store.item(id) else { return .problem(503, "The item was not saved.") }
        var response = HTTPResponse.json(201, item.fields)
        response.headers["Location"] = "/v1/items/\(id)"
        return response
    }

    private func item(_ id: String) throws -> HTTPResponse {
        guard let item = try Store(folder: folder).item(id) else { return Self.missing }
        return .json(200, item.fields)
    }

    private func close(_ id: String) throws -> HTTPResponse {
        let store = try Store(folder: folder)
        guard let state = try store.state(of: id) else { return Self.missing }
        if state == .continuing { return .problem(409, "An agent is working on this item.") }
        // One that is closed already stays as it was.
        try store.move(id, from: .open, to: .cleared)
        return HTTPResponse(status: 204)
    }

    private static var missing: HTTPResponse { .problem(404, "The note has no item with this ID.") }
}

private extension Item {
    var fields: [String: Any] {
        let all: [String: Any?] = [
            "id": id, "kind": kind.rawValue, "agent": agent.rawValue, "state": state.rawValue, "title": title, "for": whom,
            "question": question, "details": details, "prompt": prompt, "link": link, "folder": folder, "project": project, "chat": chatName,
            "tool": toolName, "created_at": createdAt.formatted(.iso8601),
        ]
        return all.compactMapValues(\.self)
    }
}

/// One HTTP request, as far as this API needs it.
public struct HTTPRequest: Sendable {
    public static let longestHead = 16 * 1_024
    public static let longestBody = 128 * 1_024

    public enum Reading: Sendable {
        case needsMore
        case complete(HTTPRequest)
        /// It cannot be answered, for this reason.
        case refused(HTTPResponse)
    }

    public var method: String
    public var path: String
    public var query: [String: String]
    /// The names are in lower case.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }

    /// Makes a request of the bytes that have arrived so far.
    public static func read(_ data: Data) -> Reading {
        guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else {
            return data.count > longestHead ? .refused(.problem(431, "The headers are too long.")) : .needsMore
        }
        guard data.distance(from: data.startIndex, to: end.lowerBound) <= longestHead else {
            return .refused(.problem(431, "The headers are too long."))
        }
        let bad = Reading.refused(.problem(400, "This is not a valid HTTP request."))
        guard let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return bad }
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/"),
              let address = URLComponents(string: String(first[1])) else { return bad }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return bad }
            let name = line[..<colon].lowercased()
            // Two different answers to one question, such as two lengths, are never guessed about.
            guard !name.isEmpty, !name.contains(where: \.isWhitespace), headers[name] == nil else { return bad }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else { return .refused(.problem(411, "Send a Content-Length.")) }
        var length = 0
        if let text = headers["content-length"] {
            guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return bad }
            // A number too big for Int is certainly too long.
            length = Int(text) ?? .max
        }
        guard length <= longestBody else { return .refused(.problem(413, "The body is too long.")) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .needsMore }
        let query = (address.queryItems ?? []).reduce(into: [String: String]()) { $0[$1.name] = $1.value ?? "" }
        return .complete(HTTPRequest(method: String(first[0]), path: address.path, query: query, headers: headers,
                                     body: Data(body.prefix(length))))
    }

    /// The name it was sent to. Another name that leads here would be a web page's trick.
    var isForThisMac: Bool {
        guard let host = headers["host"]?.lowercased() else { return false }
        let parts = host.split(separator: ":", omittingEmptySubsequences: false)
        return parts.count <= 2 && ["127.0.0.1", "localhost"].contains(parts[0])
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    public var headers: [String: String] = [:]
    public var body = Data()

    public init(status: Int) { self.status = status }

    static func json(_ status: Int, _ fields: [String: Any]) -> HTTPResponse {
        var response = HTTPResponse(status: status)
        response.headers["Content-Type"] = "application/json; charset=utf-8"
        response.body = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return response
    }

    static func problem(_ status: Int, _ message: String) -> HTTPResponse { json(status, ["error": message]) }

    static func notAllowed(_ methods: String) -> HTTPResponse {
        var response = problem(405, "Use \(methods) here.")
        response.headers["Allow"] = methods
        return response
    }

    private static let reasons = [200: "OK", 201: "Created", 204: "No Content", 400: "Bad Request", 401: "Unauthorized",
                                  403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 409: "Conflict",
                                  411: "Length Required", 413: "Content Too Large", 415: "Unsupported Media Type",
                                  431: "Request Header Fields Too Large", 503: "Service Unavailable"]

    public var data: Data {
        var head = "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Error")\r\n"
        var all = headers.merging(["Connection": "close", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"]) { $1 }
        if status != 204 { all["Content-Length"] = "\(body.count)" }
        for (name, value) in all.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
}
