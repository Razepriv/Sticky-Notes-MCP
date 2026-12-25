import Foundation
import Network
import Observation
import Synchronization
import TodoCore

/// Listens on this Mac only. Other computers cannot connect, whatever the firewall says.
final class APIServer: Sendable {
    private static let longestWait: TimeInterval = 10
    private static let mostConnections = 16

    private let api: @Sendable (HTTPRequest) -> HTTPResponse
    private let listener: NWListener
    private let queue = DispatchQueue(label: "io.github.razepriv.sticky-notes.api")
    private let open = Mutex(0)

    /// Port 0 takes any free one.
    init(folder: URL, token: String, port: UInt16) throws {
        api = { API(folder: folder, token: token).respond(to: $0) }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
    }

    /// Says once whether it runs, and on which port. A server that fails later says so again.
    func start(_ report: @escaping @Sendable (Result<UInt16, any Error>) -> Void) {
        listener.stateUpdateHandler = { [listener] state in
            switch state {
            case .ready: report(.success(listener.port?.rawValue ?? 0))
            case .failed(let error), .waiting(let error):
                listener.cancel()
                report(.failure(error))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] in self?.take($0) }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    private func take(_ connection: NWConnection) {
        guard open.withLock({ if $0 < Self.mostConnections { $0 += 1; return true } else { return false } }) else {
            return connection.cancel()
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed: connection.cancel()
            case .cancelled:
                connection.stateUpdateHandler = nil
                self?.open.withLock { $0 -= 1 }
            default: break
            }
        }
        connection.start(queue: queue)
        // One that sends nothing does not keep its place.
        queue.asyncAfter(deadline: .now() + Self.longestWait) { connection.cancel() }
        receive(connection, Data())
    }

    private func receive(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1_024) { [weak self] data, _, isOver, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = before + (data ?? Data())
            switch HTTPRequest.read(all) {
            case .complete(let request): send(api(request), on: connection)
            case .refused(let response): send(response, on: connection)
            case .needsMore: if isOver { connection.cancel() } else { receive(connection, all) }
            }
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.data, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// The secret that lets a program use the API. Only this user can read its file.
struct APIToken {
    let file: URL

    init(folder: URL) { file = folder.appending(path: "api-token") }

    func current() throws -> String {
        if let text = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           text.count >= 32 { return text }
        return try renew()
    }

    func renew() throws -> String {
        let files = FileManager.default
        var random = SystemRandomNumberGenerator()
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &random)) }.joined()
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        // Made anew, so that it is never readable by others, not even for a moment.
        try? files.removeItem(at: file)
        guard files.createFile(atPath: file.path, contents: Data(token.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return token
    }
}

/// Runs the API while the user wants it.
@MainActor @Observable
final class APIControl {
    enum Status: Equatable { case off, starting, on(UInt16), failed(String) }

    static let port: UInt16 = 47_823

    private(set) var status = Status.off
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let token: APIToken
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let port: UInt16
    @ObservationIgnored private var server: APIServer?

    init(settings: Settings, folder: URL, port: UInt16 = APIControl.port) {
        self.settings = settings
        self.folder = folder
        self.port = port
        token = APIToken(folder: folder)
    }

    /// Call at the start, and after the setting changes.
    func apply() {
        server?.stop()
        server = nil
        guard settings.hasAPI else { status = .off; return }
        status = .starting
        do {
            let next = try APIServer(folder: folder, token: token.current(), port: port)
            server = next
            next.start { [weak self] result in
                Task { @MainActor in
                    // A server that was replaced has nothing more to say.
                    guard let self, self.server === next else { return }
                    switch result {
                    case .success(let port): self.status = .on(port)
                    case .failure(let error): self.fail(error)
                    }
                }
            }
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: any Error) {
        server = nil
        status = .failed("The API couldn't start: \(error.localizedDescription)")
    }

    func readToken() -> String? { try? token.current() }

    /// Programs with the old token are shut out.
    func renewToken() {
        do { _ = try token.renew(); apply() } catch { fail(error) }
    }
}
