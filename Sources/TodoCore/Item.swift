import Foundation

public enum Agent: String, Sendable { case claude, codex }

public enum Kind: String, Sendable { case permission, question, review, todo }

public enum Source: String, Sendable { case tool, hook }

public enum ItemState: String, Sendable { case open, continuing, approved, cleared }

public struct Chat: Equatable, Sendable {
    public let agent: Agent
    public let id: String
    public let folder: String

    /// Returns nil unless `id` is a UUID, because the ID is later used in links and commands.
    public init?(agent: Agent, id: String, folder: String) {
        guard UUID(uuidString: id) != nil else { return nil }
        self.agent = agent
        self.id = id.lowercased()
        self.folder = folder
    }
}

/// What an agent sends. Text is shortened to the limits, never rejected.
public struct Draft: Sendable {
    public let kind: Kind
    public let title: String
    public let question: String?
    public let details: String?
    public let prompt: String?
    public let link: String?

    public init(kind: Kind, title: String, question: String? = nil, details: String? = nil,
                prompt: String? = nil, link: String? = nil) {
        self.kind = kind
        self.title = title.singleLine.limited(to: 80)
        self.question = question?.limited(to: 300)
        self.details = details?.limited(to: 4_000)
        self.prompt = prompt?.limited(to: 8_000)
        self.link = link
    }
}

public struct Item: Equatable, Sendable {
    public let id: String
    public let kind: Kind
    public let agent: Agent
    public let chatID: String?
    public let chatName: String?
    public let folder: String
    public let title: String
    public let question: String?
    public let details: String?
    public let prompt: String?
    public let link: String?
    public let source: Source
    public let state: ItemState
    public let marker: String?
    public let createdAt: Date
}

extension String {
    func limited(to count: Int) -> String {
        self.count <= count ? self : String(prefix(count - 1)) + "…"
    }

    var singleLine: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
