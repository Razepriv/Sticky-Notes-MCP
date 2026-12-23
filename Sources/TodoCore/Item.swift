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
        self.folder = folder.folderPath
    }
}

/// What an agent sends. Text is cleaned and shortened to the limits, never rejected.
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
        self.title = title.cleanedLine(to: 80)
        self.question = question?.cleaned(to: 300)
        self.details = details?.cleaned(to: 4_000)
        self.prompt = prompt?.cleaned(to: 8_000)
        self.link = link?.safeLink
    }

    /// A review of an agent's last message, titled with its first line that has text.
    static func review(of message: String) -> Draft {
        let firstLine = message.split(whereSeparator: \.isNewline).map(String.init).first(where: \.isVisible)
        return Draft(kind: .review, title: firstLine ?? "Finished working", details: message)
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
    public let toolName: String?

    /// Nil while the chat is unknown.
    public var chat: Chat? { chatID.flatMap { Chat(agent: agent, id: $0, folder: folder) } }
}
