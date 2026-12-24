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
    /// Who or what it is for, such as a client or a product.
    public let whom: String?

    public init(kind: Kind, title: String, question: String? = nil, details: String? = nil,
                prompt: String? = nil, link: String? = nil, whom: String? = nil) {
        self.kind = kind
        self.title = title.cleanedLine(to: 80)
        self.question = question?.cleaned(to: 300)
        self.details = details?.cleaned(to: 4_000)
        self.prompt = prompt?.cleaned(to: 8_000)
        self.link = link?.safeLink
        self.whom = whom.map { $0.cleanedLine(to: 60) }.flatMap { $0.isVisible ? $0 : nil }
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
    public let whom: String?
    public let source: Source
    public let state: ItemState
    public let marker: String?
    public let createdAt: Date
    public let toolName: String?

    /// The name of the folder the agent works in, which is usually the project's.
    public var project: String? {
        let name = folder.split(separator: "/").last.map(String.init)
        return folder == NSHomeDirectory() ? nil : name
    }

    /// The project and the chat, for example "site: Fix the login". A chat without a name of its own is already
    /// called after its folder, so that is not said twice.
    public var place: String? {
        guard let project else { return chatName }
        guard let chatName else { return project }
        return chatName == project || chatName.hasPrefix("\(project):") ? chatName : "\(project): \(chatName)"
    }

    /// Nil while the chat is unknown.
    public var chat: Chat? { chatID.flatMap { Chat(agent: agent, id: $0, folder: folder) } }
}
