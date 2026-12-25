import Foundation
import Testing
@testable import TodoCore

struct APITests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "sticky-notes-api-\(UUID().uuidString)")
    private let token = String(repeating: "a1", count: 32)
    private var api: API { API(folder: folder, token: token) }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil, query: [String: String] = [:],
                      changing headers: [String: String?] = [:]) throws -> (status: Int, fields: [String: Any]) {
        var all = ["host": "127.0.0.1:47823", "authorization": "Bearer \(token)", "content-type": "application/json"]
        for (name, value) in headers { all[name] = value }
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
        let response = api.respond(to: HTTPRequest(method: method, path: path, query: query, headers: all, body: data))
        return (response.status, (try? JSONSerialization.jsonObject(with: response.body) as? [String: Any]) ?? [:])
    }

    private var todo: [String: Any] {
        ["kind": "todo", "title": "Renew the domain", "agent": "claude", "folder": "/w/site", "for": "Dana"]
    }

    @Test func anItemIsAddedReadAndClosed() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let added = try send("POST", "/v1/items", todo)
        #expect(added.status == 201)
        let id = try #require(added.fields["id"] as? String)
        #expect(added.fields["for"] as? String == "Dana")
        #expect(try send("GET", "/v1/items/\(id)").fields["title"] as? String == "Renew the domain")
        #expect((try send("GET", "/v1/items").fields["items"] as? [[String: Any]])?.count == 1)
        #expect(try send("DELETE", "/v1/items/\(id)").status == 204)
        #expect((try send("GET", "/v1/items").fields["items"] as? [[String: Any]])?.isEmpty == true)
        #expect((try send("GET", "/v1/items", query: ["state": "cleared"]).fields["items"] as? [[String: Any]])?.count == 1)
        // Closing it again changes nothing.
        #expect(try send("DELETE", "/v1/items/\(id)").status == 204)
    }

    @Test func nothingWorksWithoutTheToken() throws {
        for wrong in [nil, "Bearer ", "Bearer x", "Basic \(token)", "Bearer \(token)x", "Bearer \(token.dropLast())b"] as [String?] {
            #expect(try send("GET", "/v1/items", changing: ["authorization": wrong]).status == 401)
            #expect(try send("POST", "/v1/items", todo, changing: ["authorization": wrong]).status == 401)
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(API(folder: folder, token: "").respond(to: HTTPRequest(method: "GET", path: "/v1/items",
            headers: ["host": "localhost", "authorization": "Bearer "])).status == 401)
    }

    @Test func webPagesAreRefused() throws {
        #expect(try send("GET", "/v1/items", changing: ["origin": "https://example.com"]).status == 403)
        #expect(try send("GET", "/v1/health", changing: ["origin": "null"]).status == 403)
        for host in ["example.com", "127.0.0.1.example.com:47823", "example.com:47823", nil] as [String?] {
            #expect(try send("GET", "/v1/items", changing: ["host": host]).status == 403)
        }
        #expect(try send("POST", "/v1/items", todo, changing: ["content-type": "text/plain"]).status == 415)
    }

    /// Approving can tell an agent to go ahead, so only the user can do it.
    @Test func nothingCanBeApproved() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try #require(try send("POST", "/v1/items", todo).fields["id"] as? String)
        for method in ["PUT", "PATCH", "POST"] {
            #expect(try send(method, "/v1/items/\(id)", ["state": "approved"]).status == 405)
        }
        #expect(try send("POST", "/v1/items/\(id)/approve").status == 404)
        var trick = todo
        trick["state"] = "approved"
        #expect(try send("POST", "/v1/items", trick).fields["state"] as? String == "open")
    }

    @Test func wrongItemsAreExplained() throws {
        for (key, value) in [("kind", "permission"), ("title", "  "), ("agent", "someone"), ("folder", "w/site"), ("link", "http://x.y")] {
            var fields = todo
            fields[key] = value
            let answer = try send("POST", "/v1/items", fields)
            #expect(answer.status == 400)
            #expect((answer.fields["error"] as? String)?.contains(key) == true)
        }
        var question = todo
        question["kind"] = "question"
        #expect(try send("POST", "/v1/items", question).status == 400)
        #expect(try send("GET", "/v1/items", query: ["state": "x"]).status == 400)
        #expect(try send("GET", "/v1/items/../items").status == 404)
        #expect(try send("GET", "/v1/items/\(UUID().uuidString)").status == 404)
    }

    @Test func aRequestIsReadInPieces() throws {
        let text = "POST /v1/items?state=open HTTP/1.1\r\nHost: localhost:1\r\nContent-Length: 4\r\n\r\n{\"\"}extra"
        let data = Data(text.utf8)
        guard case .needsMore = HTTPRequest.read(data.prefix(30)) else { Issue.record("head"); return }
        guard case .needsMore = HTTPRequest.read(data.dropLast(6)) else { Issue.record("body"); return }
        guard case .complete(let request) = HTTPRequest.read(data) else { Issue.record("all"); return }
        #expect(request.method == "POST" && request.path == "/v1/items" && request.query == ["state": "open"])
        #expect(request.body == Data("{\"\"}".utf8))
    }

    @Test(arguments: [
        ("nonsense\r\n\r\n", 400),
        ("GET http://x/ HTTP/1.1\r\n\r\n", 400),
        ("GET / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n", 400),
        ("GET / HTTP/1.1\r\nContent-Length: -1\r\n\r\n", 400),
        ("GET / HTTP/1.1\r\nContent-Length : 1\r\n\r\n", 400),
        ("GET / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n", 411),
        ("GET / HTTP/1.1\r\nContent-Length: 99999999999999999999999\r\n\r\n", 413),
        ("GET / HTTP/1.1\r\nX: " + String(repeating: "x", count: 20_000), 431),
    ]) func brokenRequestsAreRefused(_ text: String, _ status: Int) {
        guard case .refused(let response) = HTTPRequest.read(Data(text.utf8)) else { Issue.record("not refused"); return }
        #expect(response.status == status)
    }
}
