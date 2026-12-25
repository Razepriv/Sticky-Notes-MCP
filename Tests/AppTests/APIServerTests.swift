import Foundation
import Testing
import TodoCore
@testable import StickyNotesMCP

@MainActor
struct APIServerTests {
    private func wait(_ control: APIControl) async throws -> UInt16 {
        for _ in 0..<200 {
            if case .on(let port) = control.status { return port }
            if case .failed(let problem) = control.status { throw Command.Failure(description: problem) }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Command.Failure(description: "did not start")
    }

    private func get(_ port: UInt16, _ path: String, token: String?, body: [String: String]? = nil) async throws -> (Int, Data) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!, timeoutInterval: 5)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return ((response as! HTTPURLResponse).statusCode, data)
    }

    @Test func aScriptPutsAnItemOnTheNote() async throws {
        let app = try App()
        let control = APIControl(settings: app.settings, folder: app.folder, port: 0)
        control.apply()
        #expect(control.status == .off)
        app.settings.hasAPI = true
        control.apply()
        let port = try await wait(control), token = try #require(control.readToken())
        let long = String(repeating: "Read this first. ", count: 200)
        let (status, _) = try await get(port, "/v1/items", token: token, body: [
            "kind": "todo", "title": "Renew the domain", "agent": "codex", "folder": "/w/site", "details": long])
        #expect(status == 201)
        app.model.refresh()
        #expect(app.model.items.map(\.title) == ["Renew the domain"])
        #expect(try await get(port, "/v1/items", token: nil).0 == 401)

        // A new token shuts out the old one.
        control.renewToken()
        let next = try await wait(control), renewed = try #require(control.readToken())
        #expect(renewed != token)
        #expect(try await get(next, "/v1/items", token: token).0 == 401)
        #expect(try await get(next, "/v1/items", token: renewed).0 == 200)
        app.settings.hasAPI = false
        control.apply()
        #expect(control.status == .off)
        await #expect(throws: (any Error).self) { try await get(next, "/v1/health", token: nil) }
    }

    @Test func onlyTheUserCanReadTheToken() throws {
        let app = try App()
        let token = APIToken(folder: app.folder)
        let first = try token.current()
        #expect(first.count == 64)
        #expect(try token.current() == first)
        let permissions = try FileManager.default.attributesOfItem(atPath: token.file.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func aPortInUseIsReported() async throws {
        let app = try App(), other = try App()
        app.settings.hasAPI = true
        other.settings.hasAPI = true
        let first = APIControl(settings: app.settings, folder: app.folder, port: 0)
        first.apply()
        let second = APIControl(settings: other.settings, folder: other.folder, port: try await wait(first))
        second.apply()
        await #expect(throws: (any Error).self) { try await wait(second) }
    }
}
